# Nearby Recovery / EACS 跨平台移植可行性（侦察记录）

日期：2026-12-03　设备：iOS 26.6.1 目标机（RECOVERY）　本机：macOS 26.6.2 / Apple Silicon

## 一句话结论

**不是苹果黑盒，而是"公开标准的协议 + 苹果自己的封装"。** 所以理论上是真能搬到
Android / Windows 上的，难点不在密码学，在 BLE 的 GATT 布局和帧格式这两层细节，
必须靠实机抓包补齐。

## 证据（运行时类与方法枚举）

用 `src/nearby_trace.m`（新增的只读侦察工具，`./build/nearby_trace`）加载
`/System/Library/PrivateFrameworks/SetupKit.framework` 后枚举类列表，得到调用链：

```
CBCentralManager / CBPeripheral      ← CoreBluetooth，纯 BLE 传输
   ↓
SKConnection                         ← 传输层：配对 + 加密帧
   - _clientConnectStartBLE
   - _clientPairSetupStart / _clientPairSetupCompleted
   - _clientPairVerifyStart / _clientPairVerifyWithData:
   - _sendFrameType:body:   /  _sendFrameType:unencryptedObject:
   - setPskData:  /  setPassword: / tryPassword: / passwordType
   ↓
CUPairingStream                      ← 真正干加解密的对象
   - encryptData:aadData:error: / decryptData:aadData:error:
   - encryptInputBytes:...outputAuthTagBytes:...error:
   - deriveKeyWithSaltPtr:saltLen:infoPtr:infoLen:keyLen:outputKeyPtr:
   - prepareWithName:isClient:pskData:error:
   - authTagLength
   ↓
SKSetupBase（消息会话层）
   - registerEventID:options:eventHandler:completionHandler:
   - sendEventID:eventMessage:options:completionHandler:
   - _receivedEventID:event:options:
```

这套特征（Pair Setup / Pair Verify / HKDF 派生 + AEAD 带 authTag）就是
**HomeKit 那套配对协议（HAP）**。苹果把它封装成 CUPairing，SetupKit 只是上层使用者。
HAP 的配对流程与非商用规范是公开的，SRP-3072、Curve25519、Ed25519、
ChaCha20-Poly1305 这些原语在 Android / .NET / Rust 上都有成熟实现。

## 已经确定的部分（不用再猜）

- 发现：BLE 广播，Apple 厂商 ID `0x004c` + TLV `0x0f` + action `0x25`
- 业务消息：`eventID = "osrEventID"`，载荷 `{NeRDCommand: NeRDCommandEACS}`
- 状态回传：`{NeRDState: NeRDStateEACSSuccess / NeRDStateEACSFailed}`
- 配置校验：`NeRDIntent=NeRDIntentRecoveryMenu`、`NeRDSupportsMessaging=true`、
  `NeRDSupportsOOBMessaging=true`、`NeRDVersionKey=2`、`NeRDSupportsEACS=false`
- 配对码类型：`passwordType=2`（6 位数字，设备屏幕显示）

## 还缺的三块（只能抓包解决）

| 缺口 | 怎么补 |
| --- | --- |
| GATT 服务 / 特征 UUID，读写方向与属性 | 自己连一次设备枚举 GATT |
| BLE 帧格式（长度头 / 分片 / 是否走 L2CAP CoC） | 同上，或对 SKConnection 收发做 hook |
| 加密帧的 AAD、key 派生 info 串、authTagOverride 的实际值 | hook `CUPairingStream` 的入参 |
| 应用消息的序列化方式（plist？NSKeyedArchiver？） | hook `_sendFrameType:body:` 看明文对象 |

补完这四行，跨平台实现就是纯工程量了，不再是"能不能"的问题。

## 分平台工作量估计（按能写 HAP 的人算）

- **Android**：BLE GATT + HAP 配对 + AEAD + 消息层，1~2 周；无越狱、无 root，
  普通 App 就能做（BLE 权限即可）
- **Windows**：同样 1~2 周，用 C#/C++，BLE 走 WinRT
- **iOS（自实现协议，不碰私有框架）**：和 Android 同一起跑线。CoreBluetooth 的
  central 角色是公开 API，HAP 配对与 AEAD 自己实现即可，**不需要越狱、不需要 root、
  不需要 entitlement**。唯一麻烦是分发：App Store 不会过审，只能自签/侧载
- **iOS 走私有框架捷径（调 SKSetupClient）**：不行，被 entitlement 挡；越狱注入可行
  但那是改系统进程，不是 App

## 下一步（需要设备进「两台设备靠近」动画）

1. 设备进动画 → 广播出现，先枚举 GATT（只读，不配对）
2. 同一会话里 hook SKConnection 与 CUPairingStream，把明文帧和加密参数落盘
3. 拿抓到的样本对齐 HAP 标准实现，先做"能连上、能出码"的最小验证
4. 只在最小验证通过后，才接 EACS 命令

⚠️ 注意：配对是临时配对，每次都要重新走 SRP；设备对连续失败有节流，
抓包阶段也要控制次数，别把设备搞进冷却期。
