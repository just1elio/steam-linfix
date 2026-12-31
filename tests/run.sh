#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
work="$(mktemp -d "$PWD/.check.XXXXXXXX")"
trap 'rm -rf -- "$work"' EXIT
export TMPDIR="$work" LUA_PATH="$PWD/backend/?.lua" LUA_CPATH=""
mkdir -p "$work/bin" "$work/home"
for tool in pgrep pkill; do
    printf '#!/bin/sh\nexit 1\n' > "$work/bin/$tool"
    chmod +x "$work/bin/$tool"
done
for f in *.sh installer/*.sh; do bash -n "$f"; done
node --check < backend/menu-addition.js
for f in backend/*.lua; do luac -p "$f"; done
export LINFIX_BINARY="$PWD/installer/target/release/steam-linfix"
cargo test --locked --manifest-path installer/Cargo.toml --target-dir installer/target
cargo build --locked --release --manifest-path installer/Cargo.toml --target-dir installer/target
# Package a synthetic default so a clean checkout needs no private library.
mkdir -p "$work/source/defaults" "$work/source/installer" "$work/source/docs"
cp -r backend *.md LICENSE install.sh uninstall.sh "$work/source/"
cp installer/setup.sh "$work/source/installer/"
printf 'packaging test' > "$work/source/defaults/fix.so"
(cd "$work/source" && "$OLDPWD/installer/target/release/package" "$work/out/Steam-LinFix-installer.desktop")
export HOME="$work/home" PATH="$work/bin:$PATH"
for engine in lua luajit; do
    mkdir "$work/$engine"
    "$engine" tests/check.lua "$work/$engine" "$@"
done
cd "$work"
tar xzf out/Steam-LinFix-manual.tar.gz
sed -n 's/^#P //p' out/Steam-LinFix-installer.desktop | base64 -d | tar xz
for folder in installer fixextras; do
    cmp "$LINFIX_BINARY" "$folder/defaults/linfix"
    test -x "$folder/defaults/linfix"
done
base="$HOME/.local/share"
wrapper="$base/SLSsteam/path/steam"
mkdir -p "$(dirname "$wrapper")" "$base/Lumen/luatools/backend"
touch "$base/Lumen/luatools/backend/main.lua"
printf '%s\n' 'LUMEN_BACKEND_DIR="$LUMEN_DIR/luatools/backend" \' 'true' > "$wrapper"
cp "$wrapper" original
here="$base/fixextras"
cat > bin/kdialog <<'DIALOG'
#!/bin/bash
echo "$*" >> "$TMPDIR/dialog.log"
if [[ "$*" == *--yesnocancel* && "$SCENARIO" == remove ]]; then exit 1; fi
exit 0
DIALOG
cat > bin/curl <<'MOCK'
#!/bin/bash
set -eu
file="$TMPDIR/out/Steam-LinFix-installer.tar.gz"
case "$SCENARIO" in
offline) exit 6;;
unpublished) exit 22;;
tls) exit 60;;
esac
case "${!#}" in
https://api.github.com/repos/just1elio/steam-linfix/releases/latest)
    sha=$(sha256sum "$file" | cut -d' ' -f1)
    size=$(stat -c %s "$file")
    preview=false
    if [[ "$SCENARIO" == preview ]]; then preview=true; fi
    if [[ "$SCENARIO" == nohash ]]; then sha=; fi
    printf '{"tag_name":"v1.1.0","draft":false,"prerelease":%s,"assets":[{"name":"Steam-LinFix-installer.tar.gz","state":"uploaded","digest":"sha256:%s","size":%s}]}' "$preview" "$sha" "$size";;
https://github.com/just1elio/steam-linfix/releases/download/v1.1.0/Steam-LinFix-installer.tar.gz)
    if [[ "$SCENARIO" == corrupt ]]; then printf X;tail -c +2 "$file"; else cat "$file"; fi;;
*) exit 22;;
esac
MOCK
chmod +x bin/*
for scenario in corrupt nohash preview tls; do
    if SCENARIO="$scenario" bash installer/setup.sh; then exit 1; fi
    test ! -e "$here"
done
SCENARIO=offline bash installer/setup.sh
cmp "$LINFIX_BINARY" "$here/defaults/linfix"
echo keep > "$here/data/userfix.json"
for scenario in unpublished offline preview nohash corrupt tls; do
    if SCENARIO="$scenario" bash installer/setup.sh; then exit 1; fi
    cmp installer/backend/main.lua "$here/backend/main.lua"
    grep -qx keep "$here/data/userfix.json"
done
rm "$here/backend/main.lua"
cp original "$wrapper"
SCENARIO=latest bash installer/setup.sh
cmp installer/backend/main.lua "$here/backend/main.lua"
grep -q fixextras "$wrapper"
grep -qx keep "$here/data/userfix.json"
echo '{"apps":{"42":{}}}' > "$here/data/userfix_applied.json"
if SCENARIO=remove bash installer/setup.sh; then exit 1; fi
test -f "$here/data/userfix.json"
echo '{"apps":{}}' > "$here/data/userfix_applied.json"
SCENARIO=remove bash installer/setup.sh
cmp original "$wrapper"
test ! -e "$here"
# Restrict PATH to the test tools so the second UI cannot open real dialogs.
for tool in dirname bash id stat cat cut sha256sum; do ln -s "$(command -v "$tool")" "bin/$tool"; done
mv bin/kdialog bin/zenity
PATH="$work/bin" SCENARIO=latest bash installer/setup.sh
grep -q -- '--ok-label Install' "$work/dialog.log"
cmp installer/backend/userfix.lua "$here/backend/userfix.lua"
bash installer/uninstall.sh
test ! -e "$here"
echo "All checks passed"
