#!/usr/bin/env bash
# Steam LinFix. Copyright (C) 2026 Elio. SPDX-License-Identifier: AGPL-3.0-only
# Packs the add-on into one file that installs by double-click.
set -euo pipefail
cd "$(dirname "$0")"
out="${1:-dist/Steam-LinFix-installer.desktop}"
mkdir -p "$(dirname "$out")"
stage="$(mktemp -d)"
trap 'rm -rf -- "$stage"' EXIT
pack_defaults() {
    if [ -f defaults/defaults.json ]; then
        cp -R defaults "$1/"
    elif [ -f defaults/fix.so ]; then
        mkdir "$1/defaults"
        cp defaults/fix.so "$1/defaults/"
        printf '%s\n' '{"version":"v1.0.1","files":["fix.so"],"line":"LD_AUDIT=./fix.so %command%"}' > "$1/defaults/defaults.json"
    fi
}
{
	cat <<'HEADER'
[Desktop Entry]
Type=Application
Name=Install Steam LinFix
Icon=system-software-install
Terminal=false
Exec=sh -c "d=\\$(mktemp -d) && sed -n 's/^#P //p' \\"\\$0\\" | base64 -d | tar -xz -C \\"\\$d\\" && bash \\"\\$d/installer/setup.sh\\"; rm -rf \\"\\$d\\"" %k
HEADER
	# the installer runs install.sh from its own folder, so lay the files out flat
	mkdir -p "$stage/installer/backend"
	cp installer/setup.sh installer/update.py install.sh uninstall.sh "$stage/installer/"
	cp backend/main.lua backend/userfix.lua backend/menu-addition.js "$stage/installer/backend/"
	pack_defaults "$stage/installer"
	tar -C "$stage" --owner=0 --group=0 --sort=name -czf - installer | base64 -w 76 | sed 's/^/#P /'
} > "$out"
chmod +x "$out"
echo "Built $out"

# A browser download loses the permission to run, and the desktop then opens the
# file as text. Inside an archive that permission survives, so this is what to ship.
packed="$(dirname "$out")/Steam-LinFix-installer.tar.gz"
tar -C "$(dirname "$out")" --owner=0 --group=0 --mode=755 -czf "$packed" "$(basename "$out")"
echo "Built $packed"

# The same files for those who place them by hand. The two links are relative,
# so they work in any home folder.
manual="$(dirname "$out")/Steam-LinFix-manual.tar.gz"
mkdir -p "$stage/fixextras/backend"
pack_defaults "$stage/fixextras"
cp backend/main.lua backend/userfix.lua backend/menu-addition.js "$stage/fixextras/backend/"
cp README.md README.ar.md LICENSE MANUAL.md MANUAL.ar.md "$stage/fixextras/"
if [ -d docs ]; then cp -R docs "$stage/fixextras/"; fi
ln -s ../Lumen/luatools/public "$stage/fixextras/public"
ln -s ../Lumen/luatools/plugin.json "$stage/fixextras/plugin.json"
tar -C "$stage" --owner=0 --group=0 --sort=name -czf "$manual" fixextras
echo "Built $manual"
