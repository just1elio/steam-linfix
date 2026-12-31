#!/usr/bin/env bash
# Steam LinFix. Copyright (C) 2026 Elio. SPDX-License-Identifier: AGPL-3.0-only
# Your usual Steam keeps working: one line of its launcher is changed so Lumen
# loads the Steam LinFix layer (and plain LuaTools if the layer is ever removed).
set -eu
SRC="$(cd "$(dirname "$0")" && pwd)"
HERE="$HOME/.local/share/fixextras"
LUMEN_DIR="$HOME/.local/share/Lumen"
WRAPPER="$HOME/.local/share/SLSsteam/path/steam"
OLD_LINE='LUMEN_BACKEND_DIR="$LUMEN_DIR/luatools/backend" \'
NEW_LINE='LUMEN_BACKEND_DIR="$([ -f "$HOME/.local/share/fixextras/backend/main.lua" ] && echo "$HOME/.local/share/fixextras/backend" || echo "$LUMEN_DIR/luatools/backend")" \'

for f in "$LUMEN_DIR/luatools/backend/main.lua" "$WRAPPER"; do
	[ -e "$f" ] || { printf '%s\n' "Not found: $f" "Install slsteam-moon, Lumen and LuaTools first:" "https://github.com/swwayps/luatools-moon#install"; exit 1; }
done
if pgrep -u "$(id -u)" -x "${STEAM_PROC:-steam}" >/dev/null 2>&1; then
	echo "Close Steam first, then run this again."; exit 1
fi
if ! grep -qF -- "$NEW_LINE" "$WRAPPER" && ! grep -qF -- "$OLD_LINE" "$WRAPPER"; then
	echo "Steam's launcher looks different from what this expects. Nothing changed."; exit 1
fi

# An earlier build edited LuaTools itself; put the official files back first.
OLD="$HOME/.local/share/slsteam-userfix"
if [ -f "$OLD/remove.sh" ]; then
	bash "$OLD/remove.sh"
	mv "$OLD" "$OLD.old"
fi

mkdir -p "$HERE/backend" "$HERE/data"
# Keep a full copy in place, so this can be run again from there.
if [ "$SRC" != "$HERE" ]; then
	cp "$SRC/backend/main.lua" "$SRC/backend/userfix.lua" "$SRC/backend/menu-addition.js" "$HERE/backend/"
	cp "$SRC/install.sh" "$SRC/uninstall.sh" "$HERE/"
	# The optional default file and launch options.
	if [ -f "$SRC/defaults/defaults.json" ] || [ -f "$SRC/defaults/fix.so" ]; then
        stage="$(mktemp -d "$HERE/.defaults.XXXXXXXX")"
        cp -R "$SRC/defaults/." "$stage/"
        if [ ! -f "$stage/defaults.json" ]; then
            printf '%s\n' '{"files":["fix.so"],"line":"LD_AUDIT=./fix.so %command%"}' > "$stage/defaults.json"
        fi
        if [ -d "$HERE/defaults" ]; then mv -T "$HERE/defaults" "$stage.old"; fi
        if ! mv -T "$stage" "$HERE/defaults"; then
            if [ -d "$stage.old" ]; then mv -T "$stage.old" "$HERE/defaults"; fi
            exit 1
        fi
        rm -rf -- "$stage.old"
	fi
fi
# Lumen reads the frontend next to the backend folder it is given.
ln -sfn "$LUMEN_DIR/luatools/public" "$HERE/public"
ln -sfn "$LUMEN_DIR/luatools/plugin.json" "$HERE/plugin.json"

if ! grep -qF -- "$NEW_LINE" "$WRAPPER"; then
	cp -p "$WRAPPER" "$HERE/steam-wrapper.backup"
	tmp="$(mktemp "$WRAPPER.XXXXXX")"
	cp -p "$WRAPPER" "$tmp"
	O="$OLD_LINE" N="$NEW_LINE" awk '{ i = index($0, ENVIRON["O"])
		if (i) $0 = substr($0, 1, i - 1) ENVIRON["N"]
		print }' "$WRAPPER" > "$tmp"
	bash -n "$tmp" || { rm -f "$tmp"; echo "Edit failed. Launcher untouched."; exit 1; }
	mv "$tmp" "$WRAPPER"
fi
# A Lumen that is still running would keep the old code.
pkill -u "$(id -u)" -xf "$LUMEN_DIR/lumen" || true
echo "Done. Open Steam as usual."
