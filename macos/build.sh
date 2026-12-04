#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")"

APP="保版本抹除.app"
REPO="../nearby-recovery-eacs"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/bin"

echo "[1/5] 编译 SwiftUI 可执行文件…"
swiftc -O -parse-as-library \
  -target arm64-apple-macos13.0 \
  -framework SwiftUI -framework AppKit \
  Sources/PTYRunner.swift Sources/AppState.swift Sources/ContentView.swift \
  -o "$APP/Contents/MacOS/NearbyRecovery"

echo "[2/5] 拷贝 Info.plist…"
cp Info.plist "$APP/Contents/Info.plist"
printf 'APPL????' > "$APP/Contents/PkgInfo"

echo "[3/5] 嵌入三个二进制引擎…"
for b in nearby_probe nearby_basicconfig nearby_eacs; do
  if [ ! -x "$REPO/build/$b" ]; then
    echo "缺少 $REPO/build/$b，请先在仓库目录执行 make" >&2
    exit 1
  fi
  cp "$REPO/build/$b" "$APP/Contents/Resources/bin/$b"
  chmod +x "$APP/Contents/Resources/bin/$b"
done

echo "[4/5] 拷贝应用图标…"
if [ -f AppIcon.icns ]; then
  cp AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
fi

echo "[5/5] 签名（ad-hoc）…"
codesign --force --deep --sign - "$APP"

DESKTOP_COPY="/Users/$USER/Desktop/$APP"
rm -rf "$DESKTOP_COPY"
cp -R "$APP" "$DESKTOP_COPY"

echo "完成：$(pwd)/$APP"
echo "已同步桌面副本：$DESKTOP_COPY"
echo "双击打开即可，或执行：open \"$(pwd)/$APP\""
