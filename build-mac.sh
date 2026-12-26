#!/bin/sh
set -eu
cd "$(dirname "$0")"
[ "$(uname)" = Darwin ] || { echo "请在 macOS 上编译 SwiftUI 客户端"; exit 1; }
xcrun --find swiftc >/dev/null || { echo "请安装 Xcode 命令行工具"; exit 1; }
app=build/Dayleaf.app
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
sdk=$(xcrun --sdk macosx --show-sdk-path)
if [ "${CI:-}" = true ] || [ "${DAYLEAF_TEST:-}" = 1 ]; then
  xcrun swiftc -swift-version 5 -parse-as-library -D STORE_TEST -sdk "$sdk" Dayleaf.swift PlannerViews.swift LocalStore.swift -o build/StoreCheck
  ./build/StoreCheck
  xcrun swiftc -swift-version 5 -parse-as-library -D MCP_CHECK -sdk "$sdk" Dayleaf.swift PlannerViews.swift LocalStore.swift MCP.swift -o build/MCPCheck
  ./build/MCPCheck
fi
for arch in arm64 x86_64; do
  xcrun swiftc -swift-version 5 -parse-as-library -target "$arch-apple-macosx13.0" -sdk "$sdk" -O Dayleaf.swift PlannerViews.swift LocalStore.swift -o "build/Dayleaf-$arch"
  xcrun swiftc -swift-version 5 -parse-as-library -D MCP_SERVER -target "$arch-apple-macosx13.0" -sdk "$sdk" Dayleaf.swift PlannerViews.swift LocalStore.swift MCP.swift -o "build/mcp-$arch"
  xcrun otool -l "build/Dayleaf-$arch" | grep -E 'minos 13[.]0([.]0)?$'
done
xcrun lipo -create build/Dayleaf-arm64 build/Dayleaf-x86_64 -output "$app/Contents/MacOS/Dayleaf"
xcrun lipo "$app/Contents/MacOS/Dayleaf" -verify_arch x86_64 arm64
helper="$app/Contents/MacOS/dayleaf-mcp"
xcrun lipo -create build/mcp-arm64 build/mcp-x86_64 -output "$helper"
xcrun lipo "$helper" -verify_arch x86_64 arm64
codesign --force --sign - "$helper"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>Dayleaf</string>
<key>CFBundleDisplayName</key><string>Dayleaf</string>
<key>CFBundleExecutable</key><string>Dayleaf</string>
<key>CFBundleIdentifier</key><string>io.github.leserein6.dayleaf.native</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>2.3</string>
<key>CFBundleVersion</key><string>5</string>
<key>LSMinimumSystemVersion</key><string>13.0</string>
<key>NSHighResolutionCapable</key><true/>
<key>NSAppTransportSecurity</key><dict><key>NSAllowsLocalNetworking</key><true/></dict>
</dict></plist>
PLIST
plutil -lint "$app/Contents/Info.plist"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
printf '%s\n' '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18"}}' | "$helper" | grep -q 'serverInfo'
echo "已构建 $app (arm64 + x86_64)"
