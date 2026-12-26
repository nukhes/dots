#!/bin/sh
# termux-steroids.sh: Reversible, safe root-only Android/Termux tuning helper.
# Strictly guarded to Android/Termux. Never disables thermal throttling,
# never clobbers global activity_manager_constants, never enables cached-app
# freezing, and never kills Termux:X11 or disables zRAM swap.

set -eu

if [ ! -e /system/bin/getprop ] && [ -z "${TERMUX_VERSION:-}" ] && [ ! -d /data/data/com.termux/files/usr ]; then
	printf 'termux-steroids: Android/Termux environment not detected; refusing to run\n' >&2
	exit 1
fi

usage() {
	cat <<'EOF'
Usage: termux-steroids.sh [--apply | --reset | --status | -h | --help]

Safe, reversible root-only Android/Termux tuning helper (run via tsu).
  --apply   Apply conservative, reversible I/O, VM, and TCP tuning (default)
  --reset   Restore conservative defaults (schedutil governor, deviceidle enable)
  --status  Print current governor, TCP congestion control, and VM values
EOF
}

ACTION="apply"
case "${1:-}" in
	""|--apply) ACTION="apply" ;;
	--reset)    ACTION="reset" ;;
	--status)   ACTION="status" ;;
	-h|--help)  usage; exit 0 ;;
	*)          printf 'termux-steroids: unknown option: %s\n' "$1" >&2; exit 2 ;;
esac

if [ "$ACTION" = "status" ]; then
	for _p in /sys/devices/system/cpu/cpu0/cpufreq/scaling_governor \
	          /proc/sys/vm/swappiness \
	          /proc/sys/vm/vfs_cache_pressure \
	          /proc/sys/net/ipv4/tcp_congestion_control; do
		[ -r "$_p" ] && printf '%s = %s\n' "$_p" "$(cat "$_p" 2>/dev/null || printf unreadable)"
	done
	exit 0
fi

[ "$(id -u)" -eq 0 ] || { printf 'termux-steroids: must run as root (use tsu)\n' >&2; exit 1; }

w() {
	if [ ! -w "$2" ]; then
		printf 'termux-steroids: skip (not writable): %s\n' "$2" >&2
		return 0
	fi
	if ! printf '%s\n' "$1" > "$2" 2>/dev/null; then
		printf 'termux-steroids: warn: failed writing "%s" -> %s\n' "$1" "$2" >&2
	fi
}

if [ "$ACTION" = "reset" ]; then
	for cpu in /sys/devices/system/cpu/cpu*/cpufreq/scaling_governor; do
		[ -e "$cpu" ] && w "schedutil" "$cpu"
	done
	command -v cmd >/dev/null 2>&1 && { cmd thermalservice reset >/dev/null 2>&1 || :; }
	command -v dumpsys >/dev/null 2>&1 && { dumpsys deviceidle enable >/dev/null 2>&1 || :; }
	w "60" /proc/sys/vm/swappiness
	w "100" /proc/sys/vm/vfs_cache_pressure
	exit 0
fi

# Safe apply mode: leave thermal throttling & Android ActivityManager intact
command -v pm >/dev/null 2>&1 && { pm trim-caches 1G >/dev/null 2>&1 || :; }

for iostats in /sys/block/*/queue/iostats; do
	[ -e "$iostats" ] && w "0" "$iostats"
done

w "10" /proc/sys/vm/stat_interval
w "100" /proc/sys/vm/vfs_cache_pressure
if [ -r /proc/sys/net/ipv4/tcp_available_congestion_control ] && \
   grep -qw bbr /proc/sys/net/ipv4/tcp_available_congestion_control 2>/dev/null; then
	w "bbr" /proc/sys/net/ipv4/tcp_congestion_control
fi

sync
w "1" /proc/sys/vm/drop_caches
