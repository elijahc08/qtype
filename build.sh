#!/bin/zsh
set -euo pipefail

project_dir="${0:A:h}"
variant="${QTYPE_BUILD_VARIANT:-main}"
if [[ "$variant" == test ]]; then
  app_name="QType Test"
  bundle_id="com.qtype.mac.test"
  icon_name="QTypeTestIcon"
  zip_name="QType-Test.zip"
elif [[ "$variant" == main ]]; then
  app_name="QType"
  bundle_id="com.qtype.mac"
  icon_name="QTypeIcon"
  zip_name="QType.zip"
else
  echo "QTYPE_BUILD_VARIANT must be main or test." >&2
  exit 2
fi
qtype_build_dir="$(mktemp -d "${TMPDIR:-/tmp}/qtype-build.XXXXXX")"
trap 'rm -rf "$qtype_build_dir"' EXIT
app_dir="$qtype_build_dir/$app_name.app"
binary_dir="$app_dir/Contents/MacOS"
mkdir -p "$binary_dir"
iconset_dir="$qtype_build_dir/$icon_name.iconset"
mkdir -p "$iconset_dir" "$app_dir/Contents/Resources"
for size in 16 32 128 256 512; do
  sips -z "$size" "$size" "$project_dir/Resources/$icon_name.png" --out "$iconset_dir/icon_${size}x${size}.png" >/dev/null
  double_size=$((size * 2))
  sips -z "$double_size" "$double_size" "$project_dir/Resources/$icon_name.png" --out "$iconset_dir/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns -o "$app_dir/Contents/Resources/$icon_name.icns" "$iconset_dir"
cp "$project_dir/Resources/MarkdownPreview.js" "$app_dir/Contents/Resources/MarkdownPreview.js"

swiftc -swift-version 5 -target "$(uname -m)-apple-macos13.0" -Onone \
  -framework AppKit -framework SwiftUI -framework Carbon -framework ServiceManagement -framework WebKit \
  "$project_dir"/Sources/QTypeCore/*.swift "$project_dir"/Sources/QType/*.swift -o "$binary_dir/QType"

cat > "$app_dir/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>CFBundleExecutable</key><string>QType</string>
  <key>CFBundleIdentifier</key><string>$bundle_id</string>
  <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
  <key>CFBundleName</key><string>$app_name</string>
  <key>CFBundleDisplayName</key><string>$app_name</string>
  <key>CFBundleIconFile</key><string>$icon_name</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>2</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSUIElement</key><true/>
  <key>CFBundleDocumentTypes</key><array><dict>
    <key>CFBundleTypeName</key><string>Markdown Note</string>
    <key>CFBundleTypeExtensions</key><array><string>md</string></array>
    <key>CFBundleTypeRole</key><string>Editor</string>
    <key>LSHandlerRank</key><string>Alternate</string>
  </dict></array>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSPrincipalClass</key><string>NSApplication</string>
</dict></plist>
PLIST

codesign --force --sign - "$app_dir"
codesign --verify --deep --strict "$app_dir"
mkdir -p "$project_dir/outputs"
ditto -c -k --sequesterRsrc --keepParent "$app_dir" "$project_dir/outputs/$zip_name"
echo "Built $project_dir/outputs/$zip_name"
