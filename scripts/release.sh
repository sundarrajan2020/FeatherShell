#!/bin/zsh
# Builds build/Feathershell-<version>.zip and its checksum.
#   SIGN_ID="Developer ID Application: …" NOTARY_PROFILE=<notarytool profile>  also notarize it
set -euo pipefail
cd "${0:A:h}/.."
./scripts/build-app.sh
APP="build/Feathershell.app"; ZIP="build/Feathershell-$(<VERSION).zip"
rm -f "$ZIP"
if [[ -n "${NOTARY_PROFILE:-}" ]]; then
  [[ -n "${SIGN_ID:-}" ]] || { echo "NOTARY_PROFILE also needs SIGN_ID"; exit 1; }
  ditto -c -k --keepParent "$APP" "$ZIP"
  xcrun notarytool submit "$ZIP" --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple "$APP"
  rm "$ZIP"
fi
ditto -c -k --keepParent "$APP" "$ZIP"
(cd build && shasum -a 256 "${ZIP:t}" | tee "${ZIP:t}.sha256")
