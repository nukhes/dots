#!/bin/sh
# Portable POSIX X11 session entrypoint for Linux / Alpine / NixOS / BSD (startx / xinit).

if [ -r "$HOME/.local/lib/sh/env.sh" ]; then
	# shellcheck disable=SC1091
	. "$HOME/.local/lib/sh/env.sh"
	dots_init_env
fi

if [ -x "$HOME/bin/gpu-stack" ]; then
	_gpu_env="$("$HOME/bin/gpu-stack" env 2>/dev/null || true)"
	[ -n "$_gpu_env" ] && eval "$_gpu_env"
	unset _gpu_env
fi

SESSION_CMD="$HOME/bin/dwm-session"
[ -x "$SESSION_CMD" ] || SESSION_CMD="dwm"

# Verify an inherited D-Bus session bus is actually reachable; otherwise isolate a fresh bus
_dbus_ok=0
if [ -n "${DBUS_SESSION_BUS_ADDRESS:-}" ]; then
	if command -v dbus-send >/dev/null 2>&1; then
		dbus-send --session --dest=org.freedesktop.DBus --type=method_call \
			--print-reply /org/freedesktop/DBus org.freedesktop.DBus.Peer.Ping >/dev/null 2>&1 && _dbus_ok=1
	else
		_dbus_ok=1
	fi
fi

if [ "$_dbus_ok" -eq 0 ]; then
	unset DBUS_SESSION_BUS_ADDRESS
	if command -v dbus-run-session >/dev/null 2>&1; then
		exec dbus-run-session -- "$SESSION_CMD"
	elif command -v dbus-launch >/dev/null 2>&1; then
		eval "$(dbus-launch --sh-syntax --exit-with-session)"
	fi
fi

exec "$SESSION_CMD"
