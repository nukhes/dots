#!/bin/sh

if [ -z "${XDG_RUNTIME_DIR:-}" ]; then
	XDG_RUNTIME_DIR="${TMPDIR:-/tmp}/runtime-$(id -u)"
	export XDG_RUNTIME_DIR
	[ -d "$XDG_RUNTIME_DIR" ] || mkdir -p -m 0700 "$XDG_RUNTIME_DIR"
fi

if [ -z "${DBUS_SESSION_BUS_ADDRESS:-}" ] && command -v dbus-launch >/dev/null 2>&1; then
	eval "$(dbus-launch --sh-syntax --exit-with-session)"
fi

if command -v setxkbmap >/dev/null 2>&1; then
	setxkbmap us &
fi

if command -v pipewire >/dev/null 2>&1; then
	pipewire &
	command -v pipewire-pulse >/dev/null 2>&1 && pipewire-pulse &
	command -v wireplumber >/dev/null 2>&1 && wireplumber &
fi

if command -v udiskie >/dev/null 2>&1; then
	udiskie --no-tray &
fi

if command -v slstatus >/dev/null 2>&1; then
	slstatus &
elif command -v xsetroot >/dev/null 2>&1; then
	while :; do
		xsetroot -name "$(date '+%Y-%m-%d %H:%M')"
		sleep 30
	done &
fi

exec dwm
