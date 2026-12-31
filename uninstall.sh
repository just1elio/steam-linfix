#!/usr/bin/env bash
# Steam LinFix. Copyright (C) 2026 Elio. SPDX-License-Identifier: AGPL-3.0-only
# Removes the layer. Unfix your games first so added files are taken out.
set -euo pipefail
HERE="$HOME/.local/share/fixextras"
WRAPPER="$HOME/.local/share/SLSsteam/path/steam"
NEW_LINE='LUMEN_BACKEND_DIR="$([ -f "$HOME/.local/share/fixextras/backend/main.lua" ] && echo "$HOME/.local/share/fixextras/backend" || echo "$LUMEN_DIR/luatools/backend")" \'
OLD_LINE='LUMEN_BACKEND_DIR="$LUMEN_DIR/luatools/backend" \'
if pgrep -u "$(id -u)" -x "${STEAM_PROC:-steam}" >/dev/null 2>&1; then
    echo "Close Steam first."; exit 1
fi
db="$HERE/data/userfix_applied.json"
if [ -e "$db" ]; then
    state="$(tr -d '[:space:]' < "$db")"
    case "$state" in
        '{"apps":{}}'|'{"apps":[]}'|'{}') ;;
        *) echo "Unfix all games and let Steam finish saving launch options before removing."; exit 1 ;;
    esac
fi
if [ -d "$HERE/data/userfix_backups" ]; then
    remaining="$(find "$HERE/data/userfix_backups" -type f -print -quit)"
    if [ -n "$remaining" ]; then echo "Game backups remain. Restore them before removing."; exit 1; fi
fi
[ -r "$WRAPPER" ] || { echo "Cannot read Steam launcher."; exit 1; }
if grep -qF -- "$NEW_LINE" "$WRAPPER"; then
	tmp="$(mktemp "$WRAPPER.XXXXXX")"
	trap 'rm -f -- "$tmp"' EXIT
	cp -p "$WRAPPER" "$tmp"
	O="$NEW_LINE" N="$OLD_LINE" awk '{ i = index($0, ENVIRON["O"])
		if (i) $0 = substr($0, 1, i - 1) ENVIRON["N"]
		print }' "$WRAPPER" > "$tmp"
    bash -n "$tmp"
    grep -qF -- "$OLD_LINE" "$tmp"
    mv "$tmp" "$WRAPPER"
elif ! grep -qF -- "$OLD_LINE" "$WRAPPER"; then
    echo "Unrecognized Steam launcher. Nothing removed."; exit 1
fi
pkill -u "$(id -u)" -xf "$HOME/.local/share/Lumen/lumen" || true
rm -rf "$HERE"
echo "Removed. Open Steam as usual."
