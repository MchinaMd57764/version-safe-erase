import SwiftUI

@main
struct NearbyEraseApp: App {
    static var holder: AnyObject?
    static var bootOnce = false

    init() {
        // 营销截图用：--no-log 收起日志并切英文
        let args = ProcessInfo.processInfo.arguments
        if args.contains("--no-log") {
            UserDefaults.standard.set(true, forKey: "logCollapsed")
            UserDefaults.standard.set("en", forKey: "uiLang")
        }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .onAppear {
                    // 模拟器自动验证：SIMCTL_CHILD_SKPROBE=1 时启动即跑探测
                    if ProcessInfo.processInfo.environment["SKPROBE"] == "1" {
                        _ = SKProbe.run(instantiate: true)
                    }
                    guard !Self.bootOnce else { return }
                    Self.bootOnce = true
                    let args = ProcessInfo.processInfo.arguments
                    if args.contains("--sweep-test") {
                        // 自动跑：先全量扫描 14 秒，再自动查找，全程落盘 app.log
                        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                            BLEModel.current?.startScan(all: true)
                        }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 16) {
                            BLEModel.current?.sweepAll()
                        }
                    }
                    if args.contains("--selftest") || args.contains("--erase-test") {
                        let r = SKEraseRunner(uuidString: "00000000-0000-0000-0000-000000000000")
                        r.stopBeforeActivate = !args.contains("--erase-test")
                        r.onLog = { print("[AUTOTEST] \($0)") }
                        r.onState = { print("[AUTOTEST] state=\($0)") }
                        Self.holder = r
                        r.start()
                    }
                }
        }
    }
}
