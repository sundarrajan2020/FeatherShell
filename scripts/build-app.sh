#!/bin/zsh
# Builds build/Feathershell.app.
#   SIGN_ID="Developer ID Application: …"  sign for distribution (default: local-only signature)
set -euo pipefail
cd "${0:A:h}/.."
VERSION=$(<VERSION)
swift build -c release
APP="build/Feathershell.app"; BIN="$APP/Contents/MacOS/Feathershell"
rm -rf "$APP"; mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/Feathershell "$BIN"
strip -x "$BIN"
# Built with an older SDK, the app would get the old window style on macOS 26. Mark it as current.
SDK=$(xcrun --show-sdk-version)
if (( ${SDK%%.*} < 26 )); then
  xcrun vtool -set-build-version macos 14.0 26.0 -replace -output "$BIN" "$BIN" 2>/dev/null
fi
if [[ ! -f build/AppIcon.icns || scripts/make-icon.swift -nt build/AppIcon.icns ]]; then
  mkdir -p build/AppIcon.iconset
  swift scripts/make-icon.swift build/AppIcon.iconset
  iconutil -c icns build/AppIcon.iconset -o build/AppIcon.icns
fi
cp -R Resources/ "$APP/Contents/Resources/"
cp build/AppIcon.icns LICENSE THIRD_PARTY_NOTICES.md "$APP/Contents/Resources/"
cp .build/checkouts/SwiftTerm/LICENSE "$APP/Contents/Resources/SwiftTerm-LICENSE.txt"
sed "s/@VERSION@/$VERSION/g" scripts/Info.plist > "$APP/Contents/Info.plist"
if [[ -n "${SIGN_ID:-}" ]]; then
  codesign --force --options runtime --timestamp --sign "$SIGN_ID" "$APP"
else
  codesign --force --sign - "$APP"
fi
codesign --verify --strict "$APP"
echo "Built $PWD/$APP $VERSION ($(du -sh "$APP" | cut -f1 | tr -d ' '))"
