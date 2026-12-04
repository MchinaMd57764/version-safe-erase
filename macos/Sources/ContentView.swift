import SwiftUI

struct ContentView: View {
    @EnvironmentObject var state: AppState
    @Environment(\.colorScheme) private var scheme

    private var accent: Color { Color(red: 0.26, green: 0.50, blue: 0.96) }

    var body: some View {
        VStack(spacing: 0) {
            header

            HStack(alignment: .top, spacing: 12) {
                deviceCard
                logCard
            }
            .padding(.horizontal, 14)
            .padding(.top, 4)
            .frame(maxHeight: .infinity)

            bottomBar
        }
        .background(backgroundView)
        .sheet(isPresented: $state.showEraseSheet) { eraseSheet }
    }

    // MARK: - 背景

    private var backgroundView: some View {
        ZStack {
            if scheme == .dark {
                LinearGradient(
                    colors: [Color(red: 0.098, green: 0.102, blue: 0.118),
                             Color(red: 0.062, green: 0.064, blue: 0.078)],
                    startPoint: .top, endPoint: .bottom
                )
            } else {
                LinearGradient(
                    colors: [Color(red: 0.972, green: 0.975, blue: 0.984),
                             Color(red: 0.925, green: 0.934, blue: 0.950)],
                    startPoint: .top, endPoint: .bottom
                )
            }
        }
        .ignoresSafeArea()
    }

    private var cardFill: Color {
        scheme == .dark ? Color(red: 0.126, green: 0.130, blue: 0.148) : Color.white
    }

    private var cardStroke: Color {
        scheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.10)
    }

    // MARK: - 顶部

    private var header: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(LinearGradient(
                        colors: [Color(red: 0.29, green: 0.49, blue: 0.98),
                                 Color(red: 0.42, green: 0.31, blue: 0.88)],
                        startPoint: .topLeading, endPoint: .bottomTrailing))
                Image(systemName: "iphone")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .frame(width: 34, height: 34)
            .shadow(color: accent.opacity(0.35), radius: 8, x: 0, y: 3)

            VStack(alignment: .leading, spacing: 2) {
                Text("保版本抹除")
                    .font(.system(size: 17, weight: .bold, design: .rounded))
                Text("白苹果 · 保留系统版本 · 原地抹除")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            statusPill
        }
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .padding(.bottom, 10)
    }

    private var statusPill: some View {
        HStack(spacing: 7) {
            Circle()
                .fill(state.isRunning ? Color.green : Color.secondary.opacity(0.45))
                .frame(width: 7, height: 7)
            Text(state.phase.rawValue)
                .font(.system(size: 12, weight: .medium))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Capsule().fill(.quaternary.opacity(0.35)))
        .overlay(Capsule().strokeBorder(cardStroke, lineWidth: 0.5))
    }

    // MARK: - 卡片公用

    private func cardHeader(_ title: String, icon: String, trailing: String? = nil) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)
            Text(title)
                .font(.system(size: 13, weight: .semibold))
            Spacer()
            if let trailing {
                Text(trailing)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }

    // MARK: - 设备卡

    private var deviceCard: some View {
        VStack(spacing: 0) {
            cardHeader("候选设备", icon: "dot.radiowaves.left.and.right", trailing: "\(state.devices.count)")

            Divider().opacity(0.4)

            if state.devices.isEmpty {
                VStack(spacing: 12) {
                    Spacer()
                    Image(systemName: "antenna.radiowaves.left.and.right.slash")
                        .font(.system(size: 26, weight: .light))
                        .foregroundStyle(.tertiary)
                    Text(state.isRunning ? "正在扫描…" : "还没有候选设备")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.secondary)
                    Text("先让设备进入「两台设备靠近」动画\n再点下方「扫描」")
                        .font(.system(size: 11))
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.tertiary)
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 5) {
                        ForEach(state.devices) { d in
                            deviceRow(d)
                                .onTapGesture { state.selectedDevice = d }
                        }
                    }
                    .padding(9)
                }
            }
        }
        .frame(minWidth: 300, idealWidth: 330, maxWidth: 400, maxHeight: .infinity)
        .background(cardFill, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(cardStroke, lineWidth: 0.7))
        .shadow(color: .black.opacity(scheme == .dark ? 0.35 : 0.07), radius: 10, y: 3)
    }

    private func deviceRow(_ d: DeviceItem) -> some View {
        let selected = state.selectedDevice?.identifier == d.identifier
        return HStack(spacing: 10) {
            Image(systemName: "iphone")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(selected ? AnyShapeStyle(.white) : AnyShapeStyle(.secondary))
                .frame(width: 20)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(shortUUID(d.identifier))
                        .font(.system(size: 12, weight: .medium, design: .monospaced))
                        .foregroundStyle(selected ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                    if d.isRecoveryCandidate {
                        Text("RECOVERY")
                            .font(.system(size: 8, weight: .bold))
                            .foregroundStyle(.green)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Color.green.opacity(selected ? 0.24 : 0.14)))
                    }
                }
                HStack(spacing: 8) {
                    Text(d.localName.isEmpty ? "未命名" : d.localName)
                        .font(.system(size: 10))
                        .foregroundStyle(selected ? AnyShapeStyle(.white.opacity(0.78)) : AnyShapeStyle(.secondary))
                        .lineLimit(1)
                    Text("\(d.rssi) dBm")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(selected ? AnyShapeStyle(.white.opacity(0.85)) : AnyShapeStyle(rssiColor(d.rssi)))
                }
            }

            Spacer()
            rssiBars(d.rssi, selected: selected)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(selected ? AnyShapeStyle(LinearGradient(
                    colors: [accent, Color(red: 0.36, green: 0.36, blue: 0.92)],
                    startPoint: .topLeading, endPoint: .bottomTrailing))
                    : AnyShapeStyle(selected ? cardFill : Color.clear))
        )
        .contentShape(Rectangle())
    }

    private func shortUUID(_ s: String) -> String {
        guard s.count > 14 else { return s }
        return String(s.prefix(8)) + "…" + String(s.suffix(6))
    }

    private func rssiColor(_ rssi: Int) -> Color {
        if rssi >= -55 { return .green }
        if rssi >= -70 { return .yellow }
        return .orange
    }

    private func rssiBars(_ rssi: Int, selected: Bool) -> some View {
        let level: Int = rssi >= -50 ? 4 : rssi >= -62 ? 3 : rssi >= -74 ? 2 : 1
        return HStack(spacing: 2) {
            ForEach(1...4, id: \.self) { i in
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(i <= level
                          ? AnyShapeStyle(selected ? Color.white : rssiColor(rssi))
                          : AnyShapeStyle(selected ? Color.white.opacity(0.25) : Color.secondary.opacity(0.22)))
                    .frame(width: 4, height: CGFloat(4 + i * 3))
            }
        }
    }

    // MARK: - 日志卡

    private var logCard: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "terminal")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                Text("运行日志")
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                Button {
                    state.log = ""
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.borderless)
                .help("清空日志")
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)

            Divider().opacity(0.4)

            ScrollViewReader { proxy in
                ScrollView {
                    Text(state.log.isEmpty ? "等待操作…" : state.log)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(state.log.isEmpty ? Color.secondary : Color.primary.opacity(0.92))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .textSelection(.enabled)
                        .id("logEnd")
                }
                .background(
                    (scheme == .dark ? Color.black.opacity(0.22) : Color.black.opacity(0.035))
                )
                .onChange(of: state.log) { _ in
                    withAnimation(.easeOut(duration: 0.15)) {
                        proxy.scrollTo("logEnd", anchor: .bottom)
                    }
                }
            }
        }
        .frame(minWidth: 420, maxWidth: .infinity, maxHeight: .infinity)
        .background(cardFill, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(cardStroke, lineWidth: 0.7))
        .shadow(color: .black.opacity(scheme == .dark ? 0.35 : 0.07), radius: 10, y: 3)
    }

    // MARK: - 底部操作区

    private var bottomBar: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !state.banner.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: "info.circle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(accent)
                    Text(state.banner)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                    Spacer()
                }
            }

            if state.awaitingCode {
                HStack(spacing: 9) {
                    Image(systemName: "number.square.fill")
                        .foregroundStyle(.orange)
                    Text("设备屏幕验证码")
                        .font(.system(size: 12, weight: .medium))
                    TextField("6 位数字", text: $state.codeInput)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 13, design: .monospaced))
                        .frame(width: 110)
                        .onChange(of: state.codeInput) { v in
                            let f = String(v.filter(\.isNumber).prefix(6))
                            if f != v { state.codeInput = f }
                        }
                    Button("提交验证码") { state.submitCode() }
                        .buttonStyle(.borderedProminent)
                        .tint(.orange)
                        .disabled(state.codeInput.count != 6)
                    Text(state.promptReady ? "屏幕已出码，可以提交" : "等待设备出码…")
                        .font(.system(size: 10))
                        .foregroundStyle(state.promptReady ? .orange : .secondary)
                    Spacer()
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(Color.orange.opacity(scheme == .dark ? 0.12 : 0.10))
                )
            }

            HStack(spacing: 9) {
                Button {
                    state.startScan(all: false)
                } label: {
                    Label("扫描", systemImage: "dot.radiowaves.left.and.right")
                }
                .tint(Color(red: 0.22, green: 0.50, blue: 0.95))
                .disabled(state.isRunning)
                .help("只筛选 Nearby Recovery 广播")

                Button {
                    state.startScan(all: true)
                } label: {
                    Label("全量扫描", systemImage: "antenna.radiowaves.left.and.right")
                }
                .tint(Color(red: 0.16, green: 0.60, blue: 0.76))
                .disabled(state.isRunning)
                .help("列出所有 Apple 广播，用于排查扫描不到")

                Divider().frame(height: 22)

                Button {
                    state.startAuthProbe()
                } label: {
                    Label("认证探测", systemImage: "lock.shield")
                }
                .tint(Color(red: 0.92, green: 0.62, blue: 0.16))
                .disabled(state.isRunning || state.selectedDevice == nil)
                .help("只验证码探测，不提交；20 秒断开")

                Button(role: .destructive) {
                    state.prepareErase()
                } label: {
                    Label("执行抹除", systemImage: "trash.slash")
                }
                .tint(Color(red: 0.88, green: 0.26, blue: 0.26))
                .disabled(state.isRunning || state.selectedDevice == nil)
                .help("启动抹除流程，设备出码后再输入验证码")

                Spacer()

                if state.isRunning {
                    Button(role: .destructive) {
                        state.cancelCurrent()
                    } label: {
                        Label("停止", systemImage: "stop.fill")
                    }
                    .tint(Color(red: 0.80, green: 0.24, blue: 0.24))
                }
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        }
        .padding(14)
        .background(cardFill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(cardStroke, lineWidth: 0.7))
        .shadow(color: .black.opacity(scheme == .dark ? 0.35 : 0.07), radius: 10, y: 3)
        .padding(.horizontal, 14)
        .padding(.top, 12)
        .padding(.bottom, 14)
    }

    // MARK: - 抹除确认

    private var eraseSheet: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 9) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                Text("确认执行抹除")
                    .font(.system(size: 16, weight: .semibold))
            }

            Text("这会删除目标设备上的全部数据，且不可恢复。")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 5) {
                bullet("仅在设备已进入「两台设备靠近」动画时使用")
                bullet("设备必须在附近，且屏幕会显示六位验证码")
                bullet("抹除后可能显示「锁定至所有者」，仍需原 Apple ID 激活")
                bullet("若超时或断线：不代表命令没执行，不要直接重试")
            }

            if let d = state.selectedDevice {
                Text("目标设备：\(d.identifier)")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }

            Divider()

            Text("点「开始抹除」后设备会重新发起认证挑战，屏幕出现新的六位验证码；看到后再在 App 底部输入。")
                .font(.system(size: 11))
                .foregroundStyle(.orange)

            HStack {
                Spacer()
                Button("取消") { state.showEraseSheet = false }
                    .keyboardShortcut(.cancelAction)
                Button(role: .destructive) {
                    state.confirmErase()
                } label: {
                    Text("开始抹除")
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(22)
        .frame(width: 440)
    }

    private func bullet(_ s: String) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Text("•").foregroundStyle(.secondary)
            Text(s).font(.system(size: 11)).foregroundStyle(.secondary)
        }
    }
}

@main
struct NearbyRecoveryApp: App {
    @StateObject private var state = AppState()

    var body: some Scene {
        WindowGroup("保版本抹除") {
            ContentView()
                .environmentObject(state)
                .frame(minWidth: 920, minHeight: 600)
        }
        .windowStyle(.titleBar)
    }
}
