import Foundation
import SwiftUI

struct DeviceItem: Identifiable, Equatable {
    let identifier: String
    var id: String { identifier }
    var rssi: Int
    var localName: String
    var isRecoveryCandidate: Bool
}

enum AppPhase: String {
    case idle = "空闲"
    case scanning = "扫描中"
    case probing = "认证探测中"
    case erasing = "执行抹除中"
    case done = "已结束"
}

@MainActor
final class AppState: ObservableObject {
    @Published var devices: [DeviceItem] = []
    @Published var selectedDevice: DeviceItem?
    @Published var log: String = ""
    @Published var phase: AppPhase = .idle
    @Published var isRunning = false
    @Published var showEraseSheet = false
    @Published var eraseCode: String = ""
    @Published var awaitingCode: Bool = false
    @Published var promptReady: Bool = false
    @Published var codeInput: String = ""
    @Published var banner: String = ""

    private var runner: PTYRunner?
    private var pendingCode: String = ""
    private var codeSubmitted = false

    private var binDir: String {
        if let url = Bundle.main.resourceURL?.appendingPathComponent("bin") {
            return url.path
        }
        return "/Users/macbook/Desktop/mdm绕过/nearby-recovery-eacs/build"
    }

    // MARK: - 日志

    func appendLog(_ text: String) {
        log += text
        if log.count > 120_000 { log = String(log.suffix(100_000)) }
    }

    private func logLine(_ s: String) {
        appendLog(s.hasSuffix("\n") ? s : s + "\n")
    }

    // MARK: - 扫描

    func startScan(all: Bool) {
        guard !isRunning else { return }
        devices.removeAll()
        selectedDevice = nil
        log = ""
        banner = all ? "全量扫描所有 Apple 广播（用于排查过滤问题）" : "只筛选 Nearby Recovery 广播"
        phase = .scanning
        isRunning = true
        codeSubmitted = false
        pendingCode = ""

        let r = PTYRunner()
        runner = r
        r.onOutput = { [weak self] s in self?.handleProbeOutput(s) }
        r.onExit = { [weak self] code in
            guard let self else { return }
            self.isRunning = false
            self.phase = .done
            self.logLine("\n[进程结束，退出码 \(code)]")
            if self.devices.isEmpty {
                self.banner = "没有扫到候选设备：确认设备已进入「两台设备靠近」动画，且离 Mac 很近"
            } else {
                self.banner = "扫描完成：\(self.devices.count) 个候选"
            }
        }
        do {
            try r.run(executable: binDir + "/nearby_probe",
                      args: ["--scan", all ? "--all" : "--nerd", "--seconds", "15"])
        } catch {
            isRunning = false
            phase = .done
            logLine("启动失败：\(error.localizedDescription)")
        }
    }

    private func handleProbeOutput(_ chunk: String) {
        appendLog(chunk)
        for rawLine in chunk.split(separator: "\n") {
            let line = String(rawLine)
            guard line.hasPrefix("{"), let data = line.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let identifier = obj["identifier"] as? String else { continue }
            let rssi = obj["rssi"] as? Int ?? 0
            let name = obj["localName"] as? String ?? ""
            let obs = obj["observation"] as? String ?? ""
            let isCandidate = obs.contains("osrecovery")
            if let idx = devices.firstIndex(where: { $0.identifier == identifier }) {
                devices[idx].rssi = rssi
            } else {
                devices.append(DeviceItem(identifier: identifier, rssi: rssi,
                                          localName: name, isRecoveryCandidate: isCandidate))
            }
        }
    }

    // MARK: - 认证探测

    func startAuthProbe() {
        guard !isRunning, let device = selectedDevice else { return }
        log = ""
        banner = "认证探测：现在看设备屏幕，应该出现六位验证码；本步骤不会提交验证码，约 20 秒断开"
        phase = .probing
        isRunning = true

        let r = PTYRunner()
        runner = r
        r.onOutput = { [weak self] s in self?.appendLog(s) }
        r.onExit = { [weak self] code in
            guard let self else { return }
            self.isRunning = false
            self.phase = .done
            self.logLine("\n[进程结束，退出码 \(code)]")
        }
        do {
            try r.run(executable: binDir + "/nearby_basicconfig",
                      args: ["--ble-auth-probe", device.identifier])
        } catch {
            isRunning = false
            phase = .done
            logLine("启动失败：\(error.localizedDescription)")
        }
    }

    // MARK: - 执行抹除

    func prepareErase() {
        guard selectedDevice != nil else { return }
        eraseCode = ""
        showEraseSheet = true
    }

    func confirmErase() {
        guard let device = selectedDevice else { return }
        showEraseSheet = false
        log = ""
        banner = "正在连接设备…设备屏幕即将显示六位验证码，出现后在下方输入"
        phase = .erasing
        isRunning = true
        pendingCode = ""
        codeSubmitted = false
        promptReady = false
        awaitingCode = true
        codeInput = ""

        let r = PTYRunner()
        runner = r
        r.onOutput = { [weak self] s in
            guard let self else { return }
            self.appendLog(s)
            if !self.codeSubmitted,
               (s.contains("six-digit") || s.contains("code displayed")) {
                self.promptReady = true
                if !self.pendingCode.isEmpty {
                    let c = self.pendingCode
                    self.pendingCode = ""
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                        self.runner?.write(c + "\n")
                        self.codeSubmitted = true
                        self.awaitingCode = false
                        self.logLine("\n[已自动提交验证码]")
                    }
                } else {
                    self.banner = "设备已发出认证请求：屏幕上应该显示验证码了，请在下方输入"
                }
            }
        }
        r.onExit = { [weak self] code in
            guard let self else { return }
            self.isRunning = false
            self.phase = .done
            self.awaitingCode = false
            self.logLine("\n[进程结束，退出码 \(code)]")
            if self.log.contains("throttled") {
                self.banner = "设备端限流（throttled）：等 3-5 分钟再试，期间别重复连接，越点冷却越久"
            } else if code == 0 {
                self.banner = "若看到 EACSSuccess：让设备自己走完进度条并重启，不要动它"
            } else {
                self.banner = "进程非 0 退出：不代表命令没执行，先记录现象，不要直接重试"
            }
        }
        do {
            try r.run(executable: binDir + "/nearby_eacs",
                      args: ["--execute-eacs", device.identifier, "--ack-unsupported-erase"])
        } catch {
            isRunning = false
            phase = .done
            awaitingCode = false
            logLine("启动失败：\(error.localizedDescription)")
        }
    }

    func submitCode() {
        let code = codeInput.trimmingCharacters(in: .whitespaces)
        guard code.count == 6, code.allSatisfy({ $0.isNumber }) else {
            banner = "验证码必须是 6 位数字"
            return
        }
        codeInput = ""
        if promptReady {
            awaitingCode = false
            runner?.write(code + "\n")
            codeSubmitted = true
            logLine("\n[已提交验证码]")
            banner = "验证码已提交，等待设备走进度条"
        } else {
            pendingCode = code
            banner = "验证码已暂存，等设备提示后自动提交"
        }
    }

    func cancelCurrent() {
        runner?.terminate()
    }
}
