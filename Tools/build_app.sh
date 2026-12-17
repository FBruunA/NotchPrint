#!/usr/bin/env bash
# Build dist/NotchPrint.app (universal if possible), ad-hoc sign, zip + checksum.
# Optional env: SIGN_IDENTITY ("Developer ID Application: ..."), NOTARY_PROFILE (notarytool keychain profile),
#               VERSION (default 1.0.0), SCRATCH (build dir, default /tmp/build-pkg)
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT=$PWD
VERSION=${VERSION:-1.0.0}
BUILD=$(git -C "$ROOT" rev-list --count HEAD 2>/dev/null || date +%Y%m%d%H%M)
SCRATCH=${SCRATCH:-/tmp/build-pkg}
APP=dist/NotchPrint.app
ZIP=dist/NotchPrint-$VERSION.zip
LOG=$(mktemp)
trap 'rm -f "$LOG"' EXIT
step() { echo "==> $*"; }
quiet() { "$@" >"$LOG" 2>&1 || { cat "$LOG" >&2; echo "FAILED: $*" >&2; exit 1; }; }

[ -f Resources/AppIcon.icns ] || { step "Generating icon"; quiet swift Tools/make_icon.swift "$(mktemp -d)"; }
[ -f Resources/AppIcon.icns ] || quiet bash -c 'd=$(mktemp -d); swift Tools/make_icon.swift "$d" && cp "$d/AppIcon.icns" Resources/'

step "Building release"
ARCHS="arm64 x86_64"
if swift build -c release --product NotchPrint --scratch-path "$SCRATCH" --arch arm64 --arch x86_64 >"$LOG" 2>&1; then
  BIN=$(swift build -c release --product NotchPrint --scratch-path "$SCRATCH" --arch arm64 --arch x86_64 --show-bin-path)/NotchPrint
else
  echo "Universal build unavailable on this toolchain; falling back to arm64 only." >&2
  ARCHS="arm64"
  quiet swift build -c release --product NotchPrint --scratch-path "$SCRATCH"
  BIN=$(swift build -c release --product NotchPrint --scratch-path "$SCRATCH" --show-bin-path)/NotchPrint
fi

step "Assembling $APP ($ARCHS)"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/NotchPrint"
cp Resources/AppIcon.icns "$APP/Contents/Resources/"
sed -e "s/__VERSION__/$VERSION/" -e "s/__BUILD__/$BUILD/" Resources/Info.plist > "$APP/Contents/Info.plist"
plutil -lint "$APP/Contents/Info.plist" >/dev/null
printf 'APPL????' > "$APP/Contents/PkgInfo"

step "Signing"
if [ -n "${SIGN_IDENTITY:-}" ]; then
  quiet codesign --force --deep --options runtime --timestamp --sign "$SIGN_IDENTITY" "$APP"
else
  quiet codesign --force --deep --options runtime --sign - "$APP"
fi
quiet codesign --verify --strict --deep --verbose=2 "$APP"
spctl --assess --type execute -vv "$APP" >"$LOG" 2>&1 || true
echo "spctl: $(head -1 "$LOG")"

zipit() { rm -f "$ZIP"; ditto -c -k --keepParent "$APP" "$ZIP"; }
if [ -n "${SIGN_IDENTITY:-}" ] && [ -n "${NOTARY_PROFILE:-}" ]; then
  step "Notarizing (this can take a few minutes)"
  zipit
  quiet xcrun notarytool submit "$ZIP" --keychain-profile "$NOTARY_PROFILE" --wait
  quiet xcrun stapler staple "$APP"
fi
zipit
( cd dist && shasum -a 256 "NotchPrint-$VERSION.zip" > "NotchPrint-$VERSION.zip.sha256" )

echo
echo "App:      $APP  (archs: $(lipo -archs "$APP/Contents/MacOS/NotchPrint"))"
echo "Zip:      $ZIP"
echo "SHA-256:  $(cut -d' ' -f1 "$ZIP.sha256")"
if [ -z "${SIGN_IDENTITY:-}" ] || [ -z "${NOTARY_PROFILE:-}" ]; then
  echo
  echo "NOTE: not notarized. Gatekeeper will block it on other Macs: right-click the app > Open,"
  echo "      or run: xattr -dr com.apple.quarantine /Applications/NotchPrint.app"
fi
