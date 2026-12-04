# Version-Safe Erase（保版本抹除）

用 Apple 私有框架 **SetupKit** 直接向处于 **Nearby Recovery（靠近另一台设备）** 环境的 iPhone / iPad
发送一次 **EACS（Erase All Content and Settings，抹掉所有内容和设置）** 命令，
在**不升级系统**的前提下完成原地抹除。提供 macOS 与 iOS 两个客户端。

> ⚠️ 本操作会删除设备上的全部数据，且属于非官方、未经验证的恢复手段。
> 请先读完文末的【风险与限制】。

---

## 原理

Apple 的 Nearby Recovery 兼容列表是**产品层决策**，但固件里的 NeRD 服务中 EACS 状态机是完整的：

```text
NeRDCommandEACS
  → setupCompletedDoEACS
  → TriggerEACS
  → ActionDoEACS
  → Mobile_Obliterate(MarkStart)
  → 成功时清除 boot-command，回报 NeRDStateEACSSuccess
  → CleanupAndReboot
```

`NeRDSupportsEACS=false` 只是固件中写死的标记，命令处理函数并不按它拒绝 EACS。
因此只要通过 SetupKit 扮演一台"协助设备"，与目标机建立 Setup 会话并发出
`osrEventID` / `NeRDCommand: NeRDCommandEACS`，就能触发原地抹除。

本项目只做一件事：**发这一条 EACS 命令**。不下载固件、不发送 `NeRDCommandRecover`、
不自动转入系统更新、不绕过配对验证、不绕过激活锁。

## 两个客户端

| 目录 | 平台 | 说明 |
| --- | --- | --- |
| `macos/` | macOS | SwiftUI 壳，内嵌 `nearby-recovery-eacs` 的 `nearby_eacs` 等二进制。因原工具有 `isatty` 检查并用 `getpass` 读码，必须用 PTY（`openpty` + `posix_spawn`）启动。 |
| `ios/` | iOS 16+ | 在 **iPhone 本机进程内** `dlopen` 私有 `SetupKit.framework`，同一套调用直接跑，无需电脑参与。纯 `swiftc` 编译，产出未签名 ipa，自签安装。 |

iOS 版界面：扫描 / 全量扫描 / 自动查找 / 识别设备 / 停止 / 复制日志 / 执行抹除，
支持中英文切换，运行日志实时落盘到 `Documents/app.log`（配合 `devicectl` 可远程取证）。

### 自动查找的判定

目标机在「靠近另一台设备」页会广播 Apple 的 `0x0f / 0x25` 附近配对数据
（`manufacturerHex = 4c000f03402510`）。但 iOS 对第三方 App **屏蔽/改写了这段 manufacturerData**，
所以 iOS 版改为连接后读 GATT `180A`：

- `2A29` 厂商 = `Apple Inc.`
- `2A24` 型号 = 例如 `iPhone17,2`

逐台连接、读身份、打分，只有「厂商含 Apple 且读到型号」才有资格被推荐，
避免把带 HAP 配对服务的 Mac / HomeKit 设备误判成目标机。

## 编译

### iOS

```bash
cd ios
./build_ios.sh          # 产出 build/保版本抹除.ipa（未签名）
```

然后用你自己的证书自签安装（Sideloadly / AltStore / TrollStore / `codesign` + `devicectl` 均可）。

### macOS

需要先把上游工具编译好：

```bash
git clone https://github.com/dreampiggy/nearby-recovery-eacs.git
cd nearby-recovery-eacs && make && make check
cd ../macos && ./build.sh
```

`build.sh` 默认从 `../nearby-recovery-eacs` 取二进制。

## 风险与限制

- **会删除全部数据**，抹除前请确认设备上没有需要保留的内容。
- 目前只有极少量机型 + 系统版本的成功案例（上游：iPad mini A17 Pro / iPadOS 18.6.2；
  本项目 iOS 版：iPhone 16 Pro Max / iOS 27.2.1）。**不保证其它设备能成功、能保留版本、失败后仍可启动。**
- 目标机必须停在「靠近另一台设备」动画页；插着数据线进入的恢复模式（电脑图标）**不会广播**。
- 设备端有认证节流：反复尝试后屏幕可能不再出码，需要冷却或重进恢复环境。
- 本项目**不能**绕过激活锁，也不能替代 Apple 官方恢复流程。
- 仅供研究与自有设备恢复使用，请遵守当地法律与 Apple 的服务条款。

## 致谢

- [dreampiggy/nearby-recovery-eacs](https://github.com/dreampiggy/nearby-recovery-eacs)
  —— 原始 macOS 端研究与实现、EACS 状态机分析。
- 本仓库的 iOS 端（进程内调用 SetupKit、GATT 身份识别、自签 ipa）为其衍生实现。

## License

未指定。若要开源发布，建议补一个 LICENSE（MIT / Apache-2.0 等），
注意上游仓库的许可条款。

## 预编译包

`dist/VersionSafeErase-unsigned.ipa` 是**未签名**的 iOS 包，不含任何证书或描述文件，
需要用你自己的开发者证书自签后安装（Sideloadly / AltStore / TrollStore / codesign）。
签名后 bundle id 请按自己的描述文件修改。
