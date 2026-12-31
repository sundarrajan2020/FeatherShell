#!/bin/zsh
# Retakes the README pictures in docs/ using made-up sessions.
set -euo pipefail
cd "${0:A:h}/.."
FEATHERSHELL_SELFTEST=1 swift build -c release --scratch-path .build/selftest
T=$(mktemp -d /Users/Shared/feathershell.XXXXXX); H=$T/home; mkdir -p $H/code/{web-app,api,site} $T/state
cat > $H/.zshrc <<'Z'
unset HISTFILE
unsetopt PROMPT_SP
export GIT_PAGER=cat
PROMPT='%F{cyan}%1~%f %F{green}❯%f '
npm() { print; print -P '  %F{green}%BVITE%b%f  ready in %B412 ms%b\n'; print -P '  %F{green}➜%f  Local:   %F{cyan}http://localhost:5173/%f\n  %F{green}➜%f  Network: use --host to expose\n'; print -P '10:42:07 %F{cyan}[vite]%f %F{green}page reload%f src/App.tsx\n10:42:31 %F{cyan}[vite]%f %F{green}hmr update%f src/Sidebar.tsx\n10:43:02 %F{cyan}[vite]%f %F{green}hmr update%f src/theme.css'; sleep 60; }
python() { print -P 'Listening on %F{cyan}http://127.0.0.1:8000%f\nGET  /health      %F{green}200%f    2 ms\nGET  /sessions    %F{green}200%f   14 ms\nPOST /sessions    %F{green}201%f   21 ms\nGET  /sessions/7  %F{yellow}404%f    3 ms'; sleep 60; }
pytest() { print -P 'collected 86 items\n\n%F{green}86 passed%f in 1.20s'; sleep 1.2; }
Z
cat > $H/deploy.sh <<'Z'
#!/bin/zsh
print -P 'Uploading…\n%F{red}Error: connection timed out%f'; sleep 1; exit 1
Z
chmod +x $H/deploy.sh; cp $H/deploy.sh $H/code/web-app/; (cd $H/code/site && git init -q && git -c user.name=demo -c user.email=demo@example.com commit -q --allow-empty -m "Launch the new home page")
cat > $T/state/sessions.json <<J
{"active":0,"sessions":[{"name":"web-app","directory":"$H/code/web-app"},{"name":"api","directory":"$H/code/api"},{"name":"tests","directory":"$H/code/api"},{"name":"deploy","directory":"$H/code/web-app"},{"name":"site","directory":"$H/code/site"}]}
J
cp .build/selftest/release/Feathershell $T/Feathershell
xcrun vtool -set-build-version macos 14.0 26.0 -replace -output $T/Feathershell $T/Feathershell 2>/dev/null
codesign --force --sign - $T/Feathershell 2>/dev/null
env -u ZDOTDIR HOME=$H CFFIXED_USER_HOME=$H FEATHERSHELL_DEMO=1 FEATHERSHELL_STATE_DIR=$T/state FEATHERSHELL_SHOTS=$PWD/docs \
  perl -e 'alarm 60; exec @ARGV' $T/Feathershell | grep -v "Validating User" || true
rm -rf "$T"
ls -la docs
