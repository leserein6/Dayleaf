#!/bin/sh
set -eu
cd "$(dirname "$0")"
[ "$(uname)" = Darwin ] || { echo "请在 macOS 上编译 SwiftUI 客户端"; exit 1; }
xcrun --find swiftc >/dev/null || { echo "请安装 Xcode 命令行工具"; exit 1; }
app=build/Dayleaf.app
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
arch=$(uname -m)
xcrun swiftc -swift-version 5 -parse-as-library -target "$arch-apple-macosx14.0" -sdk "$(xcrun --show-sdk-path --sdk macosx)" -O Dayleaf.swift PlannerViews.swift -o "$app/Contents/MacOS/Dayleaf"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>Dayleaf</string>
<key>CFBundleDisplayName</key><string>Dayleaf</string>
<key>CFBundleExecutable</key><string>Dayleaf</string>
<key>CFBundleIdentifier</key><string>io.github.leserein6.dayleaf.native</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>2.0</string>
<key>CFBundleVersion</key><string>2</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSHighResolutionCapable</key><true/>
<key>NSAppTransportSecurity</key><dict><key>NSAllowsLocalNetworking</key><true/></dict>
</dict></plist>
PLIST
plutil -lint "$app/Contents/Info.plist"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
echo "已构建 $app ($arch)"
