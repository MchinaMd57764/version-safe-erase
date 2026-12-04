import Foundation
import CoreBluetooth
import Combine

struct RecoveryDevice: Identifiable, Equatable {
    let id: String
    var name: String
    var rssi: Int
    var isRecovery: Bool
    var mfHex: String
    var identity: String = ""
    var lastSeen: Date
}

/// 只做发现与 GATT 枚举：不配对、不写特征、不发任何业务命令。
final class BLEModel: NSObject, ObservableObject {

    @Published var devices: [RecoveryDevice] = []
    @Published var selectedID: String? = nil
    @Published var log: String = ""
    @Published var isBusy: Bool = false
    @Published var status: String = "空闲"
    @Published var showAll: Bool = false
    @Published var eraseAwaitingCode: Bool = false
    @Published var eraseCode: String = ""
    @Published var eraseState: String = ""

    static weak var current: BLEModel?
    private var runner: SKEraseRunner?
    private var identifyMode = false
    private var serviceUUIDs: [String] = []
    @Published var sweeping: Bool = false
    private var sweepQueue: [String] = []
    private var sweepCurrent: String?
    // 逐台打分：不再"见到 HAP 就锁"，改读完 180A 身份后统一比较
    private var sweepScores: [String: Int] = [:]
    private var sweepNames: [String: [String: String]] = [:]
    private var sweepRSSI: [String: Int] = [:]

    private var central: CBCentralManager!
    private var peripherals: [String: CBPeripheral] = [:]
    private var pendingServices = 0
    private var pendingScan = false
    private var timeoutItem: DispatchWorkItem?

    override init() {
        super.init()
        BLEModel.current = self
        central = CBCentralManager(delegate: self, queue: .main,
                                   options: [CBCentralManagerOptionShowPowerAlertKey: false])
    }

    // MARK: - 日志

    private func stamp() -> String {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f.string(from: Date())
    }

    func append(_ s: String) {
        let line = "[\(stamp())] \(s)\n"
        log += line
        if log.count > 60_000 { log = String(log.suffix(50_000)) }
        guard let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first?
            .appendingPathComponent("app.log") else { return }
        if let h = try? FileHandle(forWritingTo: url) {
            h.seekToEndOfFile()
            if let d = line.data(using: .utf8) { h.write(d) }
            try? h.close()
        } else {
            try? line.write(to: url, atomically: true, encoding: .utf8)
        }
    }

    func clearLog() { log = "" }

    // MARK: - 扫描

    func startScan(all: Bool) {
        guard !isBusy else { return }
        showAll = all
        devices.removeAll()
        peripherals.removeAll()
        selectedID = nil
        status = all ? "全量扫描中" : "扫描中"
        isBusy = true
        if central.state == .poweredOn {
            beginScan()
        } else {
            pendingScan = true
            append("蓝牙未就绪（state=\(central.state.rawValue)），等授权/开启后自动开始")
        }
    }

    private func beginScan() {
        central.scanForPeripherals(withServices: nil,
                                   options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
        append(showAll ? "开始全量扫描（所有 Apple 广播）" : "开始扫描：只要 TLV 0x0f / action 0x25")
    }

    // MARK: - 自动查找：按信号强弱逐台连一遍，命中 HAP 配对服务就停

    func sweepAll() {
        guard !isBusy else { append("正在忙，先点「停止」"); return }
        if central.isScanning { central.stopScan() }
        let candidates = devices.filter { d in
            let n = d.name.lowercased()
            return d.rssi >= -72 && !n.contains("mac")
        }
        guard !candidates.isEmpty else {
            append("列表里没有候选，先做一次全量扫描")
            return
        }
        sweepQueue = candidates.map { $0.id }
        sweepScores.removeAll(); sweepNames.removeAll(); sweepRSSI.removeAll()
        for d in candidates { sweepRSSI[d.id] = d.rssi }
        sweeping = true
        isBusy = true
        append("自动查找：共 \(sweepQueue.count) 台候选，逐台读身份（不配对）")
        nextSweep()
    }

    /// 一台设备读完就结算分数，然后断开去读下一台
    private func finishSweepDevice(_ p: CBPeripheral) {
        let sid = p.identifier.uuidString
        guard sweeping, sweepCurrent == sid else { return }
        let info = sweepNames[sid] ?? [:]
        var score = sweepScores[sid] ?? 0
        var why: [String] = []
        if let m = info["2A29"], !m.isEmpty {
            if m.lowercased().contains("apple") { score += 60; why.append("厂商=\(m)") }
            else { why.append("厂商=\(m)") }
        }
        if let mod = info["2A24"], !mod.isEmpty { score += 15; why.append("型号=\(mod)") }
        if let sn = info["2A25"], !sn.isEmpty { score += 10 }
        let r = sweepRSSI[sid] ?? -100
        if r >= -60 { score += 5 } else if r >= -72 { score += 2 }
        sweepScores[sid] = score
        append("  \(sid.prefix(8)) 得分 \(score)\(why.isEmpty ? "" : "（" + why.joined(separator: "，") + "）")")
        // 厂商是 Apple 且读到了型号，基本就是目标机，后面不用再扫
        if score >= 80 {
            append("  已经很像目标机，停止继续遍历")
            sweepQueue.removeAll()
        }
        timeoutItem?.cancel()
        central.cancelPeripheralConnection(p)
    }

    /// 遍历完统一排名：只有「厂商是 Apple 且读到型号」才有资格被推荐
    private func pickBestSweepResult() {
        func info(_ id: String) -> (mf: String, md: String) {
            (sweepNames[id]?["2A29"] ?? "", sweepNames[id]?["2A24"] ?? "")
        }
        let ranked = sweepScores.filter { $0.value >= 20 }.sorted { $0.value > $1.value }
        let qualified = ranked.filter { id, _ in
            let i = info(id)
            return i.mf.lowercased().contains("apple") && !i.md.isEmpty
        }

        if ranked.isEmpty == false {
            append("—— 读到的设备（只列有意义的前 3 台）——")
            for (id, sc) in ranked.prefix(3) {
                let i = info(id)
                let tag = (i.mf.lowercased().contains("apple") && !i.md.isEmpty) ? " ✔" : "  ✘ 无 Apple 厂商/型号"
                append("  \(id.prefix(8))  \(sc) 分  \(i.mf.isEmpty ? "无厂商" : i.mf)\(i.md.isEmpty ? "" : " / \(i.md)")\(tag)")
            }
        }

        guard let best = qualified.first else {
            status = "没找到目标"
            append("自动查找结束：没有一台同时具备「Apple 厂商 + 型号」，不做推荐")
            append("请确认目标机停在「靠近另一台设备」画面（插着数据线时不会广播），再全量扫描后重试")
            return
        }

        selectedID = best.key
        status = "已选中推荐设备"
        identifyMode = false
        if let i = devices.firstIndex(where: { $0.id == best.key }) {
            devices[i].isRecovery = true
            let inf = info(best.key)
            devices[i].identity = [inf.mf, inf.md].filter { !$0.isEmpty }.joined(separator: " / ")
        }
        let inf = info(best.key)
        append("★ 推荐 \(best.key.prefix(8))（\(best.value) 分，厂商 \(inf.mf)，型号 \(inf.md)）")
        append("如果还是不对，就在列表里手动选那台再点「执行抹除」")
    }

    private func nextSweep() {
        guard sweeping else { return }
        timeoutItem?.cancel()
        sweepCurrent = nil
        guard !sweepQueue.isEmpty else {
            sweeping = false
            isBusy = false
            pickBestSweepResult()
            return
        }
        let id = sweepQueue.removeFirst()
        guard let p = peripherals[id] else { nextSweep(); return }
        sweepCurrent = id
        identifyMode = true
        pendingServices = 0
        serviceUUIDs = []
        status = "查找中"
        append("探测 \(id.prefix(8))…")
        central.connect(p, options: nil)

        let item = DispatchWorkItem { [weak self] in
            guard let self, self.sweeping, self.sweepCurrent == id else { return }
            self.append("  \(id.prefix(8)) 连接超时，跳过")
            self.sweepCurrent = nil
            self.central.cancelPeripheralConnection(p)
            self.nextSweep()
        }
        timeoutItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 5, execute: item)
    }

    // MARK: - 识别设备（iOS 可能不给 0x0f 广播内容，就靠连接后读设备信息认人）

    func identify() {
        guard let id = selectedID, let p = peripherals[id] else {
            append("先选中一台设备（全量扫描里 RSSI 最强、名字为空的那台多半就是）")
            return
        }
        if central.isScanning { central.stopScan() }
        identifyMode = true
        serviceUUIDs = []
        isBusy = true
        status = "识别中"
        append("识别 \(id)…（只读设备信息，不配对）")
        central.connect(p, options: nil)

        let item = DispatchWorkItem { [weak self] in
            guard let self, self.isBusy else { return }
            self.append("识别超时，断开")
            self.central.cancelPeripheralConnection(p)
            self.isBusy = false
            self.status = "超时"
        }
        timeoutItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 20, execute: item)
    }

    // MARK: - 抹除

    func selfTestErase() {
        guard let id = selectedID else { append("先选中一台设备再自检"); return }
        append("自检：只跑到激活前，不连设备")
        let r = SKEraseRunner(uuidString: id)
        r.stopBeforeActivate = true
        r.onLog = { [weak self] line in self?.append(line) }
        r.onState = { [weak self] st in self?.status = st }
        runner = r
        r.start()
    }

    func startErase() {
        guard !isBusy else { append("正在扫描/枚举，先停止"); return }
        guard let id = selectedID else {
            append("先选中一台 RECOVERY 设备")
            return
        }
        if let r = runner { r.cancel() }
        append("启动抹除流程 → \(id)")
        status = "连接中"
        eraseState = "连接中"
        let r = SKEraseRunner(uuidString: id)
        r.onLog = { [weak self] line in
            guard let self else { return }
            self.append(line)
        }
        r.onPrompt = { [weak self] _, _ in
            guard let self else { return }
            self.eraseAwaitingCode = true
            self.status = "等验证码"
        }
        r.onState = { [weak self] s in
            guard let self else { return }
            self.eraseState = s
            self.status = s
            if s == "完成" || s == "失败" || s == "已停止" { self.eraseAwaitingCode = false }
        }
        runner = r
        r.start()
    }

    func submitEraseCode() {
        let code = eraseCode.trimmingCharacters(in: .whitespacesAndNewlines)
        runner?.submitCode(code)
        eraseAwaitingCode = false
        eraseCode = ""
    }

    func cancelErase() {
        runner?.cancel()
        runner = nil
        eraseAwaitingCode = false
        status = "已停止"
        isBusy = false
    }

    func stop() {
        if central.isScanning { central.stopScan() }
        for (_, p) in peripherals where p.state != .disconnected {
            central.cancelPeripheralConnection(p)
        }
        pendingScan = false
        timeoutItem?.cancel()
        isBusy = false
        status = "已停止"
        append("已停止")
        if devices.contains(where: { $0.isRecovery }) == false {
            append("提示：没扫到 RECOVERY 广播。目标机要停在「靠近另一台设备」动画页——"
                + "插着数据线时不会广播，拔线后屏幕上出现靠近动画才开始发。")
        }
    }

    // MARK: - GATT 枚举

    func dumpGATT() {
        guard let id = selectedID, let p = peripherals[id] else {
            append("先选中一台设备")
            return
        }
        if central.isScanning { central.stopScan() }
        pendingScan = false
        isBusy = true
        status = "连接中"
        append("连接 \(id) …（只枚举 GATT，不配对）")
        central.connect(p, options: nil)

        let item = DispatchWorkItem { [weak self] in
            guard let self, self.isBusy else { return }
            self.append("连接/枚举超时，断开")
            self.central.cancelPeripheralConnection(p)
            self.isBusy = false
            self.status = "超时"
        }
        timeoutItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 20, execute: item)
    }

    // MARK: - 广播解析

    private func parse(_ data: Data) -> (Bool, String) {
        let hex = data.map { String(format: "%02x", $0) }.joined()
        guard data.count >= 2, data[0] == 0x4c, data[1] == 0x00 else { return (false, hex) }
        var i = 2
        while i + 1 < data.count {
            let type = data[i]
            let len = Int(data[i + 1])
            let v = i + 2
            if v + len > data.count { break }
            // TLV 0x0f 的 value = [flags, nearbyActionType, length]
            // 例 4c000f03402510 → flags=0x40, type=0x25, length=0x10
            if type == 0x0f, len >= 3, data[v + 1] == 0x25 || data[v] == 0x25 {
                return (true, hex)
            }
            i = v + len
        }
        return (false, hex)
    }

    private func props(_ p: CBCharacteristicProperties) -> String {
        var a: [String] = []
        if p.contains(.broadcast) { a.append("broadcast") }
        if p.contains(.read) { a.append("read") }
        if p.contains(.writeWithoutResponse) { a.append("writeNoResp") }
        if p.contains(.write) { a.append("write") }
        if p.contains(.notify) { a.append("notify") }
        if p.contains(.indicate) { a.append("indicate") }
        if p.contains(.authenticatedSignedWrites) { a.append("authWrite") }
        if p.contains(.extendedProperties) { a.append("ext") }
        return a.isEmpty ? "-" : a.joined(separator: "|")
    }
}

extension BLEModel: CBCentralManagerDelegate {

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        append("蓝牙状态：\(stateText(central.state))")
        if central.state == .poweredOn, pendingScan {
            pendingScan = false
            beginScan()
        }
    }

    private func stateText(_ s: CBManagerState) -> String {
        switch s {
        case .poweredOn: return "已开启"
        case .poweredOff: return "已关闭"
        case .unauthorized: return "未授权"
        case .unsupported: return "不支持"
        case .resetting: return "重置中"
        default: return "未知(\(s.rawValue))"
        }
    }

    func centralManager(_ central: CBCentralManager,
                        didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any],
                        rssi RSSI: NSNumber) {
        let id = peripheral.identifier.uuidString
        peripherals[id] = peripheral

        let mf = advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data
        let sd = advertisementData[CBAdvertisementDataServiceDataKey] as? [CBUUID: Data]
        let uuids = advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID]
        let name = (advertisementData[CBAdvertisementDataLocalNameKey] as? String) ?? peripheral.name ?? ""
        var isRec = false
        var hex = ""
        if let mf { let r = parse(mf); isRec = r.0; hex = r.1 }
        let sdHex = sd.map { dict in dict.values.map { v in v.map { String(format: "%02x", $0) }.joined() }.joined(separator: ";") }
        // 兜底：recovery 广播若换了承载方式，也会落到 ServiceData 里
        if !isRec, let sdHex {
            if sdHex.contains("4c00") || sdHex.contains("0f25") { isRec = true; hex = sdHex }
        }

        if !showAll && !isRec { return }

        let item = RecoveryDevice(id: id, name: name, rssi: RSSI.intValue,
                                  isRecovery: isRec, mfHex: hex, lastSeen: Date())
        if let idx = devices.firstIndex(where: { $0.id == id }) {
            devices[idx] = item
        } else {
            devices.append(item)
            devices.sort { $0.rssi > $1.rssi }
            append("发现 \(id.prefix(8))… \(isRec ? "RECOVERY" : "非恢复广播") rssi=\(RSSI.intValue)"
                + (hex.isEmpty ? " mf=(空)" : " mf=\(hex)"))
            var detail: [String] = []
            if !name.isEmpty { detail.append("name=\(name)") }
            if let sdHex { detail.append("sd=\(sdHex)") }
            if let uuids, !uuids.isEmpty {
                detail.append("uuids=" + uuids.map { $0.uuidString.prefix(8) }.joined(separator: ","))
            }
            if let d = mf, hex.isEmpty { detail.append("mf=\(d.map { String(format: "%02x", $0) }.joined())") }
            append("  → " + (detail.isEmpty ? "无载荷" : detail.joined(separator: " ")))
        }
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        append(identifyMode ? "已连接，开始读取设备信息" : "已连接，开始枚举服务")
        status = identifyMode ? "识别中" : "枚举 GATT"
        peripheral.delegate = self
        peripheral.discoverServices(nil)
    }

    func centralManager(_ central: CBCentralManager,
                        didFailToConnect peripheral: CBPeripheral, error: Error?) {
        append("连接失败：\(error?.localizedDescription ?? "-")")
        timeoutItem?.cancel()
        if sweeping { sweepCurrent = nil; nextSweep(); return }
        isBusy = false
        status = "连接失败"
    }

    func centralManager(_ central: CBCentralManager,
                        didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        append("已断开" + (error.map { "（\($0.localizedDescription)）" } ?? ""))
        if sweeping { sweepCurrent = nil; nextSweep(); return }
        if isBusy {
            isBusy = false
            status = "空闲"
        }
    }
}

extension BLEModel: CBPeripheralDelegate {

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        if let error { append("服务枚举失败：\(error.localizedDescription)") }
        let services = peripheral.services ?? []
        pendingServices = services.count
        append("发现 \(services.count) 个服务")
        if services.isEmpty {
            finishGATT(peripheral)
            return
        }
        if sweeping {
            let sid = peripheral.identifier.uuidString
            var score = 0
            var marks: [String] = []
            let uuids = services.map { $0.uuid.uuidString.uppercased() }
            let hasHAP = uuids.contains { $0.hasPrefix("D0611E78") }
            let hasPairData = uuids.contains { $0.hasPrefix("8667556C") }
            let hasDevInfo = uuids.contains { $0.hasPrefix("180A") }
            if hasHAP { score += 20; marks.append("HAP配对") }
            if hasPairData { score += 5; marks.append("配对数据") }
            if hasDevInfo { score += 5; marks.append("设备信息180A") }
            sweepScores[sid] = (sweepScores[sid] ?? 0) + score
            if marks.isEmpty {
                append("  \(sid.prefix(8)) 没有任何已知服务，跳过")
                central.cancelPeripheralConnection(peripheral)
                return
            }
            append("  \(sid.prefix(8)) 有 \(marks.joined(separator: "、"))")
            if let info = services.first(where: { $0.uuid.uuidString.uppercased().hasPrefix("180A") }) {
                pendingServices = 1
                peripheral.discoverCharacteristics(nil, for: info)
                let p = peripheral
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
                    self?.finishSweepDevice(p)
                }
                return
            }
            // 没有 180A 就读不到厂商标识，只留 HAP 分
            central.cancelPeripheralConnection(peripheral)
            return
        }
        for s in services {
            append("[service] \(s.uuid.uuidString) primary=\(s.isPrimary)")
            serviceUUIDs.append(s.uuid.uuidString)
            peripheral.discoverCharacteristics(nil, for: s)
        }
    }

    func peripheral(_ peripheral: CBPeripheral,
                    didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        if let error { append("特征枚举失败：\(error.localizedDescription)") }
        for c in service.characteristics ?? [] {
            append("   - \(c.uuid.uuidString) props=\(props(c.properties))")
        }
        if identifyMode, service.uuid.uuidString.uppercased().hasPrefix("180A") {
            for c in service.characteristics ?? [] {
                peripheral.readValue(for: c)
            }
        }
        if pendingServices > 0 { pendingServices -= 1 }
        if pendingServices == 0 { finishGATT(peripheral) }
    }

    func peripheral(_ peripheral: CBPeripheral,
                    didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard identifyMode else { return }
        let name: String
        switch characteristic.uuid.uuidString.uppercased() {
        case "2A29": name = "厂商"
        case "2A24": name = "型号"
        case "2A25": name = "序列号"
        case "2A26": name = "固件"
        case "2A27": name = "硬件"
        default: name = characteristic.uuid.uuidString
        }
        let text = characteristic.value.map { String(data: $0, encoding: .utf8) ?? "\($0.count) 字节" } ?? "空"
        if sweeping {
            let sid = sweepCurrent ?? peripheral.identifier.uuidString
            var info = sweepNames[sid] ?? [:]
            info[characteristic.uuid.uuidString.uppercased()] = text
            sweepNames[sid] = info
        }
        let tag = sweeping ? "  [\(String((sweepCurrent ?? "").prefix(8)))] " : "  · "
        append("\(tag)\(name) = \(text)")
    }

    private func finishGATT(_ peripheral: CBPeripheral) {
        if sweeping { return }
        if identifyMode {
            identifyMode = false
            let hasHAP = serviceUUIDs.contains { $0.uppercased().hasPrefix("D0611E78") }
            let hasPair = serviceUUIDs.contains { $0.uppercased().hasPrefix("8667556C") }
            append(hasHAP
                ? "判定：这是带 HAP 配对服务的设备（候选恢复机）"
                : "判定：没有 HAP 配对服务，不像恢复机")
            _ = hasPair
        }
        timeoutItem?.cancel()
        append("枚举完成，断开连接")
        central.cancelPeripheralConnection(peripheral)
        isBusy = false
        status = "GATT 已导出"
    }
}
