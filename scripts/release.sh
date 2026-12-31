#!/bin/zsh
# Builds build/Feathershell-<version>.dmg and its checksum.
#   SIGN_ID="Developer ID Application: …" NOTARY_PROFILE=<notarytool profile>  also notarize it
set -euo pipefail
cd "${0:A:h}/.."
if [[ -n "${NOTARY_PROFILE:-}" && -z "${SIGN_ID:-}" ]]; then echo "NOTARY_PROFILE also needs SIGN_ID"; exit 1; fi
./scripts/build-app.sh
DMG="build/Feathershell-$(<VERSION).dmg"
STAGE=$(mktemp -d); trap 'rm -rf "$STAGE"' EXIT
ditto build/Feathershell.app "$STAGE/Feathershell.app"
ln -s /Applications "$STAGE/Applications"
hdiutil create -quiet -ov -volname Feathershell -srcfolder "$STAGE" -fs HFS+ -format UDZO -imagekey zlib-level=9 "$DMG"
if [[ -n "${SIGN_ID:-}" ]]; then codesign --timestamp --sign "$SIGN_ID" "$DMG"; fi
if [[ -n "${NOTARY_PROFILE:-}" ]]; then
  xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple "$DMG"
fi
(cd build && shasum -a 256 "${DMG:t}" | tee "${DMG:t}.sha256")
