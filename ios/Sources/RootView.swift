import SwiftUI

struct RootView: View {
    @StateObject private var model = BLEModel()
    @AppStorage("uiLang") private var lang: String = "zh"
    @AppStorage("logCollapsed") private var logCollapsed: Bool = false

    private let accent = Color(red: 0.26, green: 0.50, blue: 0.96)

    private var en: Bool { lang == "en" }

    /// 只翻界面文案，日志保持原样（日志是诊断用的）
    private func t(_ zh: String, _ enText: String) -> String { en ? enText : zh }

    private var statusText: String {
        let map: [String: String] = [
            "空闲": "Idle",
            "扫描中": "Scanning",
            "全量扫描中": "Scanning all",
            "查找中": "Searching",
            "已选中推荐设备": "Target selected",
            "没找到目标": "No target",
            "识别中": "Identifying",
            "枚举 GATT": "Enumerating GATT",
            "GATT 已导出": "GATT exported",
            "超时": "Timeout",
            "查找结束": "Search done",
            "连接失败": "Connect failed",
            "已停止": "Stopped",
            "连接中": "Connecting",
            "配置已校验": "Config verified",
            "等验证码": "Waiting for code",
            "配对成功": "Paired",
            "等待设备状态": "Waiting device",
            "正在忙": "Busy"
        ]
        return en ? (map[model.status] ?? model.status) : model.status
    }

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.07, green: 0.08, blue: 0.10),
                                    Color(red: 0.04, green: 0.05, blue: 0.07)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()

            VStack(spacing: 10) {
                header
                deviceCard
                logCard
                Spacer(minLength: 0)
                actions
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 8)
        }
        .preferredColorScheme(.dark)
    }

    private var header: some View {
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(LinearGradient(colors: [Color(red: 0.29, green: 0.49, blue: 0.98),
                                                  Color(red: 0.42, green: 0.31, blue: 0.88)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                Image(systemName: "iphone")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .frame(width: 32, height: 32)

            VStack(alignment: .leading, spacing: 2) {
                Text(t("保版本抹除", "Version-Safe Erase"))
                    .font(.system(size: 17, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                Text(t("扫描 · 保留系统版本原地抹除", "Scan · in-place erase, keep iOS version"))
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.55))
            }

            Spacer()

            Button {
                lang = en ? "zh" : "en"
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "globe")
                        .font(.system(size: 10, weight: .semibold))
                    Text(en ? "中" : "EN")
                        .font(.system(size: 11, weight: .bold))
                }
                .foregroundStyle(.white.opacity(0.85))
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(Capsule().fill(Color.white.opacity(0.10)))
            }
            .buttonStyle(.plain)

            HStack(spacing: 6) {
                Circle()
                    .fill(model.isBusy ? Color.green : Color.white.opacity(0.35))
                    .frame(width: 6, height: 6)
                Text(statusText)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.85))
                    .lineLimit(1)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(Capsule().fill(Color.white.opacity(0.10)))
        }
        .padding(.top, 6)
    }

    private var deviceCard: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "dot.radiowaves.left.and.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.5))
                Text(t("候选设备", "Devices"))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.9))
                Spacer()
                Text("\(model.devices.count)")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.45))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)

            Divider().overlay(Color.white.opacity(0.08))

            if model.devices.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "antenna.radiowaves.left.and.right.slash")
                        .font(.system(size: 22, weight: .light))
                        .foregroundStyle(.white.opacity(0.3))
                    Text(model.isBusy ? t("正在扫描…", "Scanning…") : t("还没有候选设备", "No devices yet"))
                        .font(.system(size: 13))
                        .foregroundStyle(.white.opacity(0.6))
                    Text(t("设备要先进入「两台设备靠近」动画\n才会广播 0x0f / 0x25",
                           "The target must be on the\n\"bring devices close\" screen"))
                        .font(.system(size: 11))
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.white.opacity(0.35))
                }
                .frame(maxWidth: .infinity, minHeight: 120)
            } else {
                ScrollView {
                    LazyVStack(spacing: 5) {
                        ForEach(model.devices) { d in
                            row(d)
                                .onTapGesture { model.selectedID = d.id }
                        }
                    }
                    .padding(8)
                }
                .frame(maxHeight: 190)
            }
        }
        .background(Color.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
            .strokeBorder(Color.white.opacity(0.08), lineWidth: 0.7))
    }

    private func row(_ d: RecoveryDevice) -> some View {
        let sel = model.selectedID == d.id
        return HStack(spacing: 9) {
            Image(systemName: "iphone")
                .font(.system(size: 14))
                .foregroundStyle(sel ? .white : .white.opacity(0.5))
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    Text(String(d.id.prefix(8)) + "…" + String(d.id.suffix(6)))
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundStyle(.white.opacity(sel ? 0.95 : 0.75))
                    if d.isRecovery {
                        Text(t("目标", "TARGET"))
                            .font(.system(size: 7, weight: .bold))
                            .foregroundStyle(.green)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1.5)
                            .background(Capsule().fill(Color.green.opacity(0.16)))
                    }
                }
                Text((d.name.isEmpty ? t("未命名", "unnamed") : d.name) + "  \(d.rssi) dBm")
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.5))
                    .lineLimit(1)
                if !d.identity.isEmpty {
                    Text(d.identity)
                        .font(.system(size: 9.5))
                        .foregroundStyle(.green.opacity(0.85))
                        .lineLimit(1)
                }
            }
            Spacer()
            if d.mfHex.isEmpty == false {
                Text("\(d.mfHex.count / 2)B")
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.3))
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(sel ? AnyShapeStyle(LinearGradient(colors: [accent,
                                                                  Color(red: 0.36, green: 0.36, blue: 0.92)],
                                                         startPoint: .topLeading,
                                                         endPoint: .bottomTrailing))
                          : AnyShapeStyle(Color.clear))
        )
        .contentShape(Rectangle())
    }

    private var logCard: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "terminal")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.5))
                Text(t("运行日志", "Log"))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.9))
                Spacer()
                Button { logCollapsed.toggle() } label: {
                    Image(systemName: logCollapsed ? "chevron.up" : "chevron.down")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.5))
                }
                .buttonStyle(.plain)
                Button { model.clearLog() } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.5))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)

            if !logCollapsed {
                Divider().overlay(Color.white.opacity(0.08))
                logBody
            }
        }
        .frame(maxHeight: logCollapsed ? nil : .infinity)
        .background(Color.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
            .strokeBorder(Color.white.opacity(0.08), lineWidth: 0.7))
    }

    private var logBody: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    Text(model.log.isEmpty ? t("等待操作…", "Waiting for input…") : model.log)
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.8))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                        .id("end")
                }
                .background(Color.black.opacity(0.25))
                .onChange(of: model.log) { _ in
                    withAnimation(.easeOut(duration: 0.12)) { proxy.scrollTo("end", anchor: .bottom) }
                }
            }
        }
    }

    private var actions: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                actionButton(t("扫描", "Scan"), "dot.radiowaves.left.and.right",
                             Color(red: 0.22, green: 0.50, blue: 0.95)) {
                    model.startScan(all: false)
                }
                actionButton(t("全量扫描", "Scan All"), "antenna.radiowaves.left.and.right",
                             Color(red: 0.16, green: 0.60, blue: 0.76)) {
                    model.startScan(all: true)
                }
                actionButton(t("自动查找", "Auto Find"), "scope",
                             Color(red: 0.24, green: 0.44, blue: 0.86)) {
                    model.sweepAll()
                }
            }
            HStack(spacing: 8) {
                actionButton(t("识别设备", "Identify"), "person.badge.key.fill",
                             Color(red: 0.18, green: 0.62, blue: 0.52)) {
                    model.identify()
                }
                actionButton(t("停止", "Stop"), "stop.fill",
                             Color(red: 0.80, green: 0.26, blue: 0.26)) {
                    model.stop()
                }
                actionButton(t("复制日志", "Copy Log"), "doc.on.doc",
                             Color(red: 0.35, green: 0.36, blue: 0.42)) {
                    UIPasteboard.general.string = model.log
                    model.append(t("日志已复制到剪贴板", "Log copied to clipboard"))
                }
            }
            HStack(spacing: 8) {
                actionButton(t("执行抹除", "Erase"), "eraser.fill",
                             Color(red: 0.85, green: 0.22, blue: 0.22)) {
                    model.startErase()
                }
                if model.eraseAwaitingCode {
                    TextField(t("手机上的 6 位码", "6-digit code"), text: $model.eraseCode)
                        .keyboardType(.numberPad)
                        .textFieldStyle(.plain)
                        .font(.system(size: 14, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .padding(.horizontal, 10)
                        .background(Color.white.opacity(0.10),
                                    in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    actionButton(t("提交", "Submit"), "checkmark",
                                 Color(red: 0.22, green: 0.62, blue: 0.38)) {
                        model.submitEraseCode()
                    }
                }
            }
        }
        .padding(.bottom, 6)
    }

    private func actionButton(_ title: String, _ icon: String, _ color: Color,
                              _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            HStack(spacing: 5) {
                Image(systemName: icon).font(.system(size: 12, weight: .semibold))
                Text(title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 11)
            .background(color, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .foregroundStyle(.white)
        }
        .buttonStyle(.plain)
    }
}
