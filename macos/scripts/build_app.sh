#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

echo "Building WearBar (release)..."
SDK_PATH="$(xcrun --show-sdk-path)"
swift build -c release \
    -Xswiftc -sdk -Xswiftc "$SDK_PATH" \
    -Xswiftc -target -Xswiftc arm64-apple-macosx26.0 \
    -Xlinker -platform_version -Xlinker macos -Xlinker 26.0 -Xlinker 26.0

APP_DIR="$ROOT_DIR/dist/WearBar.app"
CONTENTS_DIR="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
BIN_PATH="$ROOT_DIR/.build/release/WearBar"

rm -rf "$APP_DIR"
mkdir -p "$MACOS_DIR"

cp "$BIN_PATH" "$MACOS_DIR/WearBar"
chmod +x "$MACOS_DIR/WearBar"

cat > "$CONTENTS_DIR/Info.plist" << 'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key>
    <string>WearBar</string>
    <key>CFBundleIdentifier</key>
    <string>com.wearbar.macos</string>
    <key>CFBundleName</key>
    <string>WearBar</string>
    <key>CFBundleDisplayName</key>
    <string>WearBar</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>0.1.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>26.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
EOF

echo "Built app bundle at: $APP_DIR"

# Sign with a stable identity so macOS Keychain remembers "始终允许" across rebuilds.
SIGN_ID="${CODESIGN_IDENTITY:-}"
if [[ -z "$SIGN_ID" ]]; then
    SIGN_ID="$(security find-identity -v -p codesigning 2>/dev/null \
        | awk -F '"' '/Apple Development:/ {print $2; exit}' || true)"
fi

if [[ -n "$SIGN_ID" ]]; then
    codesign --force --sign "$SIGN_ID" "$APP_DIR"
    echo "Signed WearBar.app with Apple Development identity."
else
    codesign --force --sign - "$APP_DIR"
    echo "Ad-hoc signed WearBar.app (no Apple Development identity found)."
fi

codesign --verify --verbose=2 "$APP_DIR"
