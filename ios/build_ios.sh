#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

APP_NAME="保版本抹除"
EXEC="NearbyErase"
SDK="$(xcrun --sdk iphoneos --show-sdk-path)"
OUT="build"
APP="$OUT/Payload/NearbyErase.app"

rm -rf "$OUT"
mkdir -p "$APP"

echo "[1/4] 编译 Swift（arm64 / iOS 16+）…"
swiftc -O -parse-as-library -import-objc-header Sources/SKBridge.h -Xcc -fobjc-arc \
  -target arm64-apple-ios16.0 \
  -sdk "$SDK" \
  -framework SwiftUI -framework CoreBluetooth -framework UIKit \
  Sources/App.swift Sources/BLEModel.swift Sources/RootView.swift Sources/SKProbe.swift Sources/SKErase.m \
  -o "$APP/$EXEC"

echo "[2/4] 放入 Info.plist 与图标…"
cp Info.plist "$APP/Info.plist"
if [ -f AppIcon.png ]; then
  sips -z 120 120 AppIcon.png --out "$APP/AppIcon60x60@2x.png" >/dev/null
  sips -z 180 180 AppIcon.png --out "$APP/AppIcon60x60@3x.png" >/dev/null
  sips -z 1024 1024 AppIcon.png --out "$APP/AppIcon1024.png" >/dev/null
fi

echo "[3/4] 校验…"
plutil -lint "$APP/Info.plist" >/dev/null
if [ ! -f "$APP/$EXEC" ]; then echo "编译产物缺失" >&2; exit 1; fi

echo "[4/4] 打包 ipa（未签名，自签工具直接可用）…"
rm -f "$OUT/$APP_NAME.ipa"
(cd "$OUT" && zip -qry "$APP_NAME.ipa" Payload)

echo "完成：$(pwd)/$OUT/$APP_NAME.ipa"
echo "Sideloadly / AltStore / TrollStore 选这个 ipa，用你自己的证书签。"
