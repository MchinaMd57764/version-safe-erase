# Nearby Recovery / EACS — cross-platform feasibility notes

Date: 2026-12-03. Target: iOS 26.6.1 device in RECOVERY. Host: macOS 26.6.2 / Apple Silicon.

## One-line conclusion

**This is not an Apple black box — it is a public protocol wrapped in Apple's own layer.** So porting
it to Android / Windows is theoretically possible. The hard part is not cryptography; it is the BLE
GATT layout and the frame format, both of which need on-device capture to pin down.

## Evidence (runtime class/method enumeration)

`src/nearby_trace.m` (a read-only recon tool, `./build/nearby_trace`) loads
`/System/Library/PrivateFrameworks/SetupKit.framework` and enumerates the class list, yielding this
call chain:

```
CBCentralManager / CBPeripheral      <- CoreBluetooth, pure BLE transport
   |
SKConnection                         <- transport layer: pairing + encrypted frames
   - _clientConnectStartBLE
   - _clientPairSetupStart / _clientPairSetupCompleted
   - _clientPairVerifyStart / _clientPairVerifyWithData:
   - _sendFrameType:body:   /  _sendFrameType:unencryptedObject:
   - setPskData:  /  setPassword: / tryPassword: / passwordType
   |
CUPairingStream                      <- the object that actually does crypto
   - encryptData:aadData:error: / decryptData:aadData:error:
   - encryptInputBytes:...outputAuthTagBytes:...error:
   - deriveKeyWithSaltPtr:saltLen:infoPtr:infoLen:keyLen:outputKeyPtr:
   - prepareWithName:isClient:pskData:error:
   - authTagLength
   |
SKSetupBase (message session layer)
   - registerEventID:options:eventHandler:completionHandler:
   - sendEventID:eventMessage:options:completionHandler:
   - _receivedEventID:event:options:
```

This signature — Pair Setup / Pair Verify / HKDF derivation with AEAD plus an auth tag — is the
**HomeKit pairing protocol (HAP)**. Apple wraps it as CUPairing; SetupKit is just a consumer. HAP
pairing and its non-commercial specification are public, and the primitives it uses (SRP-3072,
Curve25519, Ed25519, ChaCha20-Poly1305) have mature implementations on Android, .NET and Rust.

## Already established (no more guessing)

- Discovery: BLE advertisement, Apple company ID `0x004c` + TLV `0x0f` + action `0x25`
- Business message: `eventID = "osrEventID"`, payload `{NeRDCommand: NeRDCommandEACS}`
- Status reply: `{NeRDState: NeRDStateEACSSuccess / NeRDStateEACSFailed}`
- Config validation: `NeRDIntent=NeRDIntentRecoveryMenu`, `NeRDSupportsMessaging=true`,
  `NeRDSupportsOOBMessaging=true`, `NeRDVersionKey=2`, `NeRDSupportsEACS=false`
- Pairing code type: `passwordType=2` (six digits shown on the device screen)

## The four remaining unknowns (only capture can settle them)

| Gap | How to close it |
| --- | --- |
| GATT service / characteristic UUIDs, read-write direction and properties | Connect once and enumerate GATT yourself |
| BLE frame format (length header / fragmentation / L2CAP CoC or not) | Same, or hook SKConnection send/receive |
| Actual AAD, key-derivation info string, authTagOverride values | Hook the inputs of `CUPairingStream` |
| How app messages are serialized (plist? NSKeyedArchiver?) | Hook `_sendFrameType:body:` and inspect the plaintext object |

Once those four rows are filled in, a cross-platform implementation is pure engineering effort
rather than a feasibility question.

## Effort estimate per platform (assuming someone who can write HAP)

- **Android**: BLE GATT + HAP pairing + AEAD + message layer, 1–2 weeks. No jailbreak, no root —
  an ordinary app can do it with BLE permission.
- **Windows**: similarly 1–2 weeks in C#/C++, BLE over WinRT.
- **iOS (own protocol implementation, no private framework)**: same starting line as Android.
  CoreBluetooth in the central role is public API; implement HAP pairing and AEAD yourself. No
  jailbreak, no root, no entitlement needed. The only friction is distribution: it will not pass
  App Store review, so self-sign / sideload only.
- **iOS via the private-framework shortcut (calling SKSetupClient)**: originally assumed blocked by
  entitlements. **Update:** this turned out to work inside a self-signed app process on iOS 27.2.1 —
  `dlopen` of SetupKit plus runtime `SKSetupClient` calls reached the activation step and performed
  an EACS erase. That path is what this repo's `ios/` client uses.

## Next steps (requires the device on the "bring devices close" screen)

1. Device on the animation screen -> advertisement appears; enumerate GATT first (read-only, no pairing)
2. In the same session, hook SKConnection and CUPairingStream and dump plaintext frames and crypto parameters
3. Align captured samples with a standard HAP implementation; get the minimal "connects and shows a code" working first
4. Only after that minimal check passes, wire in the EACS command

Note: pairing is ephemeral, so SRP runs every time. The device throttles repeated failures, so during
capture keep attempts low and do not push it into a cooldown state.
