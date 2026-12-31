#!/usr/bin/env bash
# Steam LinFix. Copyright (C) 2026 Elio. SPDX-License-Identifier: AGPL-3.0-only
# The windows of the one-file installer: install, update or remove without a terminal.
set -u
SRC="$(cd "$(dirname "$0")" && pwd)"
HERE="$HOME/.local/share/fixextras"
TITLE="Steam LinFix"

ui() {
	if command -v kdialog >/dev/null 2>&1; then echo kdialog
	elif command -v zenity >/dev/null 2>&1; then echo zenity
	else echo none; fi
}
UI="$(ui)"

# A double-click has no terminal: without a way to ask, change nothing.
if [ "$UI" = none ]; then
	msg="Steam LinFix needs kdialog or zenity for its windows. Install one of them, or run: bash install.sh"
	command -v notify-send >/dev/null 2>&1 && notify-send "Steam LinFix" "$msg"
	echo "$msg" >&2
	exit 1
fi

say() {
	case $UI in
	kdialog) kdialog --title "$TITLE" --msgbox "$1" ;;
	zenity) zenity --info --no-markup --title="$TITLE" --text="$1" ;;
	*) echo "$1" ;;
	esac
}
fail() {
	case $UI in
	kdialog) kdialog --title "$TITLE" --error "$1" ;;
	zenity) zenity --error --no-markup --title="$TITLE" --text="$1" ;;
	*) echo "$1" >&2 ;;
	esac
}
# ask TEXT YES-LABEL: true only when the YES button is pressed.
ask() {
	case $UI in
	kdialog) kdialog --title "$TITLE" --warningcontinuecancel "$1" --continue-label "$2" ;;
	zenity) zenity --question --no-markup --title="$TITLE" --text="$1" --ok-label="$2" --cancel-label="Cancel" ;;
	*) return 1 ;;
	esac
}
wait_for_steam_to_close() {
	while pgrep -u "$(id -u)" -x "${STEAM_PROC:-steam}" >/dev/null 2>&1; do
		ask "Close Steam (Steam menu, then Exit), then press Try again." "Try again" || exit 0
	done
}

action=install
if [ -f "$HERE/backend/main.lua" ] || [ -f "$HERE/install.sh" ] || [ -f "$HERE/data/userfix.json" ]; then
	text="Steam LinFix is already installed."
	case $UI in
	kdialog)
		kdialog --title "$TITLE" --yesnocancel "$text" --yes-label "Update" --no-label "Remove"
		case $? in 0) action=update ;; 1) action=remove ;; *) exit 0 ;; esac ;;
	zenity)
		if out="$(zenity --question --no-markup --title="$TITLE" --text="$text" \
			--ok-label="Update" --cancel-label="Cancel" --extra-button="Remove")"; then action=update
		elif [ "$out" = "Remove" ]; then action=remove
		else exit 0; fi ;;
	esac
else
	ask "Install Steam LinFix?" "Install" || exit 0
fi

if [ "$action" = remove ]; then
	ask "Unfix your games first.

Removing also deletes your Steam LinFix settings and the backups of game files." "Remove" || exit 0
fi
wait_for_steam_to_close

run_action() {
    if [ "$action" = remove ]; then
        bash "$SRC/uninstall.sh"
    elif command -v python3 >/dev/null 2>&1; then
        python3 -I -B -S "$SRC/update.py" "$action"
    elif [ "$action" = install ]; then
        bash "$SRC/install.sh"
    else
        echo "Update requires Python 3."
        return 1
    fi
}
if out="$(run_action 2>&1)"; then
	if [ "$action" = remove ]; then say "Removed. Open Steam as usual."
	else say "Installed. Open Steam as usual."; fi
else
	fail "Nothing was finished.

$out"
	exit 1
fi
