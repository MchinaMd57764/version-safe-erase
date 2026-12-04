# Version-Safe Erase

Erase an iPhone / iPad **in place, without upgrading iOS**, by talking to Apple's private
**SetupKit** framework and sending a single **EACS (Erase All Content and Settings)** command to a
device sitting in the **Nearby Recovery** ("bring another device close") environment.

Two clients are included: a macOS app, and an iOS app that runs on the iPhone itself — no computer
in the loop.

> **Download:** [**v1.0 release**](https://github.com/MchinaMd57764/version-safe-erase/releases/latest) — unsigned ipa, sign it yourself.

> ⚠️ This deletes **all** data on the target device and is an unofficial, unproven recovery path.
> Read [Risks & limitations](#risks--limitations) first.

---

## How it works

Apple's Nearby Recovery compatibility list is a product-level decision, but the NeRD service in
firmware still contains the complete EACS state machine:

```text
NeRDCommandEACS
  → setupCompletedDoEACS
  → TriggerEACS
  → ActionDoEACS
  → Mobile_Obliterate(MarkStart)
  → clears boot-command on success, reports NeRDStateEACSSuccess
  → CleanupAndReboot
```

`NeRDSupportsEACS=false` is a hard-coded flag in firmware; the command handler does not reject EACS
based on it. So if you impersonate an "assisting device" over SetupKit, establish a setup session
with the target, and send `osrEventID` / `NeRDCommand: NeRDCommandEACS`, the in-place erase is
triggered.

This project does exactly one thing: **send that single EACS command**. It does not download
firmware, does not send `NeRDCommandRecover`, does not chain into a system update, does not bypass
pairing verification, and does not bypass Activation Lock.

## Clients

| Directory | Platform | Notes |
| --- | --- | --- |
| `macos/` | macOS | SwiftUI shell embedding the binaries from `nearby-recovery-eacs`. That tool requires a tty (`isatty`) and reads the pairing code via `getpass`, so it must be spawned under a PTY (`openpty` + `posix_spawn`). |
| `ios/` | iOS 16+ | `dlopen`s the private `SetupKit.framework` **inside the iPhone's own process** and drives the same calls. Built with plain `swiftc`; produces an unsigned `.ipa` for self-signing. |

iOS UI: Scan / Scan All / Auto Find / Identify / Stop / Copy Log / Erase, plus a Chinese/English language
toggle. The run log is streamed to `Documents/app.log`, so it can be pulled remotely with
`devicectl`.

### How Auto Find decides

A target sitting on the "bring another device close" screen advertises Apple's `0x0f / 0x25`
nearby-pairing payload (`manufacturerHex = 4c000f03402510`). iOS **blocks or rewrites that
manufacturerData for third-party apps**, so the iOS client instead connects and reads GATT `180A`:

- `2A29` Manufacturer Name = `Apple Inc.`
- `2A24` Model Number = e.g. `iPhone17,2`

It walks the candidates one at a time, reads their identity, and scores them. Only a device whose
manufacturer contains `Apple` **and** that returns a model number is eligible to be recommended —
which keeps Macs and HomeKit accessories (they expose the HAP pairing service too) from being
mistaken for the target.

## Build

### iOS

```bash
cd ios
./build_ios.sh          # produces build/VersionSafeErase.ipa (unsigned)
```

Then self-sign it with your own certificate (Sideloadly / AltStore / TrollStore, or
`codesign` + `devicectl`).

### macOS

Build the upstream tool first:

```bash
git clone https://github.com/dreampiggy/nearby-recovery-eacs.git
cd nearby-recovery-eacs && make && make check
cd ../macos && ./build.sh
```

`build.sh` picks the binaries up from `../nearby-recovery-eacs` by default.

## Prebuilt package

`dist/VersionSafeErase-unsigned.ipa` is an **unsigned** iOS build. It contains no certificate or
provisioning profile and must be signed with your own developer certificate before installing.
Change the bundle identifier to match your own provisioning profile.

## Risks & limitations

- **It erases everything.** Make sure nothing on the device needs to be kept.
- Success has only been observed on a very small set of devices and OS versions (upstream:
  iPad mini A17 Pro / iPadOS 18.6.2; this iOS client: iPhone 16 Pro Max / iOS 27.2.1).
  **No guarantee** it works on other devices, keeps the OS version, or leaves the device bootable.
- The target must be on the "bring another device close" animation screen. Recovery mode
  (cable + computer icon) does **not** advertise, so nothing is discoverable there.
- Devices throttle authentication: after repeated attempts the screen may stop showing a code, and
  you need to cool down or re-enter the recovery environment.
- This **cannot** bypass Activation Lock and is not a replacement for Apple's official recovery flow.
- For research and your own devices only. Follow local law and Apple's terms.

## Credits

- [dreampiggy/nearby-recovery-eacs](https://github.com/dreampiggy/nearby-recovery-eacs) —
  original macOS research and implementation, and the EACS state-machine analysis.
- The iOS client here (in-process SetupKit, GATT identity matching, self-signed ipa) is a
  derivative work built on top of it.

## License

This project is licensed under the **GNU General Public License v3.0** — see [LICENSE](LICENSE).
If you modify it and distribute the result (including shipping a signed ipa or app), you must
release your modified source under the same license. Running it privately is not restricted.

## Third-party notice

[dreampiggy/nearby-recovery-eacs](https://github.com/dreampiggy/nearby-recovery-eacs) published the
original macOS research and the EACS state-machine analysis that this work builds on. That
repository currently ships **no license file**, so its code is "all rights reserved" by default.
Therefore:

- This repository contains **none** of its source files or binaries. The iOS client and the macOS
  UI here are independently written.
- `macos/build.sh` expects you to clone the upstream repository yourself and build it locally; the
  resulting binaries are produced on your machine and are not redistributed here.
- If you build and share the macOS app, you are the one distributing upstream code — check with the
  upstream author first.
