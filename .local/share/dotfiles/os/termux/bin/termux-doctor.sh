#!/bin/sh
# termux-doctor.sh: POSIX health & diagnostics utility for the Termux +
# Termux:X11 + dwm + GPU stack environment.
#
# Audits:
#   1. Base environment, paths, XDG dirs, shell integration, dotfiles
#   2. Compute resources: CPU/load/uptime, RAM, swap, disk & log sizes
#   3. Required binaries, ~/bin scripts, Termux packages & known conflicts
#   4. Graphics stack & hardware acceleration (Vulkan, VirGL, Zink, Mesa, live X11)
#   5. dwm session supervisor state, stale files/orphans, session.log & PulseAudio
#   6. Display/HiDPI configuration, Termux:X11 preferences, fonts & dotfiles
#
# Strictly POSIX sh (no bashisms, no hardcoded device assumptions).

set -u

# shellcheck disable=SC1091
[ -r "$HOME/.local/lib/sh/env.sh" ] && . "$HOME/.local/lib/sh/env.sh"
if command -v dots_init_xdg >/dev/null 2>&1; then
    dots_init_xdg
    SYS_PREFIX="$(dots_detect_prefix)"
    DOC_TMPDIR="$(dots_detect_tmpdir "$SYS_PREFIX")"
else
    if [ -n "${PREFIX:-}" ] && [ -d "$PREFIX" ]; then
        SYS_PREFIX="$PREFIX"
    elif [ -d /data/data/com.termux/files/usr ]; then
        SYS_PREFIX="/data/data/com.termux/files/usr"
    else
        SYS_PREFIX="/usr"
    fi
    if [ -n "${TMPDIR:-}" ] && [ -d "$TMPDIR" ]; then
        DOC_TMPDIR="$TMPDIR"
    elif [ -d "$SYS_PREFIX/tmp" ]; then
        DOC_TMPDIR="$SYS_PREFIX/tmp"
    else
        DOC_TMPDIR="/tmp"
    fi
fi

DOC_WORK_DIR=""
cleanup_doc_workdir() {
    if [ -n "$DOC_WORK_DIR" ] && [ -d "$DOC_WORK_DIR" ]; then
        rm -rf "$DOC_WORK_DIR"
    fi
}
trap cleanup_doc_workdir EXIT INT TERM HUP

SCRIPT_NAME="$(basename -- "$0")"
SCRIPT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
HOME_BIN="$HOME/bin"
GPU_BIN="${GPU_BIN:-$HOME_BIN/gpu}"
GPU_STACK_BIN="${GPU_STACK_BIN:-$HOME_BIN/gpu-stack}"
DWM_SCRIPT_BIN="${DWM_SCRIPT_BIN:-$HOME_BIN/termux-dwm.sh}"
DWM_SESSION_BIN="${DWM_SESSION_BIN:-$HOME_BIN/dwm-session}"
X11_PREFS_BIN="${X11_PREFS_BIN:-$HOME_BIN/termux-x11-prefs}"
SUCKLESS_BIN="${SUCKLESS_BIN:-$HOME_BIN/suckless}"
DMENU_FILES_BIN="${DMENU_FILES_BIN:-$HOME_BIN/dmenu-files}"
DMENU_RUN_BIN="${DMENU_RUN_BIN:-$HOME_BIN/dmenu_run}"
SLSTATUS_BIN="${SLSTATUS_BIN:-$HOME/.local/bin/slstatus}"
CLIP_BIN="${CLIP_BIN:-$HOME_BIN/clip}"
CLIPBOARD_BIN="${CLIPBOARD_BIN:-$HOME_BIN/termux-clip}"
XDG_OPEN_BIN="${XDG_OPEN_BIN:-$HOME_BIN/xdg-open}"
DOTS_APPLY_BIN="${DOTS_APPLY_BIN:-$HOME_BIN/dots-apply}"

DOC_XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-$DOC_TMPDIR/runtime-$(id -u)}"
DOC_XDG_CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"
DOC_XDG_DATA_HOME="${XDG_DATA_HOME:-$HOME/.local/share}"
DOC_XDG_STATE_HOME="${XDG_STATE_HOME:-$HOME/.local/state}"

DISPLAY_NUM="${DWM_DISPLAY:-0}"
DWM_FULLSCREEN="${DWM_FULLSCREEN:-true}"
DWM_SCALE="${DWM_SCALE:-auto}"
DWM_DPI="${DWM_DPI:-}"

# Options
OPT_QUIET=0
OPT_NO_COLOR=0
OPT_SKIP_LIVE=0
OPT_STRICT=0

# Counters
CNT_PASS=0
CNT_INFO=0
CNT_WARN=0
CNT_FAIL=0

# Detected platform & display globals
HOST_PLATFORM="posix-linux"
ANDROID_MODEL=""
ANDROID_SOC=""
ANDROID_REL=""
ANDROID_SDK=""
ANDROID_LCD=""
ANDROID_EGL=""
ANDROID_VK=""
EXPECTED_SCALE="1"
EXPECTED_DPI="96"
EXPECTED_SCALE_REASON="default 1x (96 DPI)"
SESSION_ACTIVE=0
X11_REACHABLE=0

# ---------------------------------------------------------------------------
# Formatting & reporting helpers
# ---------------------------------------------------------------------------
init_colors() {
    if [ "$OPT_NO_COLOR" -eq 1 ] || [ -n "${NO_COLOR:-}" ] || [ ! -t 1 ]; then
        C_RESET=""
        C_BOLD=""
        C_DIM=""
        C_RED=""
        C_GREEN=""
        C_YELLOW=""
        C_CYAN=""
    else
        C_RESET="$(printf '\033[0m')"
        C_BOLD="$(printf '\033[1m')"
        C_DIM="$(printf '\033[2m')"
        C_RED="$(printf '\033[1;31m')"
        C_GREEN="$(printf '\033[1;32m')"
        C_YELLOW="$(printf '\033[1;33m')"
        C_CYAN="$(printf '\033[1;36m')"
    fi
}

section() {
    [ "$OPT_QUIET" -eq 1 ] && return 0
    printf '\n%s=== %s ===%s\n' "$C_BOLD" "$1" "$C_RESET"
}

report_pass() {
    CNT_PASS=$((CNT_PASS + 1))
    [ "$OPT_QUIET" -eq 1 ] && return 0
    printf '%s[PASS]%s %s\n' "$C_GREEN" "$C_RESET" "$1"
}

report_info() {
    CNT_INFO=$((CNT_INFO + 1))
    [ "$OPT_QUIET" -eq 1 ] && return 0
    printf '%s[INFO]%s %s\n' "$C_CYAN" "$C_RESET" "$1"
}

report_warn() {
    CNT_WARN=$((CNT_WARN + 1))
    printf '%s[WARN]%s %s\n' "$C_YELLOW" "$C_RESET" "$1"
    if [ -n "${2:-}" ]; then
        printf '       %s-> %s%s\n' "$C_DIM" "$2" "$C_RESET"
    fi
}

report_fail() {
    CNT_FAIL=$((CNT_FAIL + 1))
    printf '%s[FAIL]%s %s\n' "$C_RED" "$C_RESET" "$1"
    if [ -n "${2:-}" ]; then
        printf '       %s-> %s%s\n' "$C_DIM" "$2" "$C_RESET"
    fi
}

usage() {
    cat <<EOF
Usage: $SCRIPT_NAME [OPTIONS]

Run a full health, graphics acceleration, configuration, and resource check
for the Termux + Termux:X11 + dwm setup.

Options:
  -d, --display N   Target X11 display number (default: ${DISPLAY_NUM})
  -q, --quiet       Only print warnings, failures, and the final summary
      --skip-live   Skip live X11/GLX/EGL/xrdb checks even if a session is active
      --strict      Exit with status 1 if any WARN is reported (default: FAIL only)
      --no-color    Disable ANSI color output (also honors NO_COLOR)
  -h, --help        Show this help message

Exit codes:
  0  Environment healthy (or only warnings without --strict)
  1  One or more failures detected (or warnings with --strict)
EOF
}

# ---------------------------------------------------------------------------
# Generic POSIX utilities
# ---------------------------------------------------------------------------
run_with_timeout() {
    if command -v dots_run_timeout >/dev/null 2>&1; then
        dots_run_timeout "$@"
        return $?
    fi
    _rwt_sec="$1"
    shift
    if command -v timeout >/dev/null 2>&1; then
        timeout "$_rwt_sec" "$@"
    else
        "$@"
    fi
}

get_prop() {
    if command -v getprop >/dev/null 2>&1; then
        getprop "$1" 2>/dev/null | tr -d '\r'
    fi
}

read_pid_file() {
    if [ -r "$1" ]; then
        IFS= read -r _rpf_val <"$1" || _rpf_val=""
        printf '%s\n' "$_rpf_val"
    fi
}

fmt_kb() {
    # Format KiB integer into human-readable MiB / GiB
    awk -v kb="$1" 'BEGIN {
        if (kb >= 1048576) {
            printf "%.2f GiB", kb / 1048576.0;
        } else if (kb >= 1024) {
            printf "%.1f MiB", kb / 1024.0;
        } else {
            printf "%d KiB", kb;
        }
    }'
}

path_perm_octal() {
    if command -v stat >/dev/null 2>&1; then
        stat -c '%a' "$1" 2>/dev/null || stat -f '%Lp' "$1" 2>/dev/null || true
    fi
}

file_size_bytes() {
    if [ -f "$1" ]; then
        if command -v stat >/dev/null 2>&1; then
            stat -c '%s' "$1" 2>/dev/null || stat -f '%z' "$1" 2>/dev/null || wc -c <"$1" | tr -d '[:space:]'
        else
            wc -c <"$1" | tr -d '[:space:]'
        fi
    else
        printf '0\n'
    fi
}

is_pkg_installed() {
    command -v dpkg-query >/dev/null 2>&1 || return 2
    _ipi_st="$(dpkg-query -W -f='${Status}' "$1" 2>/dev/null || true)"
    [ "$_ipi_st" = "install ok installed" ]
}

pkg_version() {
    command -v dpkg-query >/dev/null 2>&1 || return 1
    dpkg-query -W -f='${Version}' "$1" 2>/dev/null || true
}

resolve_expected_scaling() {
    if command -v dots_resolve_display_scaling >/dev/null 2>&1; then
        dots_resolve_display_scaling
        EXPECTED_SCALE="$DISPLAY_SCALE"
        EXPECTED_DPI="$X11_DPI"
        EXPECTED_SCALE_REASON="$DISPLAY_SCALE_REASON"
        return 0
    fi
}

# ---------------------------------------------------------------------------
# 1. Environment & System
# ---------------------------------------------------------------------------
check_environment() {
    section "1. Environment & System"

    if [ -e /system/bin/getprop ] || [ -n "${TERMUX_VERSION:-}" ]; then
        HOST_PLATFORM="termux-android"
        ANDROID_MODEL="$(get_prop ro.product.model)"
        ANDROID_SOC="$(get_prop ro.hardware)"
        ANDROID_REL="$(get_prop ro.build.version.release)"
        ANDROID_SDK="$(get_prop ro.build.version.sdk)"
        ANDROID_LCD="$(get_prop ro.sf.lcd_density)"
        ANDROID_EGL="$(get_prop ro.hardware.egl)"
        ANDROID_VK="$(get_prop ro.hardware.vulkan)"
    else
        HOST_PLATFORM="posix-linux"
    fi

    _ce_arch="$(uname -m 2>/dev/null || printf unknown)"
    _ce_kern="$(uname -r 2>/dev/null || printf unknown)"
    report_info "Platform: $HOST_PLATFORM | Arch: $_ce_arch | Kernel: $_ce_kern"

    if [ "$HOST_PLATFORM" = "termux-android" ]; then
        report_info "Device: ${ANDROID_MODEL:-unknown} (SoC: ${ANDROID_SOC:-unknown}) | Android ${ANDROID_REL:-?} (SDK ${ANDROID_SDK:-?}) | LCD density: ${ANDROID_LCD:-?}"
        report_info "Android GPU HAL: egl=${ANDROID_EGL:-unknown}, vulkan=${ANDROID_VK:-unknown} | Termux: ${TERMUX_VERSION:-unknown}"
    fi

    # PREFIX & TMPDIR & XDG_RUNTIME_DIR
    if [ -d "$SYS_PREFIX" ]; then
        report_pass "SYS_PREFIX exists: $SYS_PREFIX"
    else
        report_fail "SYS_PREFIX missing: $SYS_PREFIX" "Verify PREFIX environment variable"
    fi

    if [ -d "$DOC_TMPDIR" ] && [ -w "$DOC_TMPDIR" ]; then
        report_pass "TMPDIR writable: $DOC_TMPDIR"
    else
        report_fail "TMPDIR missing or not writable: $DOC_TMPDIR" "Create/fix permissions on $DOC_TMPDIR"
    fi

    if [ -z "${XDG_RUNTIME_DIR:-}" ]; then
        report_warn "XDG_RUNTIME_DIR is unset in current shell (termux-dwm.sh falls back to $DOC_TMPDIR)" \
            "Ensure ~/.bashrc and ~/.profile export XDG_RUNTIME_DIR"
    elif [ -d "$XDG_RUNTIME_DIR" ] && [ -w "$XDG_RUNTIME_DIR" ]; then
        _ce_rperm="$(path_perm_octal "$XDG_RUNTIME_DIR")"
        if [ -n "$_ce_rperm" ] && [ "$_ce_rperm" != "700" ]; then
            report_warn "XDG_RUNTIME_DIR=$XDG_RUNTIME_DIR has mode $_ce_rperm (expected 700)" \
                "Run: chmod 700 \"$XDG_RUNTIME_DIR\""
        else
            report_pass "XDG_RUNTIME_DIR ready: $XDG_RUNTIME_DIR (mode ${_ce_rperm:-ok})"
        fi
    else
        report_fail "XDG_RUNTIME_DIR is not a writable directory: $XDG_RUNTIME_DIR" \
            "Run: mkdir -p -m 700 \"$XDG_RUNTIME_DIR\""
    fi

    # PATH order check: ~/bin must precede $PREFIX/bin for local wrappers (gpu, xdg-open, clip)
    _ce_pos_home=0
    _ce_pos_sys=0
    _ce_idx=0
    _ce_old_ifs="$IFS"
    IFS=:
    for _ce_d in $PATH; do
        _ce_idx=$((_ce_idx + 1))
        if [ "$_ce_d" = "$HOME/bin" ] && [ "$_ce_pos_home" -eq 0 ]; then
            _ce_pos_home="$_ce_idx"
        fi
        if [ "$_ce_d" = "$SYS_PREFIX/bin" ] && [ "$_ce_pos_sys" -eq 0 ]; then
            _ce_pos_sys="$_ce_idx"
        fi
    done
    IFS="$_ce_old_ifs"

    if [ "$_ce_pos_home" -eq 0 ]; then
        report_warn "$HOME/bin is not in PATH" \
            "Add 'export PATH=\"\$HOME/bin:\$PATH\"' in ~/.profile and ~/.bashrc so local wrappers in ~/bin take priority"
    elif [ "$_ce_pos_sys" -gt 0 ] && [ "$_ce_pos_home" -gt "$_ce_pos_sys" ]; then
        report_warn "$HOME/bin appears after $SYS_PREFIX/bin in PATH" \
            "Prepend \$HOME/bin before \$PREFIX/bin so local wrappers (gpu, xdg-open, clip) override $SYS_PREFIX/bin"
    else
        report_pass "PATH includes $HOME/bin ahead of $SYS_PREFIX/bin"
    fi

    # Locale check
    _ce_lang="${LANG:-}"
    case "$_ce_lang" in
        *UTF-8*|*utf8*)
            report_pass "Locale UTF-8 active: LANG=$_ce_lang"
            ;;
        "")
            report_info "LANG is unset in current shell (termux-dwm.sh defaults to en_US.UTF-8)"
            ;;
        *)
            report_warn "LANG is not UTF-8: $_ce_lang" "Export LANG=en_US.UTF-8 for proper dwm/st glyph rendering"
            ;;
    esac

    # Termux shared storage symlink
    if [ "$HOST_PLATFORM" = "termux-android" ]; then
        if [ -d "$HOME/storage" ]; then
            report_pass "Termux shared storage configured ($HOME/storage)"
        else
            report_info "Termux shared storage ($HOME/storage) not linked (run 'termux-setup-storage' if Android shared files are needed)"
        fi
    fi

    # Dotfiles bare repo check
    if [ -d "$HOME/.cfg" ] && command -v git >/dev/null 2>&1; then
        _ce_dirty="$(git --git-dir="$HOME/.cfg" --work-tree="$HOME" status --porcelain 2>/dev/null | wc -l | tr -d '[:space:]')"
        if [ "${_ce_dirty:-0}" -gt 0 ]; then
            report_info "Dotfiles bare repo (~/.cfg): $_ce_dirty modified tracked file(s) (check with 'config status')"
        else
            report_pass "Dotfiles bare repo (~/.cfg): clean"
        fi
    fi
}

# ---------------------------------------------------------------------------
# 2. Compute Resources (CPU, Load, Memory, Swap, Disk)
# ---------------------------------------------------------------------------
check_resources() {
    section "2. Compute Resources (CPU, Memory, Swap & Disk)"

    # CPU cores (Linux + BSD)
    _cr_cpus=""
    if command -v nproc >/dev/null 2>&1; then
        _cr_cpus="$(nproc 2>/dev/null || true)"
    fi
    if [ -z "$_cr_cpus" ] && command -v sysctl >/dev/null 2>&1; then
        _cr_cpus="$(sysctl -n hw.ncpu 2>/dev/null || true)"
    fi
    if [ -z "$_cr_cpus" ] && [ -r /proc/cpuinfo ]; then
        _cr_cpus="$(grep -c '^processor' /proc/cpuinfo 2>/dev/null || true)"
    fi
    [ -n "$_cr_cpus" ] || _cr_cpus="?"

    # Uptime & load average (LC_ALL=C for portable parsing across GNU/BSD/locales)
    _cr_up_raw=""
    if command -v uptime >/dev/null 2>&1; then
        _cr_up_raw="$(LC_ALL=C uptime 2>/dev/null || true)"
    fi
    if [ -n "$_cr_up_raw" ]; then
        _cr_up_clean="$(printf '%s\n' "$_cr_up_raw" | sed 's/^[[:space:]]*//')"
        report_info "CPU cores: $_cr_cpus | Uptime/Load: $_cr_up_clean"
        _cr_load1="$(printf '%s\n' "$_cr_up_raw" | sed -n 's/.*load averages*:[[:space:]]*\([0-9][0-9.]*\).*/\1/p')"
        if [ -n "$_cr_load1" ] && [ "$_cr_cpus" != "?" ]; then
            _cr_high="$(awk -v l="$_cr_load1" -v c="$_cr_cpus" 'BEGIN {
                if (l + 0 > c * 2.5) print 2;
                else if (l + 0 > c * 1.5) print 1;
                else print 0;
            }')"
            if [ "$_cr_high" -eq 2 ]; then
                report_warn "High 1-min system load: $_cr_load1 across $_cr_cpus cores" \
                    "Check busy background Android/Termux tasks (ps / top)"
            elif [ "$_cr_high" -eq 1 ]; then
                report_info "Elevated 1-min system load: $_cr_load1 across $_cr_cpus cores (common on Android with active background tasks)"
            fi
        fi
    else
        report_info "CPU cores: $_cr_cpus | Uptime/Load: unavailable"
    fi

    # Memory & Swap from /proc/meminfo (exact KiB values)
    _cr_mtot=""
    _cr_mavail=""
    _cr_mfree=""
    _cr_stot=""
    _cr_sfree=""
    if [ -r /proc/meminfo ]; then
        _cr_mtot="$(awk '$1 == "MemTotal:"     { print $2; exit }' /proc/meminfo)"
        _cr_mavail="$(awk '$1 == "MemAvailable:" { print $2; exit }' /proc/meminfo)"
        _cr_mfree="$(awk '$1 == "MemFree:"      { print $2; exit }' /proc/meminfo)"
        _cr_stot="$(awk '$1 == "SwapTotal:"    { print $2; exit }' /proc/meminfo)"
        _cr_sfree="$(awk '$1 == "SwapFree:"     { print $2; exit }' /proc/meminfo)"
    fi

    if [ -n "$_cr_mtot" ] && [ "$_cr_mtot" -gt 0 ]; then
        [ -n "$_cr_mavail" ] || _cr_mavail="${_cr_mfree:-0}"
        _cr_mused=$((_cr_mtot - _cr_mavail))
        [ "$_cr_mused" -lt 0 ] && _cr_mused=0
        _cr_mpct="$(awk -v u="$_cr_mused" -v t="$_cr_mtot" 'BEGIN { printf "%d", int((u * 100.0 / t) + 0.5) }')"
        _cr_mmsg="RAM: $(fmt_kb "$_cr_mavail") available / $(fmt_kb "$_cr_mtot") total (${_cr_mpct}% used, $(fmt_kb "$_cr_mfree") free)"

        if [ "$_cr_mavail" -lt 524288 ] || [ "$_cr_mpct" -ge 92 ]; then
            report_fail "$_cr_mmsg" \
                "Very low available RAM (<512 MiB or >=92% used); Android LMK may kill Termux/Chromium"
        elif [ "$_cr_mavail" -lt 1048576 ] || [ "$_cr_mpct" -ge 82 ]; then
            report_warn "$_cr_mmsg" \
                "Available RAM below 1 GiB; close heavy apps before launching Chromium/VirGL"
        else
            report_pass "$_cr_mmsg"
        fi
    else
        report_warn "Unable to read RAM metrics from /proc/meminfo"
    fi

    if [ -n "$_cr_stot" ] && [ "$_cr_stot" -gt 0 ]; then
        _cr_sused=$((_cr_stot - ${_cr_sfree:-0}))
        [ "$_cr_sused" -lt 0 ] && _cr_sused=0
        _cr_spct="$(awk -v u="$_cr_sused" -v t="$_cr_stot" 'BEGIN { printf "%d", int((u * 100.0 / t) + 0.5) }')"
        _cr_smsg="Swap: $(fmt_kb "${_cr_sfree:-0}") free / $(fmt_kb "$_cr_stot") total (${_cr_spct}% used)"
        if [ "$_cr_spct" -ge 85 ]; then
            report_warn "$_cr_smsg" "Heavy swap pressure; interactive latency may degrade"
        else
            report_pass "$_cr_smsg"
        fi
    else
        report_info "Swap: none configured"
    fi

    # Disk space checks (deduplicated by filesystem+size, labeled by checked path)
    _cr_seen_fs="|"
    _cr_specs="HOME:$HOME PREFIX:$SYS_PREFIX TMPDIR:$DOC_TMPDIR"
    [ "$HOST_PLATFORM" = "termux-android" ] && _cr_specs="$_cr_specs STORAGE:/storage/emulated"
    for _cr_spec in $_cr_specs; do
        _cr_lbl="${_cr_spec%%:*}"
        _cr_path="${_cr_spec#*:}"
        [ -d "$_cr_path" ] || continue
        _cr_df_line="$(df -Pk "$_cr_path" 2>/dev/null | awk 'NR==2 { print $1 "|" $2 "|" $3 "|" $4 "|" $5 }')"
        [ -n "$_cr_df_line" ] || continue

        _cr_fs="$(printf '%s' "$_cr_df_line" | cut -d'|' -f1)"
        _cr_dtot="$(printf '%s' "$_cr_df_line" | cut -d'|' -f2)"
        _cr_dused="$(printf '%s' "$_cr_df_line" | cut -d'|' -f3)"
        _cr_davail="$(printf '%s' "$_cr_df_line" | cut -d'|' -f4)"
        _cr_dpct="$(printf '%s' "$_cr_df_line" | cut -d'|' -f5 | tr -d '%')"

        _cr_key="${_cr_fs}:${_cr_dtot}"
        case "$_cr_seen_fs" in
            *"|${_cr_key}|"*)
                continue
                ;;
        esac
        _cr_seen_fs="${_cr_seen_fs}${_cr_key}|"

        _cr_dmsg="Disk ($_cr_lbl -> $_cr_path, $_cr_fs): $(fmt_kb "$_cr_davail") free / $(fmt_kb "$_cr_dtot") total (${_cr_dpct}% used)"
        if [ "$_cr_davail" -lt 524288 ] || [ "$_cr_dpct" -ge 95 ]; then
            report_fail "$_cr_dmsg" "Critically low disk space (<512 MiB or >=95% used); clean caches or packages"
        elif [ "$_cr_davail" -lt 2097152 ] || [ "$_cr_dpct" -ge 85 ]; then
            report_warn "$_cr_dmsg" "Low disk space (<2 GiB or >=85% used); consider running 'pkg clean'"
        else
            report_pass "$_cr_dmsg"
        fi
    done

    # Check dwm session log size
    _cr_log="$DOC_XDG_STATE_HOME/dwm/session.log"
    if [ -f "$_cr_log" ]; then
        _cr_lbytes="$(file_size_bytes "$_cr_log")"
        _cr_lkb=$((_cr_lbytes / 1024))
        if [ "$_cr_lbytes" -gt 20971520 ]; then
            report_warn "Session log is large ($(fmt_kb "$_cr_lkb")): $_cr_log" \
                "Truncate or restart session to reclaim space"
        else
            report_info "Session log size: $(fmt_kb "$_cr_lkb") ($_cr_log)"
        fi
    fi
}

# ---------------------------------------------------------------------------
# 3. Scripts, Binaries & Termux Packages
# ---------------------------------------------------------------------------
check_script_file() {
    _csf_path="$1"
    _csf_name="$2"
    _csf_check_sh="${3:-1}"

    if [ ! -f "$_csf_path" ]; then
        report_fail "Missing script: $_csf_path" "Restore $_csf_name from dotfiles"
        return 1
    fi
    if [ ! -x "$_csf_path" ]; then
        report_fail "Script not executable: $_csf_path" "Run: chmod +x \"$_csf_path\""
        return 1
    fi
    if [ "$_csf_check_sh" -eq 1 ]; then
        if ! sh -n "$_csf_path" 2>/dev/null; then
            report_fail "POSIX syntax error in $_csf_path" "Run: sh -n \"$_csf_path\""
            return 1
        fi
        if command -v dash >/dev/null 2>&1 && ! dash -n "$_csf_path" 2>/dev/null; then
            report_warn "dash syntax check failed for $_csf_path (possible non-POSIX construct)" \
                "Run: dash -n \"$_csf_path\""
            return 0
        fi
    fi
    report_pass "Script OK: $_csf_path"
    return 0
}

check_binaries_and_packages() {
    section "3. Scripts, Binaries & Packages"

    # Managed scripts in ~/bin
    check_script_file "$DWM_SCRIPT_BIN" "termux-dwm.sh" 1
    check_script_file "$DWM_SESSION_BIN" "dwm-session" 1
    check_script_file "$DOTS_APPLY_BIN" "dots-apply" 1
    check_script_file "$GPU_BIN" "gpu wrapper" 1
    check_script_file "$GPU_STACK_BIN" "gpu-stack" 1
    check_script_file "$X11_PREFS_BIN" "termux-x11-prefs" 1
    check_script_file "$SUCKLESS_BIN" "suckless" 1
    check_script_file "$DMENU_RUN_BIN" "dmenu_run" 1
    check_script_file "$DMENU_FILES_BIN" "dmenu-files" 1
    check_script_file "$CLIP_BIN" "clip" 1
    check_script_file "$XDG_OPEN_BIN" "xdg-open wrapper" 1

    # Verify local suckless tools (dwm, dmenu, st, slstatus) built from ~/src/suckless into ~/.local/bin
    _cbp_sl_miss=""
    for _cbp_sl in dwm dmenu st slstatus; do
        if [ ! -x "$HOME/.local/bin/$_cbp_sl" ]; then
            _cbp_sl_miss="${_cbp_sl_miss:+$_cbp_sl_miss }$_cbp_sl"
        fi
    done
    if [ -z "$_cbp_sl_miss" ]; then
        report_pass "Local suckless binaries built in $HOME/.local/bin (dwm, dmenu, st, slstatus)"
    else
        report_warn "Missing local suckless binary(ies) in $HOME/.local/bin: $_cbp_sl_miss" \
            "Run: ~/bin/suckless install"
    fi

    # Verify st resolves to locally built HiDPI-native binary in ~/.local/bin/st
    _cbp_st="$(command -v st 2>/dev/null || true)"
    if [ -z "$_cbp_st" ]; then
        report_warn "'st' not found in PATH" "Run: ~/bin/suckless install st"
    elif [ "$_cbp_st" = "$HOME/.local/bin/st" ]; then
        report_pass "'st' resolves to local point-size HiDPI build: $_cbp_st"
    else
        report_warn "'st' resolves to $_cbp_st instead of $HOME/.local/bin/st" \
            "Run '~/bin/suckless install st' and ensure \$HOME/.local/bin precedes \$PREFIX/bin in PATH"
    fi

    # Status bar binary
    if [ -x "$SLSTATUS_BIN" ]; then
        report_pass "Status bar available: $SLSTATUS_BIN"
    elif command -v slstatus >/dev/null 2>&1; then
        report_pass "Status bar available: $(command -v slstatus)"
    else
        report_warn "No status bar binary found ($SLSTATUS_BIN or slstatus)" \
            "Run: ~/bin/suckless install slstatus"
    fi

    # Clipboard bridge script
    if [ -x "$CLIPBOARD_BIN" ]; then
        report_pass "Clipboard bridge available: $CLIPBOARD_BIN"
    else
        report_warn "Clipboard bridge not found or not executable: $CLIPBOARD_BIN" \
            "Restore ~/bin/termux-clip for seamless Android <-> X11 <-> Termux clipboard sync"
    fi

    # Core required binaries (platform-aware: termux-x11 on Android, Xorg/startx on Linux/Unix)
    if [ "$HOST_PLATFORM" = "termux-android" ]; then
        _cbp_reqs="termux-x11 dwm dbus-run-session"
    else
        _cbp_reqs="dwm"
    fi
    for _cbp_req in $_cbp_reqs; do
        if command -v "$_cbp_req" >/dev/null 2>&1; then
            report_pass "Core binary present: $_cbp_req ($(command -v "$_cbp_req"))"
        else
            report_fail "Missing core binary: $_cbp_req" "Install via package manager or '~/bin/suckless install'"
        fi
    done

    # Recommended session & diagnostic tools
    _cbp_missing_opt=""
    _cbp_opt_list="xrdb xdpyinfo dmenu vulkaninfo glxinfo eglinfo"
    [ "$HOST_PLATFORM" = "termux-android" ] && _cbp_opt_list="termux-x11-preference setsid timeout pulseaudio pactl $_cbp_opt_list"
    for _cbp_opt in $_cbp_opt_list; do
        if ! command -v "$_cbp_opt" >/dev/null 2>&1; then
            _cbp_missing_opt="${_cbp_missing_opt:+$_cbp_missing_opt }$_cbp_opt"
        fi
    done
    if [ -n "$_cbp_missing_opt" ]; then
        report_warn "Missing recommended tools: $_cbp_missing_opt" \
            "Install corresponding packages (xorg-xrdb, xorg-xdpyinfo, vulkan-tools, mesa-demos, pulseaudio, etc.)"
    else
        report_pass "All recommended X11, GPU audit, and audio tools are installed"
    fi

    # Chromium binary check
    if command -v chromium-browser >/dev/null 2>&1; then
        report_pass "Chromium binary present: $(command -v chromium-browser)"
    elif command -v chromium >/dev/null 2>&1; then
        report_pass "Chromium binary present: $(command -v chromium)"
    else
        report_info "Chromium not installed in PATH"
    fi

    # Termux dpkg checks & known package conflict detection (Termux ONLY)
    if [ "$HOST_PLATFORM" = "termux-android" ] && command -v dpkg-query >/dev/null 2>&1; then
        # Conflict documented in GRAPHICS_STACK.md §2.4
        if is_pkg_installed vulkan-loader-android; then
            report_fail "Conflicting package installed: vulkan-loader-android" \
                "Replace with 'vulkan-loader-generic' (vulkan-loader-android breaks Mesa and lacks X11 WSI)"
        fi
        if is_pkg_installed mesa-vulkan-icd-swrast; then
            report_warn "Software Vulkan ICD installed: mesa-vulkan-icd-swrast" \
                "Remove with 'pkg remove mesa-vulkan-icd-swrast' to avoid software Vulkan fallback"
        fi

        _cbp_pkg_miss=""
        _cbp_pkg_summary=""
        for _cbp_p in mesa vulkan-loader-generic termux-x11-nightly virglrenderer-android angle-android; do
            if is_pkg_installed "$_cbp_p"; then
                _cbp_v="$(pkg_version "$_cbp_p")"
                _cbp_pkg_summary="${_cbp_pkg_summary:+$_cbp_pkg_summary, }${_cbp_p}=${_cbp_v}"
            else
                _cbp_pkg_miss="${_cbp_pkg_miss:+$_cbp_pkg_miss }$_cbp_p"
            fi
        done

        if [ -n "$_cbp_pkg_summary" ]; then
            report_info "Core packages: $_cbp_pkg_summary"
        fi
        if [ -n "$_cbp_pkg_miss" ]; then
            report_warn "Expected Termux graphics/session packages not installed: $_cbp_pkg_miss" \
                "Run: pkg install $_cbp_pkg_miss"
        else
            report_pass "Core Termux graphics & X11 packages installed"
        fi

        # Check hardware Vulkan ICD packages (either wrapper or freedreno/turnip)
        _cbp_hw_vk_pkgs=""
        for _cbp_vp in pipetto-crypto-vulkan-icd-wrapper mesa-vulkan-icd-freedreno; do
            if is_pkg_installed "$_cbp_vp"; then
                _cbp_hw_vk_pkgs="${_cbp_hw_vk_pkgs:+$_cbp_hw_vk_pkgs }$_cbp_vp"
            fi
        done
        if [ -n "$_cbp_hw_vk_pkgs" ]; then
            report_pass "Hardware Vulkan ICD package(s) installed: $_cbp_hw_vk_pkgs"
        else
            report_warn "No hardware Vulkan ICD package installed (pipetto-crypto-vulkan-icd-wrapper / mesa-vulkan-icd-freedreno)" \
                "Install pipetto-crypto-vulkan-icd-wrapper (Mali/Exynos/universal) or mesa-vulkan-icd-freedreno (Adreno)"
        fi

        # Validate package manifest doesn't contain obsolete/conflicting entries
        _cbp_manifest="$DOC_XDG_DATA_HOME/package-manager/termux"
        if [ -f "$_cbp_manifest" ]; then
            _cbp_bad_man=""
            if grep -qE '^[[:space:]]*virglrenderer-mesa-zink([[:space:]]|$)' "$_cbp_manifest" 2>/dev/null; then
                _cbp_bad_man="${_cbp_bad_man:+$_cbp_bad_man }virglrenderer-mesa-zink"
            fi
            if grep -qE '^[[:space:]]*vulkan-loader-android([[:space:]]|$)' "$_cbp_manifest" 2>/dev/null; then
                _cbp_bad_man="${_cbp_bad_man:+$_cbp_bad_man }vulkan-loader-android"
            fi
            if [ -n "$_cbp_bad_man" ]; then
                report_warn "Package manifest $_cbp_manifest contains obsolete/conflicting entries: $_cbp_bad_man" \
                    "Remove them in favor of virglrenderer-android and vulkan-loader-generic"
            else
                report_pass "Bootstrap package manifest clean: $_cbp_manifest"
            fi
        fi
    fi
}

# ---------------------------------------------------------------------------
# 4. Graphics Stack & Hardware Acceleration
# ---------------------------------------------------------------------------
check_graphics_stack() {
    section "4. Graphics Stack & Hardware Acceleration"

    # Kernel GPU device nodes
    _cg_nodes=""
    for _cg_dev in /dev/mali0 /dev/kgsl-3d0 /dev/dri/renderD128 /dev/dri/card0; do
        if [ -e "$_cg_dev" ]; then
            _cg_rw="no-rw"
            [ -r "$_cg_dev" ] && [ -w "$_cg_dev" ] && _cg_rw="rw"
            _cg_nodes="${_cg_nodes:+$_cg_nodes, }${_cg_dev}(${_cg_rw})"
        fi
    done
    if [ -n "$_cg_nodes" ]; then
        report_info "Kernel GPU/DRM nodes: $_cg_nodes"
    else
        report_warn "No GPU/DRM device nodes detected (/dev/mali0, /dev/kgsl-3d0, /dev/dri/*)"
    fi

    # Vulkan ICD manifests inventory
    _cg_icd_dir="$SYS_PREFIX/share/vulkan/icd.d"
    _cg_hw_icds=""
    _cg_sw_icds=""
    if [ -d "$_cg_icd_dir" ]; then
        for _cg_f in "$_cg_icd_dir"/*.json; do
            [ -f "$_cg_f" ] || continue
            _cg_b="$(basename -- "$_cg_f")"
            case "$(printf '%s' "$_cg_b" | tr '[:upper:]' '[:lower:]')" in
                lvp_icd*|*swrast*|*swiftshader*|*lavapipe*|*mock*)
                    _cg_sw_icds="${_cg_sw_icds:+$_cg_sw_icds, }$_cg_b"
                    ;;
                *)
                    _cg_hw_icds="${_cg_hw_icds:+$_cg_hw_icds, }$_cg_b"
                    ;;
            esac
        done
    fi

    if [ -n "$_cg_hw_icds" ]; then
        report_pass "Vulkan hardware ICD manifest(s) in $_cg_icd_dir: $_cg_hw_icds"
    elif [ -n "$_cg_sw_icds" ]; then
        report_warn "Only software Vulkan ICD(s) found in $_cg_icd_dir: $_cg_sw_icds" \
            "Install pipetto-crypto-vulkan-icd-wrapper or mesa-vulkan-icd-freedreno for hardware Vulkan"
    else
        report_fail "No Vulkan ICD manifests found in $_cg_icd_dir" \
            "Install vulkan-loader-generic and a hardware Vulkan ICD"
    fi
    [ -n "$_cg_sw_icds" ] && report_info "Software Vulkan ICD(s) present: $_cg_sw_icds"

    # VirGL bridge binary check
    if command -v virgl_test_server_android >/dev/null 2>&1; then
        report_pass "VirGL server present: $(command -v virgl_test_server_android)"
    elif command -v virgl_test_server >/dev/null 2>&1; then
        report_pass "VirGL server present: $(command -v virgl_test_server)"
    else
        report_warn "VirGL server not found (virgl_test_server_android)" \
            "Install virglrenderer-android if GPU does not support Mesa Zink"
    fi

    # Evaluate gpu-stack environment resolution in an isolated subshell
    if [ ! -x "$GPU_STACK_BIN" ]; then
        report_fail "gpu-stack helper unavailable at $GPU_STACK_BIN" \
            "Restore ~/bin/gpu-stack; termux-dwm.sh will fall back to software rendering without it"
        return 1
    fi

    _cg_env_out="$("$GPU_STACK_BIN" env --mode "${DWM_GPU_MODE:-auto}" --virgl-backend "${DWM_VIRGL_BACKEND:-auto}" 2>/dev/null || true)"
    if [ -z "$_cg_env_out" ]; then
        report_fail "gpu-stack env returned empty output" "Run '$GPU_STACK_BIN probe' to inspect errors"
        return 1
    fi

    # Extract resolved variables in a clean subshell without polluting doctor's own env
    _cg_summary="$(sh -c '
        unset CHROMIUM_USER_FLAGS
        eval "$1"
        printf "%s\n%s\n%s\n%s\n%s\n%s\n%s\n%s\n%s\n%s\n%s\n%s\n" \
            "${GPU_STACK_BACKEND:-}" \
            "${GPU_STACK_VULKAN_DEVICE:-}" \
            "${GPU_STACK_VULKAN_ICD:-}" \
            "${GPU_STACK_VIRGL_BACKEND:-}" \
            "${GPU_STACK_REASON:-}" \
            "${GALLIUM_DRIVER:-}" \
            "${MESA_LOADER_DRIVER_OVERRIDE:-}" \
            "${LIBGL_KOPPER_DISABLE:-}" \
            "${LIBGL_ALWAYS_SOFTWARE:-}" \
            "${XDG_DATA_DIRS:-}" \
            "${CHROMIUM_USER_FLAGS:-}" \
            "${VK_ICD_FILENAMES:-}"
    ' sh "$_cg_env_out" 2>/dev/null || true)"

    _cg_backend="$(printf '%s\n' "$_cg_summary" | sed -n '1p')"
    _cg_vk_dev="$(printf '%s\n' "$_cg_summary" | sed -n '2p')"
    _cg_vk_icd="$(printf '%s\n' "$_cg_summary" | sed -n '3p')"
    _cg_virgl_be="$(printf '%s\n' "$_cg_summary" | sed -n '4p')"
    _cg_reason="$(printf '%s\n' "$_cg_summary" | sed -n '5p')"
    _cg_gallium="$(printf '%s\n' "$_cg_summary" | sed -n '6p')"
    _cg_loader="$(printf '%s\n' "$_cg_summary" | sed -n '7p')"
    _cg_kopper="$(printf '%s\n' "$_cg_summary" | sed -n '8p')"
    _cg_sw="$(printf '%s\n' "$_cg_summary" | sed -n '9p')"
    _cg_xdg_data="$(printf '%s\n' "$_cg_summary" | sed -n '10p')"
    _cg_chr_flags="$(printf '%s\n' "$_cg_summary" | sed -n '11p')"

    case "$_cg_backend" in
        virgl|zink|turnip|native)
            report_pass "Resolved GPU stack: backend=$_cg_backend | vulkan=${_cg_vk_dev:-none} | virgl=${_cg_virgl_be:-none}"
            report_info "Stack rationale: ${_cg_reason:-none}"
            ;;
        swrast)
            report_warn "Resolved GPU stack is software fallback (swrast/llvmpipe): ${_cg_reason:-unknown}" \
                "Check hardware Vulkan ICD and virglrenderer-android installation"
            ;;
        *)
            report_fail "Unexpected GPU stack backend: '${_cg_backend:-empty}'" \
                "Run '$GPU_STACK_BIN probe' to debug"
            ;;
    esac

    # Validate XDG_DATA_DIRS contains $PREFIX/share (needed for Chromium's libvulkan loader)
    case ":$_cg_xdg_data:" in
        *":${SYS_PREFIX}/share:"*)
            report_pass "gpu-stack exports XDG_DATA_DIRS with $SYS_PREFIX/share (Vulkan ICD discovery OK)"
            ;;
        *)
            report_warn "gpu-stack XDG_DATA_DIRS missing $SYS_PREFIX/share: ${_cg_xdg_data:-<empty>}" \
                "Chromium's embedded Vulkan loader may fail with 'Found no drivers!'"
            ;;
    esac

    # Validate VirGL isolation (dwm on llvmpipe + on-demand gpu wrapper on VirGL native GLES)
    if [ "$_cg_backend" = "virgl" ]; then
        if [ "$_cg_gallium" = "llvmpipe" ] && [ "$_cg_sw" = "1" ] && [ -z "$_cg_loader" ] && [ "$_cg_kopper" = "1" ]; then
            report_pass "Base dwm session isolated in software (llvmpipe, LIBGL_ALWAYS_SOFTWARE=1, LIBGL_KOPPER_DISABLE=1)"
        else
            report_warn "Base session isolation vars deviate (GALLIUM=$_cg_gallium SW=$_cg_sw LOADER=${_cg_loader:-unset} KOPPER=$_cg_kopper)" \
                "Expected GALLIUM_DRIVER=llvmpipe, LIBGL_ALWAYS_SOFTWARE=1, MESA_LOADER_DRIVER_OVERRIDE unset, LIBGL_KOPPER_DISABLE=1"
        fi

        if [ "$_cg_virgl_be" = "native" ]; then
            report_pass "VirGL default backend targets native Android GLES (avoids ANGLE-Vulkan glyph/icon corruption)"
        else
            report_info "VirGL backend override active: $_cg_virgl_be"
        fi

        if [ -r "$GPU_BIN" ] && \
           grep -q 'GALLIUM_DRIVER="virpipe"' "$GPU_BIN" && \
           grep -q 'unset LIBGL_ALWAYS_SOFTWARE MESA_LOADER_DRIVER_OVERRIDE' "$GPU_BIN" && \
           grep -q 'LIBGL_KOPPER_DISABLE="1"' "$GPU_BIN" && \
           grep -q 'EGL_LOG_LEVEL=' "$GPU_BIN" && \
           grep -q 'GL_EXT_multisampled_render_to_texture' "$GPU_BIN" && \
           grep -q '4.1COMPAT' "$GPU_BIN" && \
           grep -q '410' "$GPU_BIN"; then
            report_pass "gpu wrapper guards verified (virpipe, 4.1COMPAT/410, LIBGL_KOPPER_DISABLE=1, EGL_LOG_LEVEL, WebGL2 MSAA fix)"
        else
            report_warn "gpu wrapper ($GPU_BIN) is missing one or more validated Mesa 26.3 / virpipe guards" \
                "Check ~/bin/gpu against docs/SM-X400/GRAPHICS_STACK.md"
        fi
    fi

    # Verify GPU app-binding registry (~/.config/gpu/apps.conf) & dmenu_run integration
    _cg_apps_conf="$DOC_XDG_CONFIG_HOME/gpu/apps.conf"
    if [ -r "$_cg_apps_conf" ]; then
        if [ -x "$GPU_BIN" ] && "$GPU_BIN" --match chromium-browser >/dev/null 2>&1; then
            report_pass "GPU app registry active ($_cg_apps_conf) — chromium-browser bound to gpu"
        else
            report_warn "GPU app registry ($_cg_apps_conf) does not match chromium-browser" \
                "Add 'chromium-browser' to $_cg_apps_conf"
        fi
    else
        report_warn "Missing standardized GPU app registry: $_cg_apps_conf" \
            "Create ~/.config/gpu/apps.conf to bind GPU-accelerated apps in dmenu_run"
    fi

    _cg_dr="$(command -v dmenu_run 2>/dev/null || true)"
    if [ "$_cg_dr" = "$DMENU_RUN_BIN" ]; then
        report_pass "dmenu_run resolves to GPU-aware decoupled launcher: $_cg_dr"
    else
        report_warn "dmenu_run resolves to ${_cg_dr:-missing} instead of $DMENU_RUN_BIN" \
            "Ensure ~/bin/dmenu_run is executable and \$HOME/bin precedes \$HOME/.local/bin in PATH"
    fi

    if [ -x "$GPU_BIN" ]; then
        _cg_dry="$(GPU_STACK_BACKEND="$_cg_backend" "$GPU_BIN" --dry-run chromium-browser 2>/dev/null || true)"
        _cg_dry_flags="$(printf '%s\n' "$_cg_dry" | sed -n 's/^CHROMIUM_USER_FLAGS=//p' | head -n 1)"
        if [ "$_cg_backend" = "virgl" ]; then
            _cg_dry_miss=""
            for _cg_req_f in --use-gl=angle --use-angle=gles-egl --ignore-gpu-blocklist --enable-gpu-rasterization --gpu-rasterization-msaa-sample-count=0 --enable-smooth-scrolling; do
                case " $_cg_dry_flags " in
                    *" $_cg_req_f "*) ;;
                    *) _cg_dry_miss="${_cg_dry_miss:+$_cg_dry_miss }$_cg_req_f" ;;
                esac
            done
            if [ -z "$_cg_dry_miss" ]; then
                report_pass "gpu --dry-run chromium-browser flags verified (ANGLE GLES-EGL + MSAA=0 + GPU raster + smooth scroll)"
            else
                report_warn "gpu --dry-run chromium-browser missing flags: $_cg_dry_miss" \
                    "Inspect '~/bin/gpu --dry-run chromium-browser'"
            fi
        fi
    fi

    # Offline hardware Vulkan probe (works even when X11 is stopped)
    if [ -n "$_cg_vk_icd" ] && command -v vulkaninfo >/dev/null 2>&1; then
        _cg_vk_sum="$(run_with_timeout 6 env -u DISPLAY \
            VK_ICD_FILENAMES="$_cg_vk_icd" VK_DRIVER_FILES="$_cg_vk_icd" \
            vulkaninfo --summary 2>/dev/null || true)"
        _cg_vk_sum_dev="$(printf '%s\n' "$_cg_vk_sum" | sed -n 's/^[[:space:]]*deviceName[[:space:]]*=[[:space:]]*//p' | head -n 1)"
        _cg_vk_sum_api="$(printf '%s\n' "$_cg_vk_sum" | sed -n 's/^[[:space:]]*apiVersion[[:space:]]*=[[:space:]]*\([0-9.]*\).*/\1/p' | head -n 1)"
        _cg_vk_sum_type="$(printf '%s\n' "$_cg_vk_sum" | sed -n 's/^[[:space:]]*deviceType[[:space:]]*=[[:space:]]*//p' | head -n 1)"
        if [ -n "$_cg_vk_sum_dev" ]; then
            case "$_cg_vk_sum_type" in
                *INTEGRATED_GPU*|*DISCRETE_GPU*|*VIRTUAL_GPU*)
                    report_pass "Vulkan hardware probe OK: $_cg_vk_sum_dev (API ${_cg_vk_sum_api:-?}, $_cg_vk_sum_type)"
                    ;;
                *)
                    report_warn "Vulkan probe resolved to non-hardware device: $_cg_vk_sum_dev ($_cg_vk_sum_type)"
                    ;;
            esac
        else
            report_fail "Vulkan runtime probe failed for ICD $_cg_vk_icd" \
                "Test manually: VK_ICD_FILENAMES=\"$_cg_vk_icd\" vulkaninfo --summary"
        fi
    fi
}

# ---------------------------------------------------------------------------
# 5. Live X11 / GPU / HiDPI Audit (only when X11 display is reachable)
# ---------------------------------------------------------------------------
check_live_graphics() {
    _clg_disp=":${DISPLAY_NUM}"
    _clg_sock="$DOC_TMPDIR/.X11-unix/X${DISPLAY_NUM}"
    _clg_env_file="$DOC_XDG_RUNTIME_DIR/dwm-gpu-${DISPLAY_NUM}.env"

    if [ "$OPT_SKIP_LIVE" -eq 1 ]; then
        report_info "Live X11/GPU checks skipped (--skip-live)"
        return 0
    fi

    if [ ! -S "$_clg_sock" ]; then
        report_info "Live X11/GLX/EGL/xrdb audit skipped (display $_clg_disp is not running; start with 'termux-dwm.sh --bg' to test live)"
        return 0
    fi

    section "4b. Live X11 & Graphics Audit (DISPLAY=$_clg_disp)"

    if command -v xdpyinfo >/dev/null 2>&1; then
        _clg_dpy="$(run_with_timeout 3 env DISPLAY="$_clg_disp" xdpyinfo 2>/dev/null || true)"
        if [ -z "$_clg_dpy" ]; then
            report_fail "X11 socket $_clg_sock exists but xdpyinfo cannot connect to $_clg_disp" \
                "Stale X11 socket or hung Termux:X11 server; run 'termux-dwm.sh --stop'"
            return 1
        fi
        X11_REACHABLE=1
        _clg_dims="$(printf '%s\n' "$_clg_dpy" | sed -n 's/^[[:space:]]*dimensions:[[:space:]]*\([0-9]*x[0-9]* pixels\).*/\1/p' | head -n 1)"
        _clg_res="$(printf '%s\n' "$_clg_dpy" | sed -n 's/^[[:space:]]*resolution:[[:space:]]*\([0-9]*x[0-9]* dots per inch\).*/\1/p' | head -n 1)"
        _clg_xdpi="$(printf '%s' "$_clg_res" | sed -n 's/^\([0-9]*\)x.*/\1/p')"
        report_pass "X11 display $_clg_disp reachable (${_clg_dims:-unknown}, ${_clg_res:-unknown DPI})"

        if [ -n "$_clg_xdpi" ] && [ -n "$EXPECTED_DPI" ]; then
            _clg_diff=$((_clg_xdpi - EXPECTED_DPI))
            [ "$_clg_diff" -lt 0 ] && _clg_diff=$((- _clg_diff))
            if [ "$_clg_diff" -gt 12 ]; then
                report_warn "Live X11 DPI ($_clg_xdpi) differs from expected HiDPI ($EXPECTED_DPI)" \
                    "Check if termux-x11 started with '-noreset -dpi $EXPECTED_DPI'"
            else
                report_pass "Live X11 server DPI matches expected scale (${_clg_xdpi} vs ${EXPECTED_DPI} DPI)"
            fi
        fi
    else
        X11_REACHABLE=1
        report_info "xdpyinfo not installed; assuming $_clg_disp is reachable via $_clg_sock"
    fi

    # Check xrdb persistence (catches X.Org Server Reset wiping Xft.dpi)
    if command -v xrdb >/dev/null 2>&1; then
        _clg_xrdb="$(run_with_timeout 3 env DISPLAY="$_clg_disp" xrdb -query 2>/dev/null || true)"
        _clg_xft_dpi="$(printf '%s\n' "$_clg_xrdb" | sed -n 's/^Xft\.dpi:[[:space:]]*\([0-9][0-9]*\).*/\1/p' | head -n 1)"
        if [ -n "$_clg_xft_dpi" ]; then
            if [ "$_clg_xft_dpi" = "$EXPECTED_DPI" ]; then
                report_pass "Live xrdb Xft.dpi persisted: $_clg_xft_dpi"
            else
                report_warn "Live xrdb Xft.dpi is $_clg_xft_dpi (expected $EXPECTED_DPI)" \
                    "Check ~/.Xresources and DWM_SCALE/DWM_DPI"
            fi
        else
            report_fail "Live xrdb has no Xft.dpi set (X.Org Server Reset may have wiped RESOURCE_MANAGER)" \
                "Ensure termux-x11 runs with '-noreset' and xrdb -merge ran after X11 startup"
        fi
    fi

    # Run live GLX, EGL/GLES, Vulkan, VirGL checks using active GPU snapshot or gpu-stack env
    _clg_live_out="$(sh -c '
        export DISPLAY="$1"
        _rt() {
            _s="$1"; shift
            if command -v timeout >/dev/null 2>&1; then
                timeout -k 1 "$_s" "$@"
            else
                "$@"
            fi
        }
        if [ -r "$2" ]; then
            . "$2"
        elif [ -x "$3" ]; then
            eval "$("$3" env)"
        fi
        # GLX (base session + gpu wrapper when backend=virgl)
        _glx_ren="" ; _glx_acc="" ; _gglx_ren="" ; _gglx_acc=""
        if command -v glxinfo >/dev/null 2>&1; then
            _g="$(_rt 5 glxinfo -B 2>/dev/null || true)"
            _glx_ren="$(printf "%s\n" "$_g" | sed -n "s/^OpenGL renderer string:[[:space:]]*//p" | head -n 1)"
            _glx_acc="$(printf "%s\n" "$_g" | sed -n "s/^[[:space:]]*Accelerated:[[:space:]]*//p" | head -n 1)"
            if [ "${GPU_STACK_BACKEND:-}" = "virgl" ] && [ -x "$4" ]; then
                _gg="$(_rt 5 "$4" glxinfo -B 2>/dev/null || true)"
                _gglx_ren="$(printf "%s\n" "$_gg" | sed -n "s/^OpenGL renderer string:[[:space:]]*//p" | head -n 1)"
                _gglx_acc="$(printf "%s\n" "$_gg" | sed -n "s/^[[:space:]]*Accelerated:[[:space:]]*//p" | head -n 1)"
            fi
        fi
        # EGL/GLES X11 (via gpu wrapper when backend=virgl)
        _egl_ren="" ; _egl_ver=""
        if command -v eglinfo >/dev/null 2>&1; then
            if [ "${GPU_STACK_BACKEND:-}" = "virgl" ] && [ -x "$4" ]; then
                _e="$(_rt 5 "$4" eglinfo -B 2>/dev/null | sed -n "/X11 platform/,/Surfaceless platform/p" || true)"
            else
                _e="$(_rt 5 eglinfo -B 2>/dev/null | sed -n "/X11 platform/,/Surfaceless platform/p" || true)"
            fi
            _egl_ren="$(printf "%s\n" "$_e" | sed -n "s/^OpenGL ES profile renderer:[[:space:]]*//p" | head -n 1)"
            _egl_ver="$(printf "%s\n" "$_e" | sed -n "s/^OpenGL ES profile version:[[:space:]]*//p" | head -n 1)"
        fi
        # Vulkan live
        _vk_dev="" ; _vk_type=""
        if command -v vulkaninfo >/dev/null 2>&1; then
            _v="$(_rt 6 vulkaninfo --summary 2>/dev/null || true)"
            _vk_dev="$(printf "%s\n" "$_v" | sed -n "s/^[[:space:]]*deviceName[[:space:]]*=[[:space:]]*//p" | head -n 1)"
            _vk_type="$(printf "%s\n" "$_v" | sed -n "s/^[[:space:]]*deviceType[[:space:]]*=[[:space:]]*//p" | head -n 1)"
        fi
        printf "%s\n%s\n%s\n%s\n%s\n%s\n%s\n%s\n%s\n%s\n" \
            "${GPU_STACK_BACKEND:-}" \
            "${GALLIUM_DRIVER:-}" \
            "$_glx_ren" \
            "$_glx_acc" \
            "$_egl_ren" \
            "$_egl_ver" \
            "$_vk_dev" \
            "$_vk_type" \
            "$_gglx_ren" \
            "$_gglx_acc"
    ' sh "$_clg_disp" "$_clg_env_file" "$GPU_STACK_BIN" "$GPU_BIN" 2>/dev/null || true)"

    _clg_be="$(printf '%s\n' "$_clg_live_out" | sed -n '1p')"
    _clg_gal="$(printf '%s\n' "$_clg_live_out" | sed -n '2p')"
    _clg_glx_ren="$(printf '%s\n' "$_clg_live_out" | sed -n '3p')"
    _clg_glx_acc="$(printf '%s\n' "$_clg_live_out" | sed -n '4p')"
    _clg_egl_ren="$(printf '%s\n' "$_clg_live_out" | sed -n '5p')"
    _clg_egl_ver="$(printf '%s\n' "$_clg_live_out" | sed -n '6p')"
    _clg_vk_dev="$(printf '%s\n' "$_clg_live_out" | sed -n '7p')"
    _clg_vk_type="$(printf '%s\n' "$_clg_live_out" | sed -n '8p')"
    _clg_gglx_ren="$(printf '%s\n' "$_clg_live_out" | sed -n '9p')"
    _clg_gglx_acc="$(printf '%s\n' "$_clg_live_out" | sed -n '10p')"

    if command -v glxinfo >/dev/null 2>&1; then
        if [ "$_clg_be" = "virgl" ]; then
            if [ -n "$_clg_glx_ren" ] && [ "${_clg_glx_acc:-no}" != "yes" ]; then
                report_pass "Live base session GLX isolated in software: $_clg_glx_ren"
            elif [ -n "$_clg_glx_ren" ]; then
                report_warn "Live base session GLX is accelerated (expected software isolation): $_clg_glx_ren"
            else
                report_fail "Live base session GLX initialization failed on $_clg_disp"
            fi
            if [ -n "$_clg_gglx_ren" ] && [ "$_clg_gglx_acc" = "yes" ]; then
                report_pass "Live gpu wrapper GLX hardware accelerated: $_clg_gglx_ren"
            else
                report_fail "Live gpu wrapper GLX failed on $_clg_disp (${_clg_gglx_ren:-none}, Accelerated: ${_clg_gglx_acc:-no})" \
                    "Run 'termux-dwm.sh --audit' to inspect gpu/VirGL details"
            fi
        elif [ -n "$_clg_glx_ren" ] && [ "$_clg_glx_acc" = "yes" ]; then
            report_pass "Live GLX hardware accelerated: $_clg_glx_ren"
        elif [ -n "$_clg_glx_ren" ]; then
            report_warn "Live GLX running in software: $_clg_glx_ren (Accelerated: ${_clg_glx_acc:-no})" \
                "Check VirGL bridge / GPU stack snapshot ($_clg_env_file)"
        else
            report_fail "Live GLX initialization failed on $_clg_disp" \
                "Run 'termux-dwm.sh --audit' to inspect GLX error details"
        fi
    fi

    if command -v eglinfo >/dev/null 2>&1; then
        if [ -n "$_clg_egl_ren" ]; then
            case "$_clg_egl_ren" in
                *llvmpipe*|*softpipe*)
                    report_warn "Live EGL/GLES X11 is software: $_clg_egl_ren (${_clg_egl_ver:-?})"
                    ;;
                *)
                    report_pass "Live EGL/GLES X11 accelerated: $_clg_egl_ren | ${_clg_egl_ver:-?}"
                    ;;
            esac
        else
            report_fail "Live EGL/GLES X11 initialization failed on $_clg_disp" \
                "Verify LIBGL_KOPPER_DISABLE=1, unset MESA_LOADER_DRIVER_OVERRIDE, and VirGL socket"
        fi
    fi

    if command -v vulkaninfo >/dev/null 2>&1; then
        if [ -n "$_clg_vk_dev" ]; then
            case "$_clg_vk_type" in
                *INTEGRATED_GPU*|*DISCRETE_GPU*|*VIRTUAL_GPU*)
                    report_pass "Live Vulkan on X11: $_clg_vk_dev ($_clg_vk_type)"
                    ;;
                *)
                    report_warn "Live Vulkan on X11 resolved to software: $_clg_vk_dev ($_clg_vk_type)"
                    ;;
            esac
        else
            report_warn "Live Vulkan enumeration returned no devices under session env"
        fi
    fi

    if [ "$_clg_be" = "virgl" ] || [ "$_clg_gal" = "virpipe" ]; then
        _clg_vsock="${GPU_VIRGL_SOCKET:-$DOC_TMPDIR/.virgl_test}"
        if [ -S "$_clg_vsock" ]; then
            report_pass "Live VirGL socket active: $_clg_vsock"
        else
            report_fail "VirGL backend active but VirGL socket missing: $_clg_vsock" \
                "Restart session via 'termux-dwm.sh --stop && termux-dwm.sh --bg'"
        fi
    fi
}

# ---------------------------------------------------------------------------
# 6. DWM Session State, Runtime Files, Session Log & PulseAudio
# ---------------------------------------------------------------------------
check_session_and_audio() {
    section "5. DWM Session State, Logs & PulseAudio"

    _csa_disp=":${DISPLAY_NUM}"
    _csa_pid_file="$DOC_XDG_RUNTIME_DIR/dwm-session-${DISPLAY_NUM}.pid"
    _csa_pgid_file="$DOC_XDG_RUNTIME_DIR/dwm-session-${DISPLAY_NUM}.pgid"
    _csa_x11_pid_file="$DOC_XDG_RUNTIME_DIR/dwm-x11-${DISPLAY_NUM}.pid"
    _csa_virgl_pid_file="$DOC_XDG_RUNTIME_DIR/dwm-virgl-${DISPLAY_NUM}.pid"
    _csa_gpu_env_file="$DOC_XDG_RUNTIME_DIR/dwm-gpu-${DISPLAY_NUM}.env"
    _csa_fifo="$DOC_XDG_RUNTIME_DIR/dwm-events-${DISPLAY_NUM}.fifo"
    _csa_x11_sock="$DOC_TMPDIR/.X11-unix/X${DISPLAY_NUM}"
    _csa_x11_lock="$DOC_TMPDIR/.X${DISPLAY_NUM}-lock"
    _csa_virgl_sock="${GPU_VIRGL_SOCKET:-$DOC_TMPDIR/.virgl_test}"
    _csa_clip_sock="$DOC_XDG_RUNTIME_DIR/termux-clip-${DISPLAY_NUM}.sock"

    # Supervisor state
    if [ -f "$_csa_pid_file" ]; then
        _csa_spid="$(read_pid_file "$_csa_pid_file")"
        if [ -n "$_csa_spid" ] && kill -0 "$_csa_spid" 2>/dev/null; then
            SESSION_ACTIVE=1
            report_pass "dwm session supervisor running (pid $_csa_spid, DISPLAY=$_csa_disp)"
        else
            report_warn "Stale supervisor PID file: $_csa_pid_file (pid ${_csa_spid:-empty} not running)" \
                "Run 'termux-dwm.sh --stop' to clean stale runtime files"
        fi
    else
        report_info "dwm session supervisor is stopped (DISPLAY=$_csa_disp)"
    fi

    if [ "$SESSION_ACTIVE" -eq 1 ]; then
        # Active session invariants
        if [ -S "$_csa_x11_sock" ]; then
            report_pass "X11 Unix socket present: $_csa_x11_sock"
        else
            report_fail "Supervisor active but X11 socket missing: $_csa_x11_sock" \
                "Check ~/.local/state/dwm/session.log or restart with 'termux-dwm.sh --stop'"
        fi

        if [ -f "$_csa_gpu_env_file" ]; then
            _csa_gperm="$(path_perm_octal "$_csa_gpu_env_file")"
            if [ -n "$_csa_gperm" ] && [ "$_csa_gperm" != "600" ]; then
                report_warn "GPU env snapshot $_csa_gpu_env_file has mode $_csa_gperm (expected 600)"
            else
                report_pass "GPU runtime env snapshot present: $_csa_gpu_env_file (mode ${_csa_gperm:-ok})"
            fi
        else
            report_warn "Active session missing GPU env snapshot: $_csa_gpu_env_file"
        fi

        if [ -f "$_csa_virgl_pid_file" ]; then
            _csa_vpid="$(read_pid_file "$_csa_virgl_pid_file")"
            if [ -n "$_csa_vpid" ] && kill -0 "$_csa_vpid" 2>/dev/null; then
                if [ -S "$_csa_virgl_sock" ]; then
                    report_pass "VirGL daemon running (pid $_csa_vpid, socket active)"
                else
                    report_fail "VirGL daemon running (pid $_csa_vpid) but socket missing: $_csa_virgl_sock"
                fi
            else
                report_fail "Stale VirGL PID file while session is active: $_csa_virgl_pid_file" \
                    "VirGL bridge crashed; inspect ~/.local/state/dwm/session.log"
            fi
        fi

        if [ -S "$_csa_clip_sock" ]; then
            report_pass "Clipboard bridge daemon active: $_csa_clip_sock"
        elif [ -x "$CLIPBOARD_BIN" ]; then
            report_warn "Session active but clipboard bridge socket missing: $_csa_clip_sock" \
                "Check ~/.local/state/dwm/session.log or run 'termux-clip status'"
        fi
    else
        # Stopped session: detect stale artifacts or orphaned processes
        _csa_stale=""
        for _csa_f in "$_csa_pgid_file" "$_csa_x11_pid_file" "$_csa_virgl_pid_file" \
                      "$_csa_gpu_env_file" "$_csa_fifo" "$_csa_x11_sock" "$_csa_x11_lock" \
                      "$_csa_virgl_sock" "$_csa_clip_sock"; do
            if [ -e "$_csa_f" ] || [ -S "$_csa_f" ] || [ -p "$_csa_f" ]; then
                _csa_stale="${_csa_stale:+$_csa_stale, }$(basename -- "$_csa_f")"
            fi
        done
        if [ -n "$_csa_stale" ]; then
            report_warn "Leftover runtime files while session is stopped: $_csa_stale" \
                "Run 'termux-dwm.sh --stop' to clean up stale sockets/locks/PIDs"
        else
            report_pass "Runtime directory clean (no stale sockets, locks, or PID files)"
        fi

        # Detect orphan dwm / virgl processes without supervisor
        if command -v pgrep >/dev/null 2>&1; then
            _csa_orphans=""
            pgrep -x dwm >/dev/null 2>&1 && _csa_orphans="${_csa_orphans:+$_csa_orphans }dwm"
            pgrep -f '^([^[:space:]]*/)?virgl_test_server' >/dev/null 2>&1 && _csa_orphans="${_csa_orphans:+$_csa_orphans }virgl_test_server_android"
            if [ -n "$_csa_orphans" ]; then
                report_warn "Orphan process(es) running without supervisor: $_csa_orphans" \
                    "Run 'termux-dwm.sh --stop' to terminate orphaned processes cleanly"
            fi
        fi
    fi

    # Inspect recent session log for known failure signatures
    _csa_log="$DOC_XDG_STATE_HOME/dwm/session.log"
    if [ -r "$_csa_log" ]; then
        _csa_log_issues=""
        grep -q 'Falling back to swrast' "$_csa_log" 2>/dev/null && \
            _csa_log_issues="${_csa_log_issues:+$_csa_log_issues; }VirGL fallback to swrast"
        grep -q 'ERROR: Termux:X11 failed' "$_csa_log" 2>/dev/null && \
            _csa_log_issues="${_csa_log_issues:+$_csa_log_issues; }Termux:X11 startup failure"
        grep -qE '0x8d56|VTEST_CLIENT_ERROR' "$_csa_log" 2>/dev/null && \
            _csa_log_issues="${_csa_log_issues:+$_csa_log_issues; }VirGL framebuffer/dispatch error (0x8d56)"
        grep -qE 'PulseAudio failed|PulseAudio started but is not responding' "$_csa_log" 2>/dev/null && \
            _csa_log_issues="${_csa_log_issues:+$_csa_log_issues; }PulseAudio startup/deadlock warning"
        grep -q 'failed to apply one or more termux-x11 preferences' "$_csa_log" 2>/dev/null && \
            _csa_log_issues="${_csa_log_issues:+$_csa_log_issues; }termux-x11-preference warning"

        if [ -n "$_csa_log_issues" ]; then
            report_warn "Last session log ($_csa_log) recorded issues: $_csa_log_issues" \
                "Inspect $_csa_log for full details"
        else
            report_pass "Last session log ($_csa_log) shows no critical GPU/X11/audio errors"
        fi
    else
        report_info "No session log found yet at $_csa_log"
    fi

    # PulseAudio health & config checks
    if command -v pulseaudio >/dev/null 2>&1; then
        _csa_prun="$DOC_XDG_RUNTIME_DIR/pulse"
        if env PULSE_RUNTIME_PATH="$_csa_prun" pulseaudio --check >/dev/null 2>&1; then
            if [ -S "$_csa_prun/native" ]; then
                if command -v pactl >/dev/null 2>&1; then
                    if run_with_timeout 2 env PULSE_RUNTIME_PATH="$_csa_prun" PULSE_SERVER="unix:$_csa_prun/native" pactl info >/dev/null 2>&1; then
                        _csa_sink="$(run_with_timeout 2 env PULSE_RUNTIME_PATH="$_csa_prun" PULSE_SERVER="unix:$_csa_prun/native" pactl get-default-sink 2>/dev/null || true)"
                        if [ "$_csa_sink" = "auto_null" ]; then
                            report_warn "PulseAudio running but default sink is 'auto_null' (no real audio output)" \
                                "Ensure 'load-module module-sles-sink' is enabled in ~/.config/pulse/default.pa"
                        else
                            report_pass "PulseAudio healthy (socket: $_csa_prun/native, sink: ${_csa_sink:-unknown})"
                        fi
                    else
                        report_fail "PulseAudio daemon is running but unresponsive (possible deadlock)" \
                            "Check ~/.config/pulse/default.pa for module-aaudio-sink; restart via 'pulseaudio --kill'"
                    fi
                else
                    report_pass "PulseAudio daemon running (socket: $_csa_prun/native; pactl unavailable)"
                fi
            else
                report_warn "PulseAudio running but socket missing: $_csa_prun/native" \
                    "Check PULSE_RUNTIME_PATH or restart PulseAudio"
            fi
        else
            report_info "PulseAudio is currently stopped (termux-dwm.sh starts it automatically)"
        fi

        # Validate ~/.config/pulse/default.pa against known Android 16 / Exynos AAudio deadlock
        _csa_pa="$DOC_XDG_CONFIG_HOME/pulse/default.pa"
        if [ -r "$_csa_pa" ]; then
            if grep -qE '^[[:space:]]*load-module[[:space:]]+module-aaudio-sink' "$_csa_pa" 2>/dev/null; then
                report_fail "PulseAudio config enables module-aaudio-sink ($_csa_pa)" \
                    "module-aaudio-sink deadlocks PulseAudio on Android 16 / Exynos; switch to module-sles-sink"
            elif grep -qE '^[[:space:]]*load-module[[:space:]]+module-sles-sink' "$_csa_pa" 2>/dev/null; then
                report_pass "PulseAudio config uses stable OpenSL ES backend (module-sles-sink)"
            else
                report_warn "PulseAudio config ($_csa_pa) does not load module-sles-sink" \
                    "Add 'load-module module-sles-sink' for reliable Android audio output"
            fi
        else
            report_warn "PulseAudio user config missing: $_csa_pa" \
                "Create ~/.config/pulse/default.pa with module-sles-sink and module-native-protocol-unix"
        fi

        _csa_pd="$DOC_XDG_CONFIG_HOME/pulse/daemon.conf"
        if [ -r "$_csa_pd" ]; then
            if grep -qE '^[[:space:]]*exit-idle-time[[:space:]]*=[[:space:]]*-1' "$_csa_pd" 2>/dev/null; then
                report_pass "PulseAudio daemon.conf keeps session alive (exit-idle-time = -1)"
            else
                report_warn "PulseAudio daemon.conf does not set exit-idle-time = -1" \
                    "PulseAudio may exit after idle timeout during long dwm sessions"
            fi
        fi
    else
        report_warn "PulseAudio not installed" "Install pulseaudio for X11/Chromium desktop audio"
    fi
}

# ---------------------------------------------------------------------------
# 7. Display, HiDPI & Configuration Files
# ---------------------------------------------------------------------------
get_x11_pref_val() {
    # Extract value for "key"="val" from cached preference list
    printf '%s\n' "$1" | sed -n "s/^\"$2\"=\"\(.*\)\"$/\1/p" | head -n 1
}

check_configs_and_display() {
    section "6. Display, HiDPI & Configuration Files"

    report_info "Expected HiDPI scaling: ${EXPECTED_SCALE}x (${EXPECTED_DPI} DPI, fullscreen=${DWM_FULLSCREEN}, ${EXPECTED_SCALE_REASON})"

    # Termux:X11 preferences check
    if command -v termux-x11-preference >/dev/null 2>&1; then
        _ccd_prefs="$(run_with_timeout 3 termux-x11-preference list 2>/dev/null || true)"
        if [ -n "$_ccd_prefs" ]; then
            _ccd_mode="$(get_x11_pref_val "$_ccd_prefs" displayResolutionMode)"
            _ccd_stretch="$(get_x11_pref_val "$_ccd_prefs" displayStretch)"
            _ccd_fs="$(get_x11_pref_val "$_ccd_prefs" fullscreen)"
            _ccd_cutout="$(get_x11_pref_val "$_ccd_prefs" hideCutout)"
            _ccd_kbd="$(get_x11_pref_val "$_ccd_prefs" showAdditionalKbd)"
            _ccd_clip="$(get_x11_pref_val "$_ccd_prefs" clipboardEnable)"

            if [ "$_ccd_mode" = "native" ] && [ "$_ccd_stretch" = "false" ]; then
                report_pass "Termux:X11 resolution mode: native (displayStretch=false, 1:1 physical pixels)"
            else
                report_warn "Termux:X11 resolution mode is '${_ccd_mode:-unknown}' (stretch=${_ccd_stretch:-unknown})" \
                    "Use displayResolutionMode:native + displayStretch:false to avoid blurry framebuffer scaling"
            fi

            if [ "$_ccd_fs" = "$DWM_FULLSCREEN" ] && [ "$_ccd_cutout" = "true" ]; then
                report_pass "Termux:X11 immersive display: fullscreen=$_ccd_fs, hideCutout=$_ccd_cutout, extraKbd=${_ccd_kbd:-?}"
            else
                report_warn "Termux:X11 fullscreen=$_ccd_fs (expected $DWM_FULLSCREEN), hideCutout=$_ccd_cutout" \
                    "termux-dwm.sh applies these on boot unless DWM_SKIP_X11_PREFS=1"
            fi

            if [ "$_ccd_clip" = "true" ]; then
                report_pass "Termux:X11 native Android clipboard bridge enabled (clipboardEnable=true)"
            else
                report_warn "Termux:X11 clipboardEnable is '${_ccd_clip:-false}' (expected true)" \
                    "Enable via 'termux-x11-preference clipboardEnable:true' for Android <-> X11 clipboard sync"
            fi
        else
            report_info "Could not read termux-x11-preference list (Termux:X11 app may not be initialized)"
        fi
    fi

    # Declarative Termux:X11 preference profiles & idempotent convergence check
    _ccd_pdir="$DOC_XDG_CONFIG_HOME/termux-x11"
    if [ -r "$_ccd_pdir/base.conf" ] && [ -d "$_ccd_pdir/profiles" ]; then
        _ccd_pcount=0
        for _ccd_pf in "$_ccd_pdir/profiles"/*.conf; do
            [ -f "$_ccd_pf" ] && _ccd_pcount=$((_ccd_pcount + 1))
        done
        if [ "$_ccd_pcount" -gt 0 ]; then
            report_pass "Termux:X11 declarative profiles present: $_ccd_pcount profile(s) in $_ccd_pdir/profiles"
        else
            report_warn "No Termux:X11 profile files found in $_ccd_pdir/profiles"
        fi

        if [ -x "$X11_PREFS_BIN" ] && command -v termux-x11-preference >/dev/null 2>&1; then
            _ccd_prof="${DWM_X11_PROFILE:-}"
            _ccd_pfile="$DOC_XDG_RUNTIME_DIR/dwm-x11-profile-${DISPLAY_NUM}"
            if [ -z "$_ccd_prof" ] && [ -r "$_ccd_pfile" ]; then
                _ccd_prof="$(read_pid_file "$_ccd_pfile")"
            fi
            [ -n "$_ccd_prof" ] || _ccd_prof="$("$X11_PREFS_BIN" default 2>/dev/null || printf 'desktop\n')"

            _ccd_drc=0
            _ccd_dout="$("$X11_PREFS_BIN" diff "$_ccd_prof" 2>/dev/null)" || _ccd_drc=$?
            case "$_ccd_drc" in
                0)
                    report_pass "Termux:X11 preferences converged with profile '$_ccd_prof' (0 drift)"
                    ;;
                1)
                    _ccd_dhead="$(printf '%s\n' "$_ccd_dout" | head -n 1)"
                    report_warn "Termux:X11 preferences drifted from profile '$_ccd_prof' ($_ccd_dhead)" \
                        "Reconcile idempotently with: termux-x11-prefs apply $_ccd_prof"
                    ;;
                *)
                    report_info "Could not verify Termux:X11 preference convergence for profile '$_ccd_prof'"
                    ;;
            esac
        fi
    else
        report_warn "Missing declarative Termux:X11 profiles directory: $_ccd_pdir" \
            "Restore ~/.config/termux-x11/base.conf and profiles/*.conf"
    fi

    # ~/.Xresources (+ platform overlay)
    _ccd_xr="$HOME/.Xresources"
    if [ -r "$_ccd_xr" ]; then
        _ccd_xr_rgba="$(sed -n 's/^[[:space:]]*Xft\.rgba[[:space:]]*:[[:space:]]*\([^[:space:]]*\).*/\1/p' "$HOME/.Xresources.platform" "$_ccd_xr" 2>/dev/null | head -n 1)"
        if [ -n "$_ccd_xr_rgba" ] && [ "$_ccd_xr_rgba" != "none" ] && [ "$HOST_PLATFORM" = "termux-android" ]; then
            report_warn "Xresources sets Xft.rgba=$_ccd_xr_rgba (may cause color fringing on rotatable tablet screens)" \
                "Set 'Xft.rgba: none' in ~/.Xresources.platform"
        else
            report_pass "~/.Xresources OK (dynamic DPI=$EXPECTED_DPI, Xft.rgba=${_ccd_xr_rgba:-default})"
        fi
    else
        report_warn "Missing ~/.Xresources" "Restore ~/.Xresources from dotfiles"
    fi

    # Fontconfig
    _ccd_fc="$DOC_XDG_CONFIG_HOME/fontconfig/fonts.conf"
    if [ -r "$_ccd_fc" ]; then
        if grep -q 'hintslight' "$_ccd_fc" 2>/dev/null; then
            if [ "$HOST_PLATFORM" = "termux-android" ]; then
                if grep -q '<const>none</const>' "$_ccd_fc" "$DOC_XDG_CONFIG_HOME/fontconfig/conf.d/90-tablet-no-subpixel.conf" 2>/dev/null; then
                    report_pass "Fontconfig HiDPI + tablet rules present: $_ccd_fc (rgba=none, hintslight)"
                else
                    report_warn "Tablet fontconfig rule missing rgba=none" "Run: ~/bin/dots-apply --force"
                fi
            else
                report_pass "Fontconfig rules present: $_ccd_fc (hintslight)"
            fi
        else
            report_warn "Fontconfig exists ($_ccd_fc) but may lack hintslight"
        fi
    else
        report_warn "Missing Fontconfig user config: $_ccd_fc"
    fi

    # GTK-3.0 settings
    _ccd_gtk="$DOC_XDG_CONFIG_HOME/gtk-3.0/settings.ini"
    if [ -r "$_ccd_gtk" ]; then
        if grep -q 'gtk-xft-antialias=1' "$_ccd_gtk" 2>/dev/null; then
            report_pass "GTK3 font/theme config present: $_ccd_gtk"
        else
            report_warn "GTK3 config ($_ccd_gtk) missing recommended gtk-xft-antialias=1"
        fi
    else
        report_warn "Missing GTK3 config: $_ccd_gtk" \
            "Create $_ccd_gtk for consistent Zathura/Thunar/GTK3 rendering"
    fi

    # Termux properties (allow-external-apps)
    if [ "$HOST_PLATFORM" = "termux-android" ]; then
        _ccd_tp="$HOME/.termux/termux.properties"
        if [ -r "$_ccd_tp" ]; then
            if grep -qE '^[[:space:]]*allow-external-apps[[:space:]]*=[[:space:]]*true' "$_ccd_tp" 2>/dev/null; then
                report_pass "Termux properties: allow-external-apps = true ($_ccd_tp)"
            else
                report_warn "allow-external-apps = true is not enabled in $_ccd_tp" \
                    "Enable it for Termux:X11 / Android intent integration and run 'termux-reload-settings'"
            fi
        else
            report_warn "Missing $_ccd_tp" "Create ~/.termux/termux.properties with 'allow-external-apps = true'"
        fi
    fi

    # Shell startup files (~/.profile & ~/.bashrc)
    if [ -r "$HOME/.profile" ] && grep -qE 'HOME/bin|dots_init_env' "$HOME/.profile" 2>/dev/null; then
        report_pass "~/.profile initializes PATH via shared env.sh"
    else
        report_warn "~/.profile does not initialize PATH"
    fi

    if [ -r "$HOME/.bashrc" ] && grep -qE 'XDG_RUNTIME_DIR|dots_init_env' "$HOME/.bashrc" 2>/dev/null; then
        report_pass "~/.bashrc initializes XDG_RUNTIME_DIR via shared env.sh"
    else
        report_warn "~/.bashrc does not initialize XDG_RUNTIME_DIR"
    fi

    # Optional .xinitrc check (for traditional Linux / proot portability)
    if [ -r "$HOME/.xinitrc" ]; then
        if sh -n "$HOME/.xinitrc" 2>/dev/null; then
            if grep -q 'gpu-stack' "$HOME/.xinitrc" 2>/dev/null; then
                report_pass "~/.xinitrc valid and integrated with gpu-stack"
            else
                report_info "~/.xinitrc present (POSIX syntax valid; optional: source 'gpu-stack env' if used on Linux/proot)"
            fi
        else
            report_warn "~/.xinitrc has shell syntax errors" "Run: sh -n ~/.xinitrc"
        fi
    fi
}

# ---------------------------------------------------------------------------
# 8. Real-World Use-Case Verification (Handlers, Archives, Thunar, Dark Theme)
# ---------------------------------------------------------------------------
find_desktop_file() {
    _fdf_id="$1"
    for _fdf_dir in "$DOC_XDG_DATA_HOME/applications" "$SYS_PREFIX/share/applications" /usr/local/share/applications /usr/share/applications; do
        if [ -r "$_fdf_dir/$_fdf_id" ]; then
            printf '%s\n' "$_fdf_dir/$_fdf_id"
            return 0
        fi
    done
    return 1
}

verify_mime_use_case() {
    _vmu_label="$1"
    _vmu_target="$2"
    _vmu_exp_mime="$3"
    _vmu_exp_desktop="$4"
    _vmu_exp_bin="$5"

    if [ -x "$XDG_OPEN_BIN" ]; then
        _vmu_out="$("$XDG_OPEN_BIN" --x11 --resolve "$_vmu_target" 2>/dev/null || true)"
        _vmu_mime="$(printf '%s\n' "$_vmu_out" | sed -n 's/^MIME=//p' | head -n 1)"
        _vmu_desk="$(printf '%s\n' "$_vmu_out" | sed -n 's/^HANDLER=//p' | head -n 1)"
    else
        _vmu_mime="$_vmu_exp_mime"
        _vmu_desk="$(XDG_DATA_DIRS="${SYS_PREFIX}/share:/usr/share" gio mime "$_vmu_exp_mime" 2>/dev/null | sed -n 's/^Default application for.*:[[:space:]]*//p' | head -n 1)"
    fi

    if [ -z "$_vmu_desk" ] || [ "$_vmu_desk" = "none" ]; then
        report_fail "Use case [$_vmu_label]: no handler registered for ${_vmu_mime:-$_vmu_exp_mime}" \
            "Configure ~/.config/mimeapps.list and run 'update-desktop-database ~/.local/share/applications'"
        return 1
    fi

    _vmu_dpath="$(find_desktop_file "$_vmu_desk" 2>/dev/null || true)"
    if [ -z "$_vmu_dpath" ]; then
        report_fail "Use case [$_vmu_label]: handler '$_vmu_desk' (.desktop file not found)" \
            "Verify ~/.local/share/applications and $SYS_PREFIX/share/applications"
        return 1
    fi

    if [ -n "$_vmu_exp_bin" ] && ! command -v "$_vmu_exp_bin" >/dev/null 2>&1; then
        report_fail "Use case [$_vmu_label]: handler '$_vmu_desk' resolved, but binary '$_vmu_exp_bin' is missing" \
            "Install $_vmu_exp_bin"
        return 1
    fi

    if [ -n "$_vmu_exp_desktop" ] && [ "$_vmu_desk" != "$_vmu_exp_desktop" ]; then
        report_warn "Use case [$_vmu_label]: $_vmu_mime -> $_vmu_desk (expected $_vmu_exp_desktop)" \
            "Update ~/.config/mimeapps.list if $_vmu_exp_desktop is preferred"
        return 0
    fi

    report_pass "Use case [$_vmu_label]: $_vmu_mime -> $_vmu_desk ($_vmu_exp_bin OK)"
    return 0
}

verify_theme_exists() {
    _vte_kind="$1"   # themes | icons
    _vte_name="$2"
    for _vte_base in "$HOME/.$_vte_kind" "$DOC_XDG_DATA_HOME/$_vte_kind" "$SYS_PREFIX/share/$_vte_kind" "/usr/share/$_vte_kind"; do
        if [ -d "$_vte_base/$_vte_name" ]; then
            printf '%s\n' "$_vte_base/$_vte_name"
            return 0
        fi
    done
    return 1
}

check_real_use_cases() {
    section "7. Real-World Use Cases (Handlers, Archives, Thunar & Dark Theme)"

    # 7.1 Verify xdg-open wrapper precedence (must override Termux's termux-open symlink)
    _cru_xo="$(command -v xdg-open 2>/dev/null || true)"
    if [ "$_cru_xo" = "$XDG_OPEN_BIN" ]; then
        report_pass "xdg-open resolves to context-aware X11/Android wrapper: $_cru_xo"
    elif [ -L "$_cru_xo" ]; then
        report_fail "xdg-open resolves to $_cru_xo (symlink to termux-open; breaks X11 URL/file opening)" \
            "Ensure ~/bin/xdg-open is executable and \$HOME/bin precedes \$PREFIX/bin in PATH"
    else
        report_warn "xdg-open resolves to ${_cru_xo:-missing} (expected $XDG_OPEN_BIN)"
    fi

    # 7.2 Create isolated 0700 sandbox via mktemp (cleaned on EXIT/INT/TERM)
    if command -v dots_mktemp_dir >/dev/null 2>&1; then
        DOC_WORK_DIR="$(dots_mktemp_dir "termux-doctor" "$DOC_TMPDIR")"
    else
        DOC_WORK_DIR="$(mktemp -d "${DOC_TMPDIR%/}/termux-doctor.XXXXXX")"
    fi
    chmod 700 "$DOC_WORK_DIR" 2>/dev/null || :
    _cru_tmp="$DOC_WORK_DIR/uc"
    mkdir -p "$_cru_tmp/dir" "$_cru_tmp/extract_zip" "$_cru_tmp/extract_tar" "$_cru_tmp/extract_7z"

    # Real magic-header files
    printf '%%PDF-1.4\n1 0 obj<<>>endobj\ntrailer<<>>\n%%%%EOF\n' >"$_cru_tmp/sample.pdf"
    printf 'hello termux doctor\n' >"$_cru_tmp/sample.txt"
    printf '\211PNG\r\n\032\n\000\000\000\rIHDR\000\000\000\001\000\000\000\001\010\002\000\000\000\220wS\336' >"$_cru_tmp/sample.png"

    # Real URL, PDF, Dir, Text, Image, Video MIME handler verification
    verify_mime_use_case "Open HTTPS URL" "https://example.com" "x-scheme-handler/https" "chromium.desktop" "chromium-browser"
    verify_mime_use_case "Open PDF" "$_cru_tmp/sample.pdf" "application/pdf" "org.pwmt.zathura-pdf-mupdf.desktop" "zathura"
    verify_mime_use_case "Open Directory" "$_cru_tmp/dir" "inode/directory" "thunar.desktop" "thunar"
    verify_mime_use_case "Open Text/Code" "$_cru_tmp/sample.txt" "text/plain" "st-nvim.desktop" "st"
    verify_mime_use_case "Open Image" "$_cru_tmp/sample.png" "image/png" "org.xfce.ristretto.desktop" "ristretto"

    # Video MIME check (scheme/type directly via gio)
    _cru_vid=""
    if command -v gio >/dev/null 2>&1; then
        _cru_vid="$(XDG_DATA_DIRS="${SYS_PREFIX}/share:/usr/share" gio mime video/mp4 2>/dev/null | sed -n 's/^Default application for.*:[[:space:]]*//p' | head -n 1)"
    fi
    if [ "$_cru_vid" = "mpv.desktop" ] && find_desktop_file "mpv.desktop" >/dev/null 2>&1 && command -v mpv >/dev/null 2>&1; then
        report_pass "Use case [Play Video/Audio]: video/mp4 -> mpv.desktop (mpv OK)"
    else
        report_warn "Use case [Play Video/Audio]: video/mp4 -> ${_cru_vid:-none} (mpv: $(command -v mpv 2>/dev/null || printf missing))" \
            "Install mpv and configure ~/.local/share/applications/mpv.desktop + ~/.config/mimeapps.list"
    fi

    # 7.3 Real Archive Compression & Extraction Roundtrips (ZIP, TAR.GZ, 7Z) + FileRoller MIME
    _cru_arch_ok=""
    _cru_arch_fail=""

    if command -v zip >/dev/null 2>&1 && command -v unzip >/dev/null 2>&1; then
        if (cd "$_cru_tmp" && zip -q sample.zip sample.txt) && \
           unzip -qq "$_cru_tmp/sample.zip" -d "$_cru_tmp/extract_zip" && \
           cmp -s "$_cru_tmp/sample.txt" "$_cru_tmp/extract_zip/sample.txt"; then
            _cru_arch_ok="${_cru_arch_ok:+$_cru_arch_ok, }zip"
            verify_mime_use_case "Open Archive (.zip)" "$_cru_tmp/sample.zip" "application/zip" "org.gnome.FileRoller.desktop" "file-roller"
        else
            _cru_arch_fail="${_cru_arch_fail:+$_cru_arch_fail, }zip"
        fi
    else
        _cru_arch_fail="${_cru_arch_fail:+$_cru_arch_fail, }zip(missing)"
    fi

    if command -v tar >/dev/null 2>&1; then
        if tar -czf "$_cru_tmp/sample.tar.gz" -C "$_cru_tmp" sample.txt 2>/dev/null && \
           tar -xzf "$_cru_tmp/sample.tar.gz" -C "$_cru_tmp/extract_tar" 2>/dev/null && \
           cmp -s "$_cru_tmp/sample.txt" "$_cru_tmp/extract_tar/sample.txt"; then
            _cru_arch_ok="${_cru_arch_ok:+$_cru_arch_ok, }tar.gz"
        else
            _cru_arch_fail="${_cru_arch_fail:+$_cru_arch_fail, }tar.gz"
        fi
    fi

    if command -v 7z >/dev/null 2>&1; then
        if 7z a -bd -bso0 -bsp0 "$_cru_tmp/sample.7z" "$_cru_tmp/sample.txt" >/dev/null 2>&1 && \
           7z x -bd -bso0 -bsp0 -o"$_cru_tmp/extract_7z" "$_cru_tmp/sample.7z" >/dev/null 2>&1 && \
           cmp -s "$_cru_tmp/sample.txt" "$_cru_tmp/extract_7z/sample.txt"; then
            _cru_arch_ok="${_cru_arch_ok:+$_cru_arch_ok, }7z"
        else
            _cru_arch_fail="${_cru_arch_fail:+$_cru_arch_fail, }7z"
        fi
    else
        _cru_arch_fail="${_cru_arch_fail:+$_cru_arch_fail, }7z(missing)"
    fi

    if [ -n "$_cru_arch_fail" ]; then
        report_warn "Use case [Archive Roundtrip]: passed=[${_cru_arch_ok:-none}] failed=[$_cru_arch_fail]" \
            "Ensure zip, unzip, tar, 7zip, unrar are installed"
    else
        report_pass "Use case [Archive Roundtrip]: compress + extract + byte-verify OK ($_cru_arch_ok)"
    fi

    rm -rf "$_cru_tmp"

    # 7.4 Thunar polish checks (archive plugin, thumbnails, gvfs, custom actions, xfce helpers)
    if [ -x "$SYS_PREFIX/libexec/thunar-archive-plugin/org.gnome.FileRoller.tap" ] && command -v file-roller >/dev/null 2>&1; then
        report_pass "Thunar Archive Plugin ready (org.gnome.FileRoller.tap + file-roller)"
    else
        report_warn "Thunar Archive Plugin or file-roller missing" \
            "Install thunar-archive-plugin and file-roller for right-click Extract/Compress in Thunar"
    fi

    if [ -f "$SYS_PREFIX/lib/tumbler-1/plugins/tumbler-poppler-thumbnailer.so" ]; then
        report_pass "Thunar thumbnails ready (tumbler + PDF/image thumbnailers)"
    else
        report_warn "Tumbler thumbnail plugins missing" "Install tumbler for image and PDF thumbnails in Thunar"
    fi

    if command -v dpkg-query >/dev/null 2>&1 && is_pkg_installed gvfs; then
        report_pass "GVFS installed (trash://, bookmarks, virtual filesystems in Thunar)"
    else
        report_warn "GVFS not installed" "Install gvfs for Trash and virtual locations in Thunar"
    fi

    if [ -r "$DOC_XDG_CONFIG_HOME/Thunar/uca.xml" ] && grep -q 'st -e' "$DOC_XDG_CONFIG_HOME/Thunar/uca.xml" 2>/dev/null; then
        report_pass "Thunar custom actions configured (Open Terminal Here / Neovim / Copy Path)"
    else
        report_warn "Thunar custom actions (~/.config/Thunar/uca.xml) still default or missing" \
            "Configure uca.xml to launch st/nvim/termux-clip cleanly"
    fi

    if [ -r "$DOC_XDG_CONFIG_HOME/xfce4/helpers.rc" ]; then
        report_pass "XFCE helpers configured ($DOC_XDG_CONFIG_HOME/xfce4/helpers.rc)"
    else
        report_warn "XFCE helpers.rc missing" "Create ~/.config/xfce4/helpers.rc for exo-open compatibility"
    fi

    # 7.5 Global Dark Theme Verification (real on-disk theme & icon presence + cross-toolkit alignment)
    _cru_gtk3="$DOC_XDG_CONFIG_HOME/gtk-3.0/settings.ini"
    if [ -r "$_cru_gtk3" ]; then
        _cru_theme="$(sed -n 's/^[[:space:]]*gtk-theme-name[[:space:]]*=[[:space:]]*//p' "$_cru_gtk3" | head -n 1)"
        _cru_icon="$(sed -n 's/^[[:space:]]*gtk-icon-theme-name[[:space:]]*=[[:space:]]*//p' "$_cru_gtk3" | head -n 1)"
        _cru_dark="$(sed -n 's/^[[:space:]]*gtk-application-prefer-dark-theme[[:space:]]*=[[:space:]]*//p' "$_cru_gtk3" | head -n 1)"

        if [ -n "$_cru_theme" ] && _cru_tpath="$(verify_theme_exists themes "$_cru_theme")"; then
            if [ "$_cru_dark" = "1" ] || [ "$_cru_dark" = "true" ]; then
                report_pass "Global dark GTK theme verified on disk: $_cru_theme ($_cru_tpath, prefer-dark=$_cru_dark)"
            else
                report_warn "GTK theme '$_cru_theme' exists, but gtk-application-prefer-dark-theme is not enabled"
            fi
        else
            report_fail "Configured GTK theme '${_cru_theme:-unset}' not found on disk" \
                "Install gnome-themes-extra (Adwaita-dark) and set gtk-theme-name=Adwaita-dark"
        fi

        if [ -n "$_cru_icon" ] && _cru_ipath="$(verify_theme_exists icons "$_cru_icon")"; then
            if [ -r "$_cru_ipath/index.theme" ]; then
                report_pass "Global dark icon theme verified on disk: $_cru_icon ($_cru_ipath)"
            else
                report_warn "Icon theme directory $_cru_ipath is missing index.theme"
            fi
        else
            report_fail "Configured icon theme '${_cru_icon:-unset}' not found on disk" \
                "Install papirus-icon-theme and set gtk-icon-theme-name=Papirus-Dark"
        fi
    fi

    _cru_dark_gaps=""
    [ -r "$DOC_XDG_CONFIG_HOME/gtk-4.0/settings.ini" ] || _cru_dark_gaps="${_cru_dark_gaps:+$_cru_dark_gaps, }gtk-4.0"
    [ -r "$HOME/.gtkrc-2.0" ] || _cru_dark_gaps="${_cru_dark_gaps:+$_cru_dark_gaps, }gtk-2.0"
    grep -q 'recolor.*"true"' "$DOC_XDG_CONFIG_HOME/zathura/zathurarc" 2>/dev/null || _cru_dark_gaps="${_cru_dark_gaps:+$_cru_dark_gaps, }zathura"
    grep -q 'background.*=.*"dark"' "$DOC_XDG_CONFIG_HOME/nvim/init.lua" 2>/dev/null || _cru_dark_gaps="${_cru_dark_gaps:+$_cru_dark_gaps, }nvim"
    grep -q -- '--force-dark-mode' "$DWM_SCRIPT_BIN" 2>/dev/null || _cru_dark_gaps="${_cru_dark_gaps:+$_cru_dark_gaps, }chromium"
    if [ -n "$_cru_dark_gaps" ]; then
        report_warn "Global dark theme missing alignment in: $_cru_dark_gaps"
    else
        report_pass "Global dark theme aligned across GTK2, GTK3, GTK4, Zathura, Neovim & Chromium"
    fi

    # 7.6 Clipboard Bridge Real Use Case (non-destructive roundtrip inside 0700 sandbox)
    _cru_cb_bin="$CLIP_BIN"
    [ -x "$_cru_cb_bin" ] || _cru_cb_bin="$CLIPBOARD_BIN"
    if [ -x "$_cru_cb_bin" ]; then
        _cru_saved_file="$DOC_WORK_DIR/saved-clip"
        (umask 077 && "$_cru_cb_bin" paste >"$_cru_saved_file" 2>/dev/null || :)
        _cru_probe="termux-doctor-probe-$$"
        if "$_cru_cb_bin" copy --no-osc52 "$_cru_probe" >/dev/null 2>&1; then
            _cru_got="$("$_cru_cb_bin" paste 2>/dev/null || true)"
            if [ "$_cru_got" = "$_cru_probe" ]; then
                report_pass "Use case [Clipboard Bridge]: copy/paste roundtrip OK via $(basename -- "$_cru_cb_bin")"
            else
                report_fail "Use case [Clipboard Bridge]: roundtrip mismatch" "Run 'clip status' to inspect"
            fi
        else
            report_fail "Use case [Clipboard Bridge]: copy command failed"
        fi
        # Restore user's previous clipboard contents byte-for-byte
        if [ -s "$_cru_saved_file" ]; then
            "$_cru_cb_bin" copy --no-osc52 <"$_cru_saved_file" >/dev/null 2>&1 || :
        else
            "$_cru_cb_bin" clear >/dev/null 2>&1 || :
        fi
        rm -f "$_cru_saved_file"

        _cru_cb_wire=""
        grep -qE 'clip|termux-clip' "$DOC_XDG_CONFIG_HOME/nvim/init.lua" 2>/dev/null || _cru_cb_wire="${_cru_cb_wire:+$_cru_cb_wire, }nvim"
        grep -qE 'clip|termux-clip' "$HOME/.tmux.conf" 2>/dev/null || _cru_cb_wire="${_cru_cb_wire:+$_cru_cb_wire, }tmux"
        if [ -n "$_cru_cb_wire" ]; then
            report_warn "Clipboard bridge not wired into: $_cru_cb_wire"
        else
            report_pass "Clipboard bridge wired into Neovim (unnamedplus) and tmux"
        fi
    fi
}

# ---------------------------------------------------------------------------
# Summary & Main
# ---------------------------------------------------------------------------
print_summary() {
    printf '\n%s=== Summary ===%s\n' "$C_BOLD" "$C_RESET"
    printf 'Results: %s%d PASS%s | %s%d INFO%s | %s%d WARN%s | %s%d FAIL%s\n' \
        "$C_GREEN" "$CNT_PASS" "$C_RESET" \
        "$C_CYAN" "$CNT_INFO" "$C_RESET" \
        "$C_YELLOW" "$CNT_WARN" "$C_RESET" \
        "$C_RED" "$CNT_FAIL" "$C_RESET"

    if [ "$CNT_FAIL" -gt 0 ]; then
        printf 'Status:  %sISSUES DETECTED%s (resolve [FAIL] items above)\n' "$C_RED" "$C_RESET"
    elif [ "$CNT_WARN" -gt 0 ]; then
        printf 'Status:  %sHEALTHY WITH WARNINGS%s (review [WARN] items above)\n' "$C_YELLOW" "$C_RESET"
    else
        printf 'Status:  %sHEALTHY%s\n' "$C_GREEN" "$C_RESET"
    fi
}

main() {
    while [ $# -gt 0 ]; do
        case "$1" in
            -d|--display)
                [ $# -ge 2 ] || { printf '%s: --display requires a number\n' "$SCRIPT_NAME" >&2; exit 2; }
                case "$2" in
                    *[!0-9]*|"")
                        printf '%s: invalid display number: %s\n' "$SCRIPT_NAME" "$2" >&2
                        exit 2
                        ;;
                esac
                DISPLAY_NUM="$2"
                shift 2
                ;;
            -q|--quiet)
                OPT_QUIET=1
                shift
                ;;
            --skip-live)
                OPT_SKIP_LIVE=1
                shift
                ;;
            --strict)
                OPT_STRICT=1
                shift
                ;;
            --no-color)
                OPT_NO_COLOR=1
                shift
                ;;
            -h|--help)
                usage
                exit 0
                ;;
            *)
                printf '%s: unknown option: %s (use --help)\n' "$SCRIPT_NAME" "$1" >&2
                exit 2
                ;;
        esac
    done

    init_colors

    if [ "$OPT_QUIET" -eq 0 ]; then
        printf '%sTermux + dwm Environment Doctor%s (%s)\n' "$C_BOLD" "$C_RESET" "$(date '+%Y-%m-%d %H:%M:%S')"
    fi

    # Pre-detect Android LCD density so HiDPI expectations are ready for live + config checks
    if [ -e /system/bin/getprop ] || [ -n "${TERMUX_VERSION:-}" ]; then
        ANDROID_LCD="$(get_prop ro.sf.lcd_density)"
    fi
    resolve_expected_scaling

    check_environment
    check_resources
    check_binaries_and_packages
    check_graphics_stack
    check_live_graphics
    check_session_and_audio
    check_configs_and_display
    check_real_use_cases
    print_summary

    if [ "$CNT_FAIL" -gt 0 ]; then
        exit 1
    fi
    if [ "$OPT_STRICT" -eq 1 ] && [ "$CNT_WARN" -gt 0 ]; then
        exit 1
    fi
    exit 0
}

main "$@"
