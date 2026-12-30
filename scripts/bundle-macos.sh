#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="Blood Drain"
EXEC_NAME="BloodDrain"
BUNDLE_ID="com.blooddrain.app"
# A release sets these (scripts/package-release.sh). Without a feed the app never updates itself, so
# a local build is not replaced by the latest release.
VERSION="${VERSION:-1.0.0}"
BUILD_NUM="${BUILD_NUM:-1}"
UPDATE_FEED="${UPDATE_FEED:-}"

APP_DIR="$ROOT_DIR/${APP_NAME}.app"
CONTENTS="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS/MacOS"
FRAMEWORKS_DIR="$CONTENTS/Frameworks"
RESOURCES_DIR="$CONTENTS/Resources"

BLOOD_BIN="${BLOOD_BIN:-$HOME/.blood/bin/blood}"
export BLOOD_CC="${BLOOD_CC:-/Library/Developer/CommandLineTools/usr/bin/clang}"

# Locate Homebrew libusb-1.0.0.dylib, unless the caller picked one
LIBUSB_DYLIB="${LIBUSB_DYLIB:-}"
for candidate in ${LIBUSB_DYLIB:+"$LIBUSB_DYLIB"} \
  /opt/homebrew/opt/libusb/lib/libusb-1.0.0.dylib \
  /opt/homebrew/lib/libusb-1.0.0.dylib \
  /usr/local/opt/libusb/lib/libusb-1.0.0.dylib \
  /usr/local/lib/libusb-1.0.0.dylib; do
  if [[ -f "$candidate" ]]; then
    LIBUSB_DYLIB="$candidate"
    break
  fi
done

if [[ -z "$LIBUSB_DYLIB" ]]; then
  echo "error: could not find libusb-1.0.0.dylib (install with: brew install libusb)" >&2
  exit 1
fi

echo "==> Building pure-Blood binary..."
rm -rf "$APP_DIR"
mkdir -p "$MACOS_DIR" "$FRAMEWORKS_DIR" "$RESOURCES_DIR"
(cd "$ROOT_DIR" && "$BLOOD_BIN" build blood_drain.main -o "$MACOS_DIR/$EXEC_NAME")

echo "==> Bundling libusb-1.0.0.dylib into Contents/Frameworks..."
cp -L "$LIBUSB_DYLIB" "$FRAMEWORKS_DIR/libusb-1.0.0.dylib"
chmod 755 "$FRAMEWORKS_DIR/libusb-1.0.0.dylib"

# Rewrite install names so Blood Drain.app has ZERO Homebrew dependencies!
install_name_tool -id "@executable_path/../Frameworks/libusb-1.0.0.dylib" "$FRAMEWORKS_DIR/libusb-1.0.0.dylib"
OLD_LIBUSB_REF="$(otool -L "$MACOS_DIR/$EXEC_NAME" | awk '/libusb-1\.0.*\.dylib/{print $1; exit}')"
if [[ -n "$OLD_LIBUSB_REF" ]]; then
  install_name_tool -change "$OLD_LIBUSB_REF" "@executable_path/../Frameworks/libusb-1.0.0.dylib" "$MACOS_DIR/$EXEC_NAME"
fi

# Strip build-machine Homebrew rpaths if present
for rp in /opt/homebrew/lib /usr/local/lib; do
  install_name_tool -delete_rpath "$rp" "$MACOS_DIR/$EXEC_NAME" 2>/dev/null || true
done

# Include LGPL-2.1 license notice for bundled libusb
for lic in /opt/homebrew/opt/libusb/COPYING /usr/local/opt/libusb/COPYING; do
  if [[ -f "$lic" ]]; then
    cp "$lic" "$RESOURCES_DIR/LGPL-2.1-libusb.txt"
    break
  fi
done

# Build AppIcon.icns from assets/AppIcon-1024.png (generating it via render-icon.swift if absent)
ICON_SRC="$ROOT_DIR/assets/AppIcon-1024.png"
if [[ ! -f "$ICON_SRC" && -f "$ROOT_DIR/scripts/render-icon.swift" ]]; then
  echo "==> Rendering 1024x1024 Liquid Glass AppIcon..."
  /usr/bin/swift "$ROOT_DIR/scripts/render-icon.swift" "$ICON_SRC"
fi
if [[ -f "$ICON_SRC" ]]; then
  echo "==> Generating AppIcon.icns..."
  TMP_ICONSET="$(mktemp -d)/AppIcon.iconset"
  mkdir -p "$TMP_ICONSET"
  MASTER="$ICON_SRC"
  sips -z 16 16     "$MASTER" --out "$TMP_ICONSET/icon_16x16.png"      >/dev/null
  sips -z 32 32     "$MASTER" --out "$TMP_ICONSET/icon_16x16@2x.png"   >/dev/null
  sips -z 32 32     "$MASTER" --out "$TMP_ICONSET/icon_32x32.png"      >/dev/null
  sips -z 64 64     "$MASTER" --out "$TMP_ICONSET/icon_32x32@2x.png"   >/dev/null
  sips -z 128 128   "$MASTER" --out "$TMP_ICONSET/icon_128x128.png"    >/dev/null
  sips -z 256 256   "$MASTER" --out "$TMP_ICONSET/icon_128x128@2x.png" >/dev/null
  sips -z 256 256   "$MASTER" --out "$TMP_ICONSET/icon_256x256.png"    >/dev/null
  sips -z 512 512   "$MASTER" --out "$TMP_ICONSET/icon_256x256@2x.png" >/dev/null
  sips -z 512 512   "$MASTER" --out "$TMP_ICONSET/icon_512x512.png"    >/dev/null
  cp "$MASTER"                      "$TMP_ICONSET/icon_512x512@2x.png"
  iconutil -c icns "$TMP_ICONSET" -o "$RESOURCES_DIR/AppIcon.icns"
  rm -rf "$(dirname "$TMP_ICONSET")"
fi

echo "==> Writing Info.plist & PkgInfo..."
printf 'APPL????' > "$CONTENTS/PkgInfo"
cat > "$CONTENTS/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key>
    <string>${APP_NAME}</string>
    <key>CFBundleDisplayName</key>
    <string>${APP_NAME}</string>
    <key>CFBundleIdentifier</key>
    <string>${BUNDLE_ID}</string>
    <key>CFBundleExecutable</key>
    <string>${EXEC_NAME}</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleSignature</key>
    <string>????</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleShortVersionString</key>
    <string>${VERSION}</string>
    <key>CFBundleVersion</key>
    <string>${BUILD_NUM}</string>
    <key>LSMinimumSystemVersion</key>
    <string>15.0</string>
    <key>LSApplicationCategoryType</key>
    <string>public.app-category.utilities</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSSupportsAutomaticGraphicsSwitching</key>
    <true/>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
    <key>NSAppTransportSecurity</key>
    <dict>
        <!-- Videos on the phone are played through an address on this Mac only. -->
        <key>NSAllowsLocalNetworking</key>
        <true/>
    </dict>
    <key>NSHumanReadableCopyright</key>
    <string>Blood Drain — Pure-Blood Android USB File Transfer for macOS</string>
</dict>
</plist>
PLIST

if [[ -n "$UPDATE_FEED" ]]; then
  echo "==> Enabling updates from $UPDATE_FEED"
  plutil -insert BDUpdateFeed -string "$UPDATE_FEED" "$CONTENTS/Info.plist"
  cp "$ROOT_DIR/release/update-public.pem" "$RESOURCES_DIR/update-public.pem"
fi

echo "==> Ad-hoc code signing Blood Drain.app..."
codesign --force --sign - "$FRAMEWORKS_DIR/libusb-1.0.0.dylib"
codesign --force --deep --sign - "$APP_DIR"
codesign --verify --deep --strict "$APP_DIR"

echo "==> Verifying zero external dylib dependencies..."
otool -L "$MACOS_DIR/$EXEC_NAME"
if otool -L "$MACOS_DIR/$EXEC_NAME" | grep -qE '/opt/homebrew|/usr/local'; then
  echo "error: leaked Homebrew/local dylib reference!" >&2
  exit 1
fi

echo "==> Done! Standalone macOS app bundle ready at:"
echo "    $APP_DIR"
du -sh "$APP_DIR"
