#!/bin/sh
# Portable POSIX X11 session entrypoint for Linux / Alpine / BSD (startx / xinit).

for p in "$HOME/.local/bin" "$HOME/bin"; do
	case ":$PATH:" in *":$p:"*) ;; *) PATH="$p:$PATH" ;; esac
done
export PATH
unset p

if [ -z "${XDG_RUNTIME_DIR:-}" ]; then
	XDG_RUNTIME_DIR="${TMPDIR:-/tmp}/runtime-$(id -u)"
	export XDG_RUNTIME_DIR
fi
[ -d "$XDG_RUNTIME_DIR" ] || mkdir -p -m 0700 "$XDG_RUNTIME_DIR" 2>/dev/null || :

export XDG_SESSION_TYPE="x11"
export XDG_CURRENT_DESKTOP="dwm"
export DESKTOP_SESSION="dwm"
export TERMINAL="${TERMINAL:-st}"
export EDITOR="${EDITOR:-nvim}"
export VISUAL="${VISUAL:-nvim}"
export _JAVA_AWT_WM_NONREPARENTING="1"
export GTK_THEME="${GTK_THEME:-Adwaita-dark}"
export QT_STYLE_OVERRIDE="${QT_STYLE_OVERRIDE:-Fusion}"

if [ -x "$HOME/bin/gpu-stack" ]; then
	eval "$("$HOME/bin/gpu-stack" env 2>/dev/null || true)"
fi

if [ -z "${DBUS_SESSION_BUS_ADDRESS:-}" ] && command -v dbus-launch >/dev/null 2>&1; then
	eval "$(dbus-launch --sh-syntax --exit-with-session)"
fi

if [ -f "$HOME/.xprofile" ]; then
	. "$HOME/.xprofile"
fi

if [ -f "$HOME/.Xresources" ] && command -v xrdb >/dev/null 2>&1; then
	xrdb -merge "$HOME/.Xresources" 2>/dev/null || :
fi

if command -v setxkbmap >/dev/null 2>&1; then
	setxkbmap "${XKB_LAYOUT:-us}" &
fi

if command -v pipewire >/dev/null 2>&1; then
	pipewire &
	command -v pipewire-pulse >/dev/null 2>&1 && pipewire-pulse &
	command -v wireplumber >/dev/null 2>&1 && wireplumber &
fi

if command -v udiskie >/dev/null 2>&1; then
	udiskie --no-tray &
fi

if [ -x "$HOME/bin/termux-clip" ] && command -v python3 >/dev/null 2>&1; then
	"$HOME/bin/termux-clip" daemon >/dev/null 2>&1 &
fi

if command -v slstatus >/dev/null 2>&1; then
	(cd "$HOME" && exec slstatus) &
elif command -v xsetroot >/dev/null 2>&1; then
	while :; do
		xsetroot -name "$(date '+%Y-%m-%d %H:%M')"
		sleep 30
	done &
fi

if [ -x "${XDG_CONFIG_HOME:-$HOME/.config}/dwm/autostart.sh" ]; then
	"${XDG_CONFIG_HOME:-$HOME/.config}/dwm/autostart.sh" &
fi

exec dwm
