#!/bin/zsh
# Builds the self-test version and runs it with a throwaway state folder. Takes about a minute.
cd "${0:A:h}/.."
T=${1:-$(mktemp -d)}; rm -rf $T/state; mkdir -p $T/state $T/zdot $T/shots
printf '[[ -r ~/.zshrc ]] && source ~/.zshrc\nunset HISTFILE\nSAVEHIST=0\nFEATHERSHELL_TEST_RC=loaded\n' > $T/zdot/.zshrc
cat > $T/warp.toml <<'W'
[appearance.themes]
system_theme = true
theme = "solarized_light"
selected_system_themes = { dark = "dracula", light = "light" }
[appearance.text]
notebook_font_size = 14.0
font_size = 13.0
W
FEATHERSHELL_SELFTEST=1 swift build -c release --scratch-path .build/selftest 2>&1 | grep -E "error|Build comp"
[[ ${pipestatus[1]} == 0 ]] || { echo "BUILD FAILED"; exit 1; }
xcrun vtool -set-build-version macos 14.0 26.0 -replace -output $T/FeathershellTest .build/selftest/release/Feathershell 2>/dev/null
codesign --force --sign - $T/FeathershellTest 2>/dev/null
FEATHERSHELL_WARP_SETTINGS=$T/warp.toml FEATHERSHELL_STATE_DIR=$T/state FEATHERSHELL_SHOTS=$T/shots ZDOTDIR=$T/zdot perl -e 'alarm 110; exec @ARGV' $T/FeathershellTest 2>&1 | grep -v "Validating User"
echo "Exit code ${pipestatus[1]} after ${SECONDS}s (0 = finished, 142 = timed out)"
echo "Screenshots: $T/shots"
