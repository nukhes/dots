#!/bin/sh
# termux-steroids.sh: Root-only Android/Termux performance tuning (use with tsu).
# Strictly guarded to Android/Termux so it cannot mutate sysctls on Linux/BSD hosts.

set -eu

if [ ! -e /system/bin/getprop ] && [ -z "${TERMUX_VERSION:-}" ] && [ ! -d /data/data/com.termux/files/usr ]; then
	printf 'termux-steroids: Android/Termux environment not detected; refusing to modify host kernel parameters\n' >&2
	exit 1
fi

[ "$(id -u)" -eq 0 ] || { printf 'termux-steroids: must run as root (use tsu)\n' >&2; exit 1; }

w() { [ -w "$2" ] && printf '%s\n' "$1" > "$2" 2>/dev/null || :; }

command -v pm >/dev/null 2>&1 && { pm trim-caches 4G || :; }
command -v am >/dev/null 2>&1 && { am kill-all || :; }

for cpu in /sys/devices/system/cpu/cpu*/cpufreq/scaling_governor; do
	w "performance" "$cpu"
done

for block in /sys/block/*/queue/scheduler; do
	[ -w "$block" ] || continue
	printf 'none\n' > "$block" 2>/dev/null || printf 'noop\n' > "$block" 2>/dev/null || :
done

for iostats in /sys/block/*/queue/iostats; do
	w "0" "$iostats"
done

w "0" /proc/sys/vm/swappiness
w "10" /proc/sys/vm/stat_interval
w "100" /proc/sys/vm/vfs_cache_pressure
w "8192" /proc/sys/vm/min_free_kbytes
w "3" /proc/sys/vm/drop_caches
w "bbr" /proc/sys/net/ipv4/tcp_congestion_control

command -v dumpsys >/dev/null 2>&1 && { dumpsys deviceidle disable || :; }
command -v cmd >/dev/null 2>&1 && { cmd thermalservice override-status 0 || :; }
if command -v settings >/dev/null 2>&1; then
	settings put global cached_apps_freezer enabled || :
	settings put global activity_manager_constants max_cached_processes=0 || :
fi
