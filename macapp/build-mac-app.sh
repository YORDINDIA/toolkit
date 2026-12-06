#!/usr/bin/env bash
set -euo pipefail

project_root="$(cd "$(dirname "$0")/.." && pwd)"
app_name="Toolkit Love.app"
app_dir="$project_root/dist-mac/$app_name"

(cd "$project_root" && npm run build)
swift build --package-path "$project_root/macapp" -c release
bin_dir="$(swift build --package-path "$project_root/macapp" -c release --show-bin-path)"

rm -rf "$project_root/dist-mac"
mkdir -p "$app_dir/Contents/MacOS" "$app_dir/Contents/Resources"
cp "$bin_dir/ToolkitLoveMac" "$app_dir/Contents/MacOS/ToolkitLoveMac"
cp -R "$project_root/dist" "$app_dir/Contents/Resources/dist"
cp "$project_root/macapp/AppIcon.icns" "$app_dir/Contents/Resources/AppIcon.icns"

# The app copy does not report page views. Remove any Cloudflare Web Analytics script tag from its HTML.
# The CSP meta tag also names the beacon host, so match script tags only.
find "$app_dir/Contents/Resources/dist" -name '*.html' -exec sed -i '' '/<script[^>]*cloudflareinsights/d' {} +
if grep -rlE --include='*.html' '<script[^>]*cloudflareinsights' "$app_dir/Contents/Resources/dist" > /dev/null; then
  echo "Analytics beacon still present in the app copy" >&2
  exit 1
fi
if ! grep -q 'Content-Security-Policy' "$app_dir/Contents/Resources/dist/index.html"; then
  echo "Content-Security-Policy missing from the app copy" >&2
  exit 1
fi

cat > "$app_dir/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDisplayName</key><string>Toolkit Love</string>
  <key>CFBundleExecutable</key><string>ToolkitLoveMac</string>
  <key>CFBundleIdentifier</key><string>love.toolkit.mac</string>
  <key>CFBundleName</key><string>Toolkit Love</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleIconFile</key><string>AppIcon.icns</string>
  <key>CFBundleVersion</key><string>1.0.0</string>
  <key>CFBundleShortVersionString</key><string>1.0.0</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSCameraUsageDescription</key><string>Toolkit Love uses the camera for local webcam tools.</string>
  <key>NSMicrophoneUsageDescription</key><string>Toolkit Love uses the microphone for local dictation.</string>
  <key>NSScreenCaptureUsageDescription</key><string>Toolkit Love captures your screen only when you start a recording tool.</string>
  <key>NSSpeechRecognitionUsageDescription</key><string>Toolkit Love transcribes audio on this Mac.</string>
</dict>
</plist>
PLIST

echo "Built $app_dir"
