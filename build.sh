#!/bin/zsh
set -euo pipefail

project_dir="${0:A:h}"
qtype_build_dir="$(mktemp -d "${TMPDIR:-/tmp}/qtype-build.XXXXXX")"
trap 'rm -rf "$qtype_build_dir"' EXIT
app_dir="$qtype_build_dir/QType.app"
binary_dir="$app_dir/Contents/MacOS"
mkdir -p "$binary_dir"

swiftc -swift-version 5 -target "$(uname -m)-apple-macos13.0" -Onone \
  -framework AppKit -framework SwiftUI -framework Carbon -framework ServiceManagement \
  "$project_dir"/Sources/QType/*.swift -o "$binary_dir/QType"

cat > "$app_dir/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>CFBundleExecutable</key><string>QType</string>
  <key>CFBundleIdentifier</key><string>com.qtype.mac</string>
  <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
  <key>CFBundleName</key><string>QType</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSPrincipalClass</key><string>NSApplication</string>
</dict></plist>
PLIST

codesign --force --sign - "$app_dir"
codesign --verify --deep --strict "$app_dir"
mkdir -p "$project_dir/outputs"
ditto -c -k --sequesterRsrc --keepParent "$app_dir" "$project_dir/outputs/QType.zip"
rm -rf "$project_dir/outputs/QType.app"
ditto "$app_dir" "$project_dir/outputs/QType.app"
xattr -d com.apple.FinderInfo "$project_dir/outputs/QType.app" 2>/dev/null || true
echo "Built $project_dir/outputs/QType.app and QType.zip"
