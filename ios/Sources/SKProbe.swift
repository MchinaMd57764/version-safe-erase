import Foundation
import ObjectiveC
import Darwin

/// 只做"能不能用"的探测：加载私有框架、看类在不在、看方法在不在，再尝试初始化。
/// 不连接任何设备、不发任何命令。
enum SKProbe {

    static let framePath = "/System/Library/PrivateFrameworks/SetupKit.framework/SetupKit"

    static func run(instantiate: Bool) -> String {
        var out: [String] = []

        guard dlopen(framePath, RTLD_NOW | RTLD_LOCAL) != nil else {
            let err = dlerror().map { String(cString: $0) } ?? "unknown"
            out.append("dlopen 失败：\(err)")
            write(out.joined(separator: "\n"))
            return out.joined(separator: "\n")
        }
        out.append("dlopen 成功")

        let wanted = ["SKSetupBase", "SKSetupClient", "SKDevice",
                      "SKEventBasicConfigUpdated", "SKAuthenticationRequestEvent",
                      "SKConnection", "CUPairingStream", "SKAuthenticationResponseEvent"]
        for name in wanted {
            guard let cls = NSClassFromString(name) else {
                out.append("· \(name) 不存在")
                continue
            }
            var count: UInt32 = 0
            let total = class_copyMethodList(cls, &count).map { methods -> Int in
                free(methods)
                return Int(count)
            } ?? 0
            out.append("· \(name) 存在（\(total) 个实例方法）")

            if name == "SKSetupClient" {
                let needed = ["setPeerDevice:", "setSetupType:", "setPasswordType:",
                              "setControlFlags:", "setEventHandler:", "setAuthPromptHandler:",
                              "registerEventID:options:eventHandler:completionHandler:",
                              "sendEventID:eventMessage:options:completionHandler:",
                              "activateWithCompletion:", "tryPassword:", "invalidate"]
                for s in needed {
                    let m = class_getInstanceMethod(cls, NSSelectorFromString(s))
                    out.append("    \(m != nil ? "✓" : "✗") \(s)")
                }
            }
        }

        if instantiate, let t = NSClassFromString("SKSetupClient") as? NSObject.Type {
            let obj = t.init()
            out.append("实例化 SKSetupClient 成功：\(type(of: obj))")
            for s in ["setPeerDevice:", "activateWithCompletion:", "tryPassword:"] {
                out.append("    \(obj.responds(to: NSSelectorFromString(s)) ? "✓" : "✗") \(s)")
            }
        }

        write(out.joined(separator: "\n"))
        return out.joined(separator: "\n")
    }

    private static func write(_ text: String) {
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
        if let dir {
            try? text.write(to: dir.appendingPathComponent("skprobe.txt"),
                            atomically: true, encoding: .utf8)
        }
    }
}
