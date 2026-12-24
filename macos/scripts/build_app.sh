#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
REPO_ROOT="$(cd "$ROOT_DIR/.." && pwd)"
cd "$ROOT_DIR"

PACKAGE_RELEASE="${PACKAGE_RELEASE:-0}"
for arg in "$@"; do
    case "$arg" in
        --package)
            PACKAGE_RELEASE=1
            ;;
        -h|--help)
            echo "Usage: $0 [--package]"
            echo "Env: APP_VERSION, APP_BUILD, CODESIGN_IDENTITY, PACKAGE_RELEASE=1"
            exit 0
            ;;
        *)
            echo "Unknown option: $arg" >&2
            exit 1
            ;;
    esac
done

if [[ -z "${APP_VERSION:-}" ]]; then
    if [[ -f "$REPO_ROOT/VERSION" ]]; then
        APP_VERSION="$(tr -d '[:space:]' < "$REPO_ROOT/VERSION")"
    else
        APP_VERSION="0.1.0"
    fi
fi
APP_VERSION="${APP_VERSION#v}"

if [[ -z "${APP_BUILD:-}" ]]; then
    APP_BUILD="$(git -C "$REPO_ROOT" rev-list --count HEAD 2>/dev/null || echo "1")"
fi

echo "Building WearBar v${APP_VERSION} (build ${APP_BUILD}, release)..."
SDK_PATH="$(xcrun --show-sdk-path)"
swift build -c release \
    -Xswiftc -sdk -Xswiftc "$SDK_PATH" \
    -Xswiftc -target -Xswiftc arm64-apple-macosx26.0 \
    -Xlinker -platform_version -Xlinker macos -Xlinker 26.0 -Xlinker 26.0

DIST_DIR="$ROOT_DIR/dist"
APP_DIR="$DIST_DIR/WearBar.app"
CONTENTS_DIR="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
BIN_PATH="$ROOT_DIR/.build/release/WearBar"

rm -rf "$APP_DIR"
mkdir -p "$MACOS_DIR"

cp "$BIN_PATH" "$MACOS_DIR/WearBar"
chmod +x "$MACOS_DIR/WearBar"

cat > "$CONTENTS_DIR/Info.plist" << EOF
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
    <string>${APP_VERSION}</string>
    <key>CFBundleVersion</key>
    <string>${APP_BUILD}</string>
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
if [[ "${GITHUB_ACTIONS:-}" == "true" && -f "${RUNNER_TEMP:-}/wearbar-build.keychain-db" ]]; then
    # release.yml imported a certificate. An omitted name must not silently
    # turn a Developer ID Application build into an ad-hoc build.
    if [[ -z "$SIGN_ID" ]]; then
        SIGN_ID="$(security find-identity -v -p codesigning "$RUNNER_TEMP/wearbar-build.keychain-db" \
            | awk '/^[[:space:]]*[0-9]+\)/ { n++; hash=$2 } END { if (n == 1) print hash }')"
    fi
    if [[ -z "$SIGN_ID" || "$SIGN_ID" == "-" ]]; then
        echo "Expected one valid release signing identity. Check the P12 or set MACOS_CODESIGN_IDENTITY." >&2
        exit 1
    fi
elif [[ -z "$SIGN_ID" ]]; then
    SIGN_ID="$(security find-identity -v -p codesigning 2>/dev/null \
        | awk -F '"' '/Apple Development:/ {print $2; exit}' || true)"
fi

if [[ -n "$SIGN_ID" && "$SIGN_ID" != "-" ]]; then
    codesign --force --deep --sign "$SIGN_ID" "$APP_DIR"
    echo "Signed WearBar.app with identity: $SIGN_ID"
else
    codesign --force --deep --sign - "$APP_DIR"
    echo "Ad-hoc signed WearBar.app. macOS may request Keychain access again after an update."
fi

codesign --verify --verbose=2 "$APP_DIR"

if [[ "$PACKAGE_RELEASE" == "1" ]]; then
    ZIP_NAME="WearBar-${APP_VERSION}-arm64.zip"
    DMG_NAME="WearBar-${APP_VERSION}-arm64.dmg"
    ZIP_PATH="$DIST_DIR/$ZIP_NAME"
    DMG_PATH="$DIST_DIR/$DMG_NAME"
    SUMS_PATH="$DIST_DIR/SHA256SUMS.txt"

    rm -f "$ZIP_PATH" "$DMG_PATH" "$SUMS_PATH"

    echo "Packaging $ZIP_NAME..."
    ditto -c -k --sequesterRsrc --keepParent "$APP_DIR" "$ZIP_PATH"

    echo "Packaging $DMG_NAME..."
    STAGING_DIR="$(mktemp -d "${TMPDIR:-/tmp}/wearbar-dmg.XXXXXX")"
    trap 'rm -rf "$STAGING_DIR"' EXIT
    cp -R "$APP_DIR" "$STAGING_DIR/WearBar.app"
    ln -s /Applications "$STAGING_DIR/Applications"
    hdiutil create -volname "WearBar" -srcfolder "$STAGING_DIR" -ov -format UDZO "$DMG_PATH"

    echo "Generating SHA256SUMS.txt..."
    (
        cd "$DIST_DIR"
        shasum -a 256 "$DMG_NAME" "$ZIP_NAME" > SHA256SUMS.txt
    )

    echo "Release artifacts:"
    ls -lh "$DMG_PATH" "$ZIP_PATH" "$SUMS_PATH"
fi
