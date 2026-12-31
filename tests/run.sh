#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
work="$(mktemp -d "$PWD/.check.XXXXXXXX")"
trap 'rm -rf -- "$work"' EXIT
export TMPDIR="$work" HOME="$work/home" LUA_PATH="$PWD/backend/?.lua" LUA_CPATH=""
mkdir -p "$work/bin" "$HOME" "$work/source/defaults"
for tool in pgrep pkill; do
    printf '#!/bin/sh\nexit 1\n' > "$work/bin/$tool"
    chmod +x "$work/bin/$tool"
done
export PATH="$work/bin:$PATH"
for f in *.sh installer/*.sh; do bash -n "$f"; done
node --check < backend/menu-addition.js
for f in backend/*.lua; do luac -p "$f"; done
for engine in lua luajit; do
    mkdir "$work/$engine"
    "$engine" tests/check.lua "$work/$engine" "$@"
done
cp tests/update.py "$work/mock.py"
cp -r backend installer *.sh *.md LICENSE "$work/source/"
cd "$work/source"
printf 'packaging test only' > defaults/fix.so
bash build.sh
tar xzf dist/Steam-LinFix-manual.tar.gz
sed -n 's/^#P //p' dist/Steam-LinFix-installer.desktop | base64 -d | tar xz
for folder in installer fixextras; do
    cmp defaults/fix.so "$folder/defaults/fix.so"
    grep -q LD_AUDIT "$folder/defaults/defaults.json"
    cmp backend/userfix.lua "$folder/backend/userfix.lua"
done
base="$HOME/.local/share"
wrapper="$base/SLSsteam/path/steam"
mkdir -p "$(dirname "$wrapper")" "$base/Lumen/luatools/backend"
touch "$base/Lumen/luatools/backend/main.lua"
printf '%s\n' 'LUMEN_BACKEND_DIR="$LUMEN_DIR/luatools/backend" \' 'true' > "$wrapper"
cp "$wrapper" original
bash installer/install.sh
here="$base/fixextras"
cmp defaults/fix.so "$here/defaults/fix.so"
echo keep > "$here/data/userfix.json"
bash installer/install.sh
grep -q keep "$here/data/userfix.json"
# Test the packaged UI against a newer local release. Keep all processes isolated.
export PYTHON_BIN="$(command -v python3)"
cat > "$work/bin/python3" <<'PYSH'
#!/bin/bash
shift 3
exec "$PYTHON_BIN" -I -B -S "$TMPDIR/mock.py" "$SCENARIO" "$@"
PYSH
cat > "$work/bin/kdialog" <<'DIALOG'
#!/bin/bash
echo "$*" >> "$TMPDIR/dialog.log"
exit 0
DIALOG
chmod +x "$work/bin/python3" "$work/bin/kdialog"
echo '# new release' >> install.sh
echo '-- new release' >> backend/main.lua
bash build.sh
for scenario in unpublished offline missing preview nohash corrupt malformed; do
    if SCENARIO="$scenario" bash installer/setup.sh; then exit 1; fi
    cmp installer/backend/main.lua "$here/backend/main.lua"
    grep -qx keep "$here/data/userfix.json"
done
SCENARIO=latest bash installer/setup.sh
cmp backend/main.lua "$here/backend/main.lua"
cmp install.sh "$here/install.sh"
grep -qx keep "$here/data/userfix.json"
# Same release, missing backend, and launcher reset by another update.
rm "$here/backend/main.lua"
cp original "$wrapper"
printf '#!/bin/bash\nexit 0\n' > "$work/bin/zenity"
chmod +x "$work/bin/zenity"
sed 's/^UI="$(ui)"$/UI=zenity/' installer/setup.sh > installer/test-zenity.sh
SCENARIO=latest bash installer/test-zenity.sh
cmp backend/main.lua "$here/backend/main.lua"
grep -q 'fixextras' "$wrapper"
grep -qx keep "$here/data/userfix.json"
echo "Update and repair checks passed"
echo '{"apps":{"42":{}}}' > "$here/data/userfix_applied.json"
if bash installer/uninstall.sh; then exit 1; fi
test -f "$here/data/userfix.json"
echo '{"apps":{}}' > "$here/data/userfix_applied.json"
bash installer/uninstall.sh
cmp original "$wrapper"
test ! -e "$here"
for scenario in corrupt malformed nohash; do
    if SCENARIO="$scenario" bash installer/setup.sh; then exit 1; fi
    test ! -e "$here"
done
SCENARIO=offline bash installer/setup.sh
cmp installer/backend/main.lua "$here/backend/main.lua"
bash installer/uninstall.sh
SCENARIO=latest bash installer/test-zenity.sh
cmp backend/main.lua "$here/backend/main.lua"
bash installer/uninstall.sh
echo "All checks passed"
