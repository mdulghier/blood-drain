#!/usr/bin/env bash
# Builds what a GitHub release holds: the zipped app, and the signed manifest installed apps read.
#
#   VERSION=1.0.7 REPO=owner/name UPDATE_PRIVATE_KEY="$(cat key.pem)" scripts/package-release.sh
#
# Writes dist/. FEED_BASE and ASSET_BASE replace the GitHub URLs, to rehearse an update from disk.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
: "${VERSION:?set VERSION, such as 1.0.7}"
: "${REPO:?set REPO to owner/name}"
: "${UPDATE_PRIVATE_KEY:?set UPDATE_PRIVATE_KEY to the PEM that signs updates}"
FEED_BASE="${FEED_BASE:-https://github.com/$REPO/releases/latest/download}"
ASSET_BASE="${ASSET_BASE:-https://github.com/$REPO/releases/download/v$VERSION}"

DIST="${DIST:-$ROOT_DIR/dist}"
APP="$ROOT_DIR/Blood Drain.app"
ZIP="Blood-Drain-$VERSION.zip"
OPENSSL=/usr/bin/openssl
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

# Homebrew installs a libusb that only loads on the build machine's macOS or later. Bundle its
# macOS 15 build instead, the oldest version the app supports. To move to a newer libusb, copy the
# arm64_sequoia digest from https://formulae.brew.sh/api/formula/libusb.json.
LIBUSB_SHA256=a8d271bd5d9e7065987960caa52a9130d7fe6321ff1bad751499e465d0413e38 # 1.0.30
echo "==> Fetching libusb for macOS 15..."
curl -fsSL --retry 3 -H "Authorization: Bearer QQ==" -o "$WORK/libusb.tar.gz" \
  "https://ghcr.io/v2/homebrew/core/libusb/blobs/sha256:$LIBUSB_SHA256"
echo "$LIBUSB_SHA256  $WORK/libusb.tar.gz" | shasum -a 256 -c -
tar -xzf "$WORK/libusb.tar.gz" -C "$WORK"
LIBUSB_DYLIB="$(find "$WORK/libusb" -name libusb-1.0.0.dylib | head -1)"

VERSION="$VERSION" BUILD_NUM="${BUILD_NUM:-1}" UPDATE_FEED="$FEED_BASE/latest.json" \
  LIBUSB_DYLIB="$LIBUSB_DYLIB" "$ROOT_DIR/scripts/bundle-macos.sh"

MIN_MACOS="$(plutil -extract LSMinimumSystemVersion raw "$APP/Contents/Info.plist")"
for binary in "$APP/Contents/MacOS/BloodDrain" "$APP/Contents/Frameworks/libusb-1.0.0.dylib"; do
  needs="$(otool -l "$binary" | awk '/minos/{print $2; exit}')"
  if [[ "$(printf '%s\n%s\n' "$needs" "$MIN_MACOS" | sort -V | tail -1)" != "$MIN_MACOS" ]]; then
    echo "error: $(basename "$binary") needs macOS $needs, but the app promises $MIN_MACOS" >&2
    exit 1
  fi
done

echo "==> Zipping and signing..."
rm -rf "$DIST"
mkdir -p "$DIST"
ditto -c -k --sequesterRsrc --keepParent "$APP" "$DIST/$ZIP"
SHA256="$("$OPENSSL" dgst -sha256 -r "$DIST/$ZIP" | cut -c1-64)"
printf '{"version":"%s","url":"%s","sha256":"%s","min_macos":"%s"}\n' \
  "$VERSION" "$ASSET_BASE/$ZIP" "$SHA256" "$MIN_MACOS" > "$DIST/latest.json"

(umask 077 && printf '%s\n' "$UPDATE_PRIVATE_KEY" > "$WORK/key.pem")
"$OPENSSL" dgst -sha256 -sign "$WORK/key.pem" -out "$DIST/latest.json.sig" "$DIST/latest.json"
# Installed apps would refuse a release signed with any other key, and could never recover.
"$OPENSSL" dgst -sha256 -verify "$ROOT_DIR/release/update-public.pem" \
  -signature "$DIST/latest.json.sig" "$DIST/latest.json"

echo "==> Release files:"
ls -l "$DIST"
