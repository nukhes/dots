#!/bin/sh
# Run with tsu (root)

set -eu

pm trim-caches 4G
am kill-all

for cpu in /sys/devices/system/cpu/cpu*/cpufreq/scaling_governor; do
    echo "performance" > $cpu
done

for block in /sys/block/*/queue/scheduler; do
    echo "none" > $block 2>/dev/null || echo "noop" > $block 2>/dev/null
done

for iostats in /sys/block/*/queue/iostats; do
    echo 0 > $iostats 2>/dev/null
done

echo 0 > /proc/sys/vm/swappiness
echo 10 > /proc/sys/vm/stat_interval
echo 100 > /proc/sys/vm/vfs_cache_pressure
echo 8192 > /proc/sys/vm/min_free_kbytes
echo 3 > /proc/sys/vm/drop_caches

echo "bbr" > /proc/sys/net/ipv4/tcp_congestion_control 2>/dev/null

dumpsys deviceidle disable
cmd thermalservice override-status 0
settings put global cached_apps_freezer enabled
settings put global activity_manager_constants max_cached_processes=0
