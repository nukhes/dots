#!/bin/sh
# termux-dwm.sh: POSIX managed X11 + D-Bus + PulseAudio + GPU stack + dwm
# session supervisor for Termux:X11.
#
# Requires only POSIX sh utilities plus termux-x11 and dwm.
# GPU probing, backend selection, and auditing are delegated to ~/bin/gpu-stack.

set -u

# ---------------------------------------------------------------------------
# Paths & XDG session environment (no hardcoded user/device assumptions)
# ---------------------------------------------------------------------------
if [ -n "${PREFIX:-}" ] && [ -d "$PREFIX" ]; then
    SYS_PREFIX="$PREFIX"
elif [ -d /data/data/com.termux/files/usr ]; then
    SYS_PREFIX="/data/data/com.termux/files/usr"
else
    SYS_PREFIX="/usr"
fi

SCRIPT_NAME="$(basename -- "$0")"
SCRIPT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
SCRIPT_PATH="$SCRIPT_DIR/$SCRIPT_NAME"
GPU_STACK_BIN="${GPU_STACK_BIN:-$SCRIPT_DIR/gpu-stack}"
X11_PREFS_BIN="${X11_PREFS_BIN:-$SCRIPT_DIR/termux-x11-prefs}"

case ":$PATH:" in
    *":$HOME/bin:"*) ;;
    *) PATH="$HOME/bin:$PATH" ;;
esac
case ":$PATH:" in
    *":$HOME/.local/bin:"*) ;;
    *) PATH="$HOME/.local/bin:$PATH" ;;
esac
export PATH

if [ -n "${TMPDIR:-}" ] && [ -d "$TMPDIR" ]; then
    :
elif [ -d "$SYS_PREFIX/tmp" ]; then
    TMPDIR="$SYS_PREFIX/tmp"
else
    TMPDIR="/tmp"
fi
export TMPDIR
export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-$TMPDIR}"
export XDG_CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"
export XDG_CACHE_HOME="${XDG_CACHE_HOME:-$HOME/.cache}"
export XDG_DATA_HOME="${XDG_DATA_HOME:-$HOME/.local/share}"
export XDG_STATE_HOME="${XDG_STATE_HOME:-$HOME/.local/state}"

export XDG_SESSION_TYPE="x11"
export XDG_CURRENT_DESKTOP="dwm"
export DESKTOP_SESSION="dwm"
case ":${XDG_DATA_DIRS:-}:" in
    *":${SYS_PREFIX}/share:"*) ;;
    "::") export XDG_DATA_DIRS="${SYS_PREFIX}/share:/usr/local/share:/usr/share" ;;
    *)    export XDG_DATA_DIRS="${SYS_PREFIX}/share:${XDG_DATA_DIRS}" ;;
esac

if [ -z "${BROWSER:-}" ]; then
    if command -v chromium-browser >/dev/null 2>&1; then
        BROWSER="chromium-browser"
    else
        BROWSER="chromium"
    fi
fi
export BROWSER
export TERMINAL="${TERMINAL:-st}"
export EDITOR="${EDITOR:-nvim}"
export VISUAL="${VISUAL:-nvim}"

export LANG="${LANG:-en_US.UTF-8}"
export LC_CTYPE="${LC_CTYPE:-en_US.UTF-8}"

# Global dark theme & toolkit/tiling WM compatibility
DWM_DARK_THEME="${DWM_DARK_THEME:-true}"
export GDK_BACKEND="x11"
export QT_QPA_PLATFORM="xcb"
export SDL_VIDEODRIVER="x11"
export CLUTTER_BACKEND="x11"
export MOZ_ENABLE_WAYLAND="0"
export _JAVA_AWT_WM_NONREPARENTING="1"
export NO_AT_BRIDGE="${NO_AT_BRIDGE:-1}"
export FREETYPE_PROPERTIES="${FREETYPE_PROPERTIES:-truetype:interpreter-version=40}"
if [ "$DWM_DARK_THEME" = "true" ]; then
    export GTK_THEME="${GTK_THEME:-Adwaita-dark}"
    export QT_STYLE_OVERRIDE="${QT_STYLE_OVERRIDE:-Fusion}"
    export COLORFGBG="${COLORFGBG:-15;0}"
fi

# Display fullscreen & native-resolution HiDPI scaling (resolved in resolve_display_scaling)
DWM_FULLSCREEN_EXPLICIT=0
if [ "${DWM_FULLSCREEN+set}" = "set" ]; then
    DWM_FULLSCREEN_EXPLICIT=1
fi
DWM_FULLSCREEN="${DWM_FULLSCREEN:-true}"
DWM_X11_PROFILE="${DWM_X11_PROFILE:-}"
DWM_SCALE="${DWM_SCALE:-auto}"
DWM_DPI="${DWM_DPI:-}"
DWM_ST_FONT="${DWM_ST_FONT:-monospace:size=10:antialias=true:autohint=false}"
DWM_EXIT_ON_APP_CLOSE="${DWM_EXIT_ON_APP_CLOSE:-true}"
DWM_START_KEYRING="${DWM_START_KEYRING:-true}"
export DWM_ST_FONT

DISPLAY_SCALE="${DWM_EFFECTIVE_SCALE:-1}"
X11_DPI="${DWM_EFFECTIVE_DPI:-96}"
DISPLAY_SCALE_REASON=""

DISPLAY_NUM="${DWM_DISPLAY:-0}"
export DISPLAY=":${DISPLAY_NUM}"

SOCKET_DIR="$TMPDIR/.X11-unix"
SOCKET_FILE="$SOCKET_DIR/X${DISPLAY_NUM}"
LOCK_FILE="$TMPDIR/.X${DISPLAY_NUM}-lock"
LOG_DIR="$XDG_STATE_HOME/dwm"
LOG_FILE="$LOG_DIR/session.log"
PID_FILE="$XDG_RUNTIME_DIR/dwm-session-${DISPLAY_NUM}.pid"
PGID_FILE="$XDG_RUNTIME_DIR/dwm-session-${DISPLAY_NUM}.pgid"
X11_PID_FILE="$XDG_RUNTIME_DIR/dwm-x11-${DISPLAY_NUM}.pid"
LOGCAT_PID_FILE="$XDG_RUNTIME_DIR/dwm-logcat-${DISPLAY_NUM}.pid"
VIRGL_PID_FILE="$XDG_RUNTIME_DIR/dwm-virgl-${DISPLAY_NUM}.pid"
GPU_ENV_FILE="$XDG_RUNTIME_DIR/dwm-gpu-${DISPLAY_NUM}.env"
X11_PROFILE_FILE="$XDG_RUNTIME_DIR/dwm-x11-profile-${DISPLAY_NUM}"
EVENT_FIFO="$XDG_RUNTIME_DIR/dwm-events-${DISPLAY_NUM}.fifo"
APP_LOG_FIFO="$XDG_RUNTIME_DIR/dwm-x11log-${DISPLAY_NUM}.fifo"
VIRGL_SOCKET="${GPU_VIRGL_SOCKET:-$TMPDIR/.virgl_test}"
SLSTATUS_BIN="${SLSTATUS_BIN:-$HOME/.local/bin/slstatus}"
CLIPBOARD_BIN="${CLIPBOARD_BIN:-$SCRIPT_DIR/termux-clip}"
CLIP_SOCKET="$XDG_RUNTIME_DIR/termux-clip-${DISPLAY_NUM}.sock"

# Runtime state (supervisor process)
X11_WATCHER_PID=""
APP_WATCHER_PID=""
LOGCAT_PID=""
SESSION_WATCHER_PID=""
X11_PID=""
SESSION_PID=""
VIRGL_PID=""
STARTED_PULSE=0
CLEANED_UP=0

# ---------------------------------------------------------------------------
# Logging & process helpers (strictly POSIX)
# ---------------------------------------------------------------------------
log() {
    printf '[%s] %s\n' "$(date '+%H:%M:%S')" "$1" >>"$LOG_FILE"
}

die() {
    printf '%s: %s\n' "$SCRIPT_NAME" "$1" >&2
    exit 1
}

sh_quote() {
    printf "'"
    printf '%s' "$1" | sed "s/'/'\\\\''/g"
    printf "'"
}

run_with_timeout() {
    _rwt_sec="$1"
    shift
    if command -v timeout >/dev/null 2>&1; then
        timeout -k 1 "$_rwt_sec" "$@"
    else
        "$@"
    fi
}

usage() {
    cat <<EOF
Usage: $SCRIPT_NAME [OPTION]

Start a managed POSIX X11 + D-Bus + PulseAudio + GPU stack + status bar + dwm
session on Termux:X11.

Options:
  -b, --bg            Launch the managed session detached in the background
  -p, --profile NAME  Apply Termux:X11 input profile (desktop, touch, touch-direct, kbd, stylus)
      --apply-prefs   Idempotently apply the selected Termux:X11 profile without restarting dwm
      --profiles      List available Termux:X11 input profiles
  -k, --stop          Gracefully stop an active dwm / Termux:X11 session
  -s, --status        Show current session, audio, preferences, and GPU stack status
  -a, --audit         Run a live graphics stack audit against the active display
  -h, --help          Show this help message

Environment overrides:
  DWM_DISPLAY            X11 display number (default: 0)
  DWM_X11_PROFILE        Termux:X11 preference profile (default: ~/.config/termux-x11/default-profile or desktop)
  DWM_FULLSCREEN         true | false for Termux:X11 immersive fullscreen (overrides profile)
  DWM_SCALE              auto | scale factor e.g. 1.5, 1.75, 2 (default: auto)
  DWM_DPI                Explicit X11/Xft DPI override (e.g. 144, 168, 192; overrides DWM_SCALE)
  DWM_ST_FONT            Font spec for ~/bin/st wrapper (default: monospace:size=10:antialias=true:autohint=false)
  DWM_GPU_MODE           auto | native | turnip | zink | virgl | swrast (default: auto)
  DWM_VIRGL_BACKEND      auto | native | angle-vulkan | angle-gl (default: auto)
  DWM_VK_ICD             Explicit Vulkan ICD JSON manifest override
  DWM_SKIP_X11_PREFS     Set to 1 to skip applying termux-x11 preferences
  DWM_EXIT_ON_APP_CLOSE  true | false to end session when Termux:X11 app closes (default: true)
  DWM_START_KEYRING      true | false to pre-start gnome-keyring secrets daemon (default: true)
  NO_AT_BRIDGE           1 | 0 to disable GTK/Chromium AT-SPI accessibility bus (default: 1)
  CHROMIUM_USER_FLAGS    Override automatic Chromium GPU/scale flags
  SLSTATUS_BIN           Status bar executable (default: \$HOME/.local/bin/slstatus or slstatus in PATH)
  CLIPBOARD_BIN          Clipboard bridge executable (default: \$HOME/bin/termux-clip)
  X11_PREFS_BIN          Preference reconciler executable (default: \$HOME/bin/termux-x11-prefs)
  TERMUX_CLIP_SYNC_PRIMARY
                         1 | 0 to mirror X11 PRIMARY <-> CLIPBOARD (default: 1)
EOF
}

read_pid_file() {
    if [ -r "$1" ]; then
        IFS= read -r _rpf_val <"$1" || _rpf_val=""
        printf '%s\n' "$_rpf_val"
    fi
}

wait_pid_exit() {
    _wpe_pid="$1"
    _wpe_max="${2:-30}"
    _wpe_i=0
    while [ "$_wpe_i" -lt "$_wpe_max" ]; do
        kill -0 "$_wpe_pid" 2>/dev/null || return 0
        sleep 0.1
        _wpe_i=$((_wpe_i + 1))
    done
    return 1
}

wait_pgid_exit() {
    _wpge_pgid="$1"
    _wpge_max="${2:-30}"
    _wpge_i=0
    while [ "$_wpge_i" -lt "$_wpge_max" ]; do
        kill -0 "-$_wpge_pgid" 2>/dev/null || return 0
        sleep 0.1
        _wpge_i=$((_wpge_i + 1))
    done
    return 1
}

terminate_pid() {
    _tp_pid="$1"
    _tp_grace="${2:-20}"
    [ -n "$_tp_pid" ] || return 0
    kill -0 "$_tp_pid" 2>/dev/null || return 0
    kill -TERM "$_tp_pid" 2>/dev/null || :
    if ! wait_pid_exit "$_tp_pid" "$_tp_grace"; then
        kill -KILL "$_tp_pid" 2>/dev/null || :
        wait_pid_exit "$_tp_pid" 5 || :
    fi
}

terminate_pgid() {
    _tpg_pgid="$1"
    _tpg_grace="${2:-30}"
    [ -n "$_tpg_pgid" ] || return 0
    kill -0 "-$_tpg_pgid" 2>/dev/null || return 0
    kill -TERM "-$_tpg_pgid" 2>/dev/null || :
    if ! wait_pgid_exit "$_tpg_pgid" "$_tpg_grace"; then
        kill -KILL "-$_tpg_pgid" 2>/dev/null || :
        wait_pgid_exit "$_tpg_pgid" 5 || :
    fi
}

stop_termux_x11_app() {
    if command -v am >/dev/null 2>&1; then
        am broadcast -a com.termux.x11.ACTION_STOP -p com.termux.x11 >/dev/null 2>&1 || :
    fi
}

# ---------------------------------------------------------------------------
# Native-resolution HiDPI scaling (no framebuffer downscaling / zero blur)
# ---------------------------------------------------------------------------
resolve_display_scaling() {
    _rds_dpi=""
    _rds_scale=""
    _rds_reason=""

    if [ -n "${DWM_DPI:-}" ]; then
        case "$DWM_DPI" in
            *[!0-9]*|"")
                log "Warning: ignoring invalid DWM_DPI='$DWM_DPI'"
                ;;
            *)
                if [ "$DWM_DPI" -ge 72 ] && [ "$DWM_DPI" -le 480 ]; then
                    _rds_dpi="$DWM_DPI"
                    _rds_scale="$(awk -v d="$_rds_dpi" 'BEGIN {
                        s = d / 96.0;
                        out = sprintf("%.2f", s);
                        sub(/\.?0+$/, "", out);
                        print out;
                    }')"
                    _rds_reason="explicit DWM_DPI=$_rds_dpi"
                fi
                ;;
        esac
    fi

    if [ -z "$_rds_dpi" ] && [ -n "${DWM_SCALE:-}" ] && [ "$DWM_SCALE" != "auto" ]; then
        _rds_valid="$(awk -v s="$DWM_SCALE" 'BEGIN {
            if (s ~ /^[0-9]+(\.[0-9]+)?$/ && s + 0 >= 0.75 && s + 0 <= 4.0) {
                out = sprintf("%.2f", s + 0);
                sub(/\.?0+$/, "", out);
                print out;
            }
        }')"
        if [ -n "$_rds_valid" ]; then
            _rds_scale="$_rds_valid"
            _rds_dpi="$(awk -v s="$_rds_scale" 'BEGIN { printf "%d", int(96.0 * s + 0.5) }')"
            _rds_reason="explicit DWM_SCALE=$_rds_scale"
        else
            log "Warning: ignoring invalid DWM_SCALE='$DWM_SCALE'"
        fi
    fi

    if [ -z "$_rds_dpi" ]; then
        _rds_lcd=""
        if command -v getprop >/dev/null 2>&1; then
            _rds_lcd="$(getprop ro.sf.lcd_density 2>/dev/null | tr -d '\r' || true)"
        fi
        case "$_rds_lcd" in
            *[!0-9]*|"")
                _rds_lcd=""
                ;;
        esac

        if [ -n "$_rds_lcd" ]; then
            # Map Android panel density to clean integer/half-step HiDPI scale
            # at native framebuffer resolution (e.g. 240 density -> 2x / 192 DPI).
            if [ "$_rds_lcd" -ge 400 ]; then
                _rds_scale="3"
                _rds_dpi="288"
            elif [ "$_rds_lcd" -ge 220 ]; then
                _rds_scale="2"
                _rds_dpi="192"
            elif [ "$_rds_lcd" -ge 170 ]; then
                _rds_scale="1.5"
                _rds_dpi="144"
            else
                _rds_scale="1"
                _rds_dpi="96"
            fi
            _rds_reason="auto from Android ro.sf.lcd_density=$_rds_lcd"
        elif [ -r "$HOME/.Xresources" ]; then
            _rds_xr="$(sed -n 's/^[[:space:]]*Xft\.dpi[[:space:]]*:[[:space:]]*\([0-9][0-9]*\).*/\1/p' "$HOME/.Xresources" | head -n 1)"
            if [ -n "$_rds_xr" ] && [ "$_rds_xr" -ge 72 ] && [ "$_rds_xr" -le 480 ]; then
                _rds_dpi="$_rds_xr"
                _rds_scale="$(awk -v d="$_rds_dpi" 'BEGIN {
                    s = d / 96.0;
                    out = sprintf("%.2f", s);
                    sub(/\.?0+$/, "", out);
                    print out;
                }')"
                _rds_reason="from ~/.Xresources Xft.dpi=$_rds_dpi"
            fi
        fi
    fi

    if [ -z "$_rds_dpi" ]; then
        _rds_scale="1"
        _rds_dpi="96"
        _rds_reason="default 1x (96 DPI)"
    fi

    DISPLAY_SCALE="$_rds_scale"
    X11_DPI="$_rds_dpi"
    DISPLAY_SCALE_REASON="$_rds_reason"

    # GTK3 on X11: GDK_SCALE must be an integer, and GTK3 multiplies text by
    # GDK_SCALE * GDK_DPI_SCALE * (Xft.dpi / 96). Setting GDK_DPI_SCALE = 1 / GDK_SCALE
    # keeps widgets at integer HiDPI scale while text scales exactly to Xft.dpi / 96
    # with zero double-scaling.
    _rds_gdk_scale="$(awk -v s="$DISPLAY_SCALE" 'BEGIN {
        v = s + 0;
        if (v <= 1.25) { print 1; }
        else {
            c = int(v);
            if (v > c) c++;
            print c;
        }
    }')"
    _rds_gdk_dpi_scale="$(awk -v g="$_rds_gdk_scale" 'BEGIN {
        if (g <= 1) { print 1; }
        else {
            out = sprintf("%.4f", 1.0 / g);
            sub(/\.?0+$/, "", out);
            print out;
        }
    }')"
    _rds_cursor="$(awk -v s="$DISPLAY_SCALE" 'BEGIN { printf "%d", int(24.0 * s + 0.5) }')"

    export GDK_SCALE="$_rds_gdk_scale"
    export GDK_DPI_SCALE="$_rds_gdk_dpi_scale"
    export QT_ENABLE_HIGHDPI_SCALING="1"
    export QT_AUTO_SCREEN_SCALE_FACTOR="0"
    export QT_SCALE_FACTOR="$DISPLAY_SCALE"
    export QT_FONT_DPI="96"
    export XCURSOR_SIZE="$_rds_cursor"
    export DWM_EFFECTIVE_SCALE="$DISPLAY_SCALE"
    export DWM_EFFECTIVE_DPI="$X11_DPI"
}

load_xresources() {
    command -v xrdb >/dev/null 2>&1 || return 0
    if [ -f "$HOME/.Xresources" ]; then
        if command -v cpp >/dev/null 2>&1 && grep -q '^[[:space:]]*#' "$HOME/.Xresources" 2>/dev/null; then
            xrdb -merge "$HOME/.Xresources" >>"$LOG_FILE" 2>&1 || :
        else
            xrdb -nocpp -merge "$HOME/.Xresources" >>"$LOG_FILE" 2>&1 || :
        fi
    fi
    # Sync active Xft.dpi and Xcursor.size with resolved session scale
    printf 'Xft.dpi: %s\nXcursor.size: %s\n' "$X11_DPI" "$XCURSOR_SIZE" | \
        xrdb -nocpp -merge >>"$LOG_FILE" 2>&1 || :
}

# ---------------------------------------------------------------------------
# GPU stack configuration & VirGL bridge lifecycle (delegated to gpu-stack)
# ---------------------------------------------------------------------------
apply_gpu_env() {
    _age_mode="$1"
    _age_virgl="$2"

    if [ -x "$GPU_STACK_BIN" ]; then
        _age_script="$("$GPU_STACK_BIN" env --mode "$_age_mode" --virgl-backend "$_age_virgl" 2>>"$LOG_FILE" || true)"
    else
        _age_script=""
    fi

    if [ -z "$_age_script" ]; then
        log "Warning: gpu-stack unavailable; using minimal swrast fallback"
        unset MESA_LOADER_DRIVER_OVERRIDE TU_DEBUG GALLIUM_DRIVER LIBGL_ALWAYS_SOFTWARE LIBGL_KOPPER_DISABLE MESA_NO_ERROR MESA_EXTENSION_OVERRIDE VK_ICD_FILENAMES VK_DRIVER_FILES
        export GALLIUM_DRIVER="llvmpipe"
        export MESA_LOADER_DRIVER_OVERRIDE="kms_swrast"
        export LIBGL_KOPPER_DISABLE="1"
        export LIBGL_ALWAYS_SOFTWARE="1"
        export GPU_STACK_BACKEND="swrast"
        export GPU_STACK_VULKAN_ICD=""
        export GPU_STACK_VULKAN_DEVICE=""
        export GPU_STACK_VIRGL_BACKEND="none"
        export GPU_STACK_REASON="gpu-stack helper missing"
        return 0
    fi

    eval "$_age_script"

    # Append HiDPI device scale factor to Chromium flags unless already explicitly set
    if [ "${DISPLAY_SCALE:-1}" != "1" ]; then
        case " ${CHROMIUM_USER_FLAGS:-} " in
            *" --force-device-scale-factor="*) ;;
            *)
                CHROMIUM_USER_FLAGS="${CHROMIUM_USER_FLAGS:+$CHROMIUM_USER_FLAGS }--force-device-scale-factor=$DISPLAY_SCALE"
                export CHROMIUM_USER_FLAGS
                ;;
        esac
    fi

    # Append global dark color scheme preference to Chromium unless explicitly disabled
    if [ "${DWM_DARK_THEME:-true}" = "true" ]; then
        case " ${CHROMIUM_USER_FLAGS:-} " in
            *" --force-dark-mode "*) ;;
            *)
                CHROMIUM_USER_FLAGS="${CHROMIUM_USER_FLAGS:+$CHROMIUM_USER_FLAGS }--force-dark-mode"
                export CHROMIUM_USER_FLAGS
                ;;
        esac
    fi

    # Persist auditable runtime environment snapshot for external shells / --audit
    umask 077
    {
        printf '# Active dwm GPU & HiDPI stack snapshot for DISPLAY=%s\n' "$DISPLAY"
        printf 'export DISPLAY=%s\n' "$(sh_quote "$DISPLAY")"
        printf '%s\n' "$_age_script"
        printf 'export CHROMIUM_USER_FLAGS=%s\n' "$(sh_quote "${CHROMIUM_USER_FLAGS:-}")"
        printf 'export GDK_SCALE=%s\n' "$(sh_quote "$GDK_SCALE")"
        printf 'export GDK_DPI_SCALE=%s\n' "$(sh_quote "$GDK_DPI_SCALE")"
        printf 'export QT_ENABLE_HIGHDPI_SCALING=%s\n' "$(sh_quote "$QT_ENABLE_HIGHDPI_SCALING")"
        printf 'export QT_AUTO_SCREEN_SCALE_FACTOR=%s\n' "$(sh_quote "$QT_AUTO_SCREEN_SCALE_FACTOR")"
        printf 'export QT_SCALE_FACTOR=%s\n' "$(sh_quote "$QT_SCALE_FACTOR")"
        printf 'export QT_FONT_DPI=%s\n' "$(sh_quote "$QT_FONT_DPI")"
        printf 'export XCURSOR_SIZE=%s\n' "$(sh_quote "$XCURSOR_SIZE")"
        printf 'export DWM_EFFECTIVE_SCALE=%s\n' "$(sh_quote "$DISPLAY_SCALE")"
        printf 'export DWM_EFFECTIVE_DPI=%s\n' "$(sh_quote "$X11_DPI")"
    } >"$GPU_ENV_FILE"
}

start_virgl_bridge() {
    _svb_cmd="$("$GPU_STACK_BIN" virgl-cmd --virgl-backend "${DWM_VIRGL_BACKEND:-auto}" 2>>"$LOG_FILE" || true)"
    if [ -z "$_svb_cmd" ]; then
        log "Warning: VirGL server command resolution failed"
        return 1
    fi

    rm -f "$VIRGL_SOCKET"
    log "Starting VirGL bridge: $_svb_cmd"
    # Word-splitting on $_svb_cmd is intentional (binary + validated CLI flags)
    # shellcheck disable=SC2086
    $_svb_cmd >>"$LOG_FILE" 2>&1 </dev/null &
    VIRGL_PID=$!
    printf '%s\n' "$VIRGL_PID" >"$VIRGL_PID_FILE"

    _svb_i=0
    while [ "$_svb_i" -lt 30 ]; do
        if [ -S "$VIRGL_SOCKET" ] && kill -0 "$VIRGL_PID" 2>/dev/null; then
            log "VirGL bridge ready (pid $VIRGL_PID, socket $VIRGL_SOCKET)"
            return 0
        fi
        if ! kill -0 "$VIRGL_PID" 2>/dev/null; then
            break
        fi
        sleep 0.1
        _svb_i=$((_svb_i + 1))
    done

    log "Warning: VirGL bridge failed to create socket $VIRGL_SOCKET"
    terminate_pid "$VIRGL_PID" 10
    VIRGL_PID=""
    rm -f "$VIRGL_PID_FILE" "$VIRGL_SOCKET"
    return 1
}

stop_gpu_bridge() {
    if [ -z "$VIRGL_PID" ] && [ -r "$VIRGL_PID_FILE" ]; then
        VIRGL_PID="$(read_pid_file "$VIRGL_PID_FILE")"
    fi
    if [ -n "$VIRGL_PID" ]; then
        terminate_pid "$VIRGL_PID" 10
        VIRGL_PID=""
    fi
    rm -f "$VIRGL_PID_FILE" "$VIRGL_SOCKET"
}

configure_gpu() {
    apply_gpu_env "${DWM_GPU_MODE:-auto}" "${DWM_VIRGL_BACKEND:-auto}"
    log "GPU stack resolved: backend=${GPU_STACK_BACKEND:-unknown}, vulkan=${GPU_STACK_VULKAN_DEVICE:-none} (${GPU_STACK_VULKAN_ICD:-none})"
    log "GPU stack rationale: ${GPU_STACK_REASON:-none}"

    if [ "${GPU_STACK_BACKEND:-}" = "virgl" ]; then
        if ! start_virgl_bridge; then
            log "Falling back to swrast because VirGL bridge did not become ready"
            apply_gpu_env "swrast" "none"
        fi
    fi
}

# ---------------------------------------------------------------------------
# PulseAudio management (with deadlock detection & recovery)
# ---------------------------------------------------------------------------
pulse_is_healthy() {
    pulseaudio --check >/dev/null 2>&1 || return 1
    [ -S "$PULSE_RUNTIME_PATH/native" ] || return 1
    if command -v pactl >/dev/null 2>&1; then
        run_with_timeout 2 pactl info >/dev/null 2>&1 || return 1
    fi
    return 0
}

kill_pulse_daemon() {
    _kpd_pid="$(read_pid_file "$PULSE_RUNTIME_PATH/pid")"
    run_with_timeout 2 pulseaudio --kill >/dev/null 2>&1 || :

    _kpd_i=0
    while [ "$_kpd_i" -lt 20 ]; do
        if ! pulseaudio --check >/dev/null 2>&1; then
            rm -f "$PULSE_RUNTIME_PATH/pid" "$PULSE_RUNTIME_PATH/native"
            return 0
        fi
        sleep 0.1
        _kpd_i=$((_kpd_i + 1))
    done

    if [ -n "$_kpd_pid" ] && kill -0 "$_kpd_pid" 2>/dev/null; then
        terminate_pid "$_kpd_pid" 10
    else
        pkill -9 -x pulseaudio >/dev/null 2>&1 || :
    fi
    rm -f "$PULSE_RUNTIME_PATH/pid" "$PULSE_RUNTIME_PATH/native"
}

start_audio() {
    command -v pulseaudio >/dev/null 2>&1 || return 0

    export PULSE_RUNTIME_PATH="$XDG_RUNTIME_DIR/pulse"
    mkdir -p "$PULSE_RUNTIME_PATH"

    if pulse_is_healthy; then
        export PULSE_SERVER="unix:$PULSE_RUNTIME_PATH/native"
        log "Reusing healthy PulseAudio session ($PULSE_SERVER)"
        return 0
    fi

    if pulseaudio --check >/dev/null 2>&1 || pgrep -x pulseaudio >/dev/null 2>&1; then
        log "Detected unresponsive PulseAudio daemon; restarting cleanly..."
        kill_pulse_daemon
    fi

    log "Starting PulseAudio user session..."
    if pulseaudio --start --exit-idle-time=-1 >>"$LOG_FILE" 2>&1; then
        STARTED_PULSE=1
        _sa_i=0
        while [ "$_sa_i" -lt 30 ]; do
            pulse_is_healthy && break
            sleep 0.1
            _sa_i=$((_sa_i + 1))
        done
    else
        log "Warning: PulseAudio failed to start"
    fi

    if pulse_is_healthy; then
        export PULSE_SERVER="unix:$PULSE_RUNTIME_PATH/native"
        _sa_sink=""
        if command -v pactl >/dev/null 2>&1; then
            _sa_sink="$(run_with_timeout 2 pactl get-default-sink 2>/dev/null || true)"
        fi
        log "PulseAudio ready (server=$PULSE_SERVER, sink=${_sa_sink:-unknown})"
    else
        log "Warning: PulseAudio started but is not responding"
    fi
}

stop_audio() {
    if [ "$STARTED_PULSE" -eq 1 ]; then
        log "Stopping PulseAudio session..."
        kill_pulse_daemon
        STARTED_PULSE=0
    fi
}

# ---------------------------------------------------------------------------
# Session stop & graceful cleanup
# ---------------------------------------------------------------------------
stop_existing_session() {
    _ses_force_app="${1:-0}"
    _ses_stopped=0

    if [ -f "$PID_FILE" ]; then
        _ses_old_pid="$(read_pid_file "$PID_FILE")"
        if [ -n "$_ses_old_pid" ] && [ "$_ses_old_pid" != "$$" ] && kill -0 "$_ses_old_pid" 2>/dev/null; then
            kill -TERM "$_ses_old_pid" 2>/dev/null || :
            if wait_pid_exit "$_ses_old_pid" 60; then
                _ses_stopped=1
            else
                kill -KILL "$_ses_old_pid" 2>/dev/null || :
                wait_pid_exit "$_ses_old_pid" 10 || :
            fi
        fi
        rm -f "$PID_FILE"
    fi

    if [ -f "$PGID_FILE" ]; then
        _ses_old_pgid="$(read_pid_file "$PGID_FILE")"
        if [ -n "$_ses_old_pgid" ] && [ "$_ses_old_pgid" != "$$" ]; then
            terminate_pgid "$_ses_old_pgid" 20
        fi
        rm -f "$PGID_FILE"
    fi

    if [ -f "$VIRGL_PID_FILE" ]; then
        _ses_vpid="$(read_pid_file "$VIRGL_PID_FILE")"
        [ -n "$_ses_vpid" ] && terminate_pid "$_ses_vpid" 10
        rm -f "$VIRGL_PID_FILE"
    fi

    if [ -f "$X11_PID_FILE" ]; then
        _ses_xpid="$(read_pid_file "$X11_PID_FILE")"
        [ -n "$_ses_xpid" ] && terminate_pid "$_ses_xpid" 15
        rm -f "$X11_PID_FILE"
    fi

    if [ -f "$LOGCAT_PID_FILE" ]; then
        _ses_lpid="$(read_pid_file "$LOGCAT_PID_FILE")"
        [ -n "$_ses_lpid" ] && terminate_pid "$_ses_lpid" 5
        rm -f "$LOGCAT_PID_FILE"
    fi

    if [ "$_ses_stopped" -eq 0 ]; then
        _ses_orphan=0
        if pgrep -x "dwm" >/dev/null 2>&1 || \
           pgrep -f "[c]om\.termux\.x11.*$DISPLAY" >/dev/null 2>&1; then
            _ses_orphan=1
        fi

        if [ "$_ses_orphan" -eq 1 ]; then
            pkill -TERM -x "dwm" >/dev/null 2>&1 || :
            sleep 0.3
            pkill -KILL -x "dwm" >/dev/null 2>&1 || :
            pkill -TERM -f "[t]ermux-x11.*$DISPLAY" >/dev/null 2>&1 || :
            pkill -TERM -f "[c]om\.termux\.x11.*$DISPLAY" >/dev/null 2>&1 || :
            sleep 0.2
            pkill -KILL -f "[c]om\.termux\.x11.*$DISPLAY" >/dev/null 2>&1 || :
            stop_termux_x11_app
        elif [ "$_ses_force_app" -eq 1 ]; then
            stop_termux_x11_app
        fi
    fi

    rm -f "$SOCKET_FILE" "$LOCK_FILE" "$GPU_ENV_FILE" "$X11_PROFILE_FILE" "$EVENT_FIFO" "$APP_LOG_FIFO" \
          "$VIRGL_SOCKET" "$CLIP_SOCKET" "$XDG_RUNTIME_DIR/keyring/control"
}

on_signal() {
    log "Received SIG${1}; initiating graceful shutdown..."
    cleanup
    exit 0
}

cleanup() {
    [ "$CLEANED_UP" -eq 1 ] && return 0
    CLEANED_UP=1
    trap - EXIT
    trap '' INT TERM HUP

    log "Shutting down dwm session gracefully..."

    # 0. Stop Termux:X11 app-close logcat watcher first so its FIFO closes cleanly
    if [ -z "$LOGCAT_PID" ] && [ -r "$LOGCAT_PID_FILE" ]; then
        LOGCAT_PID="$(read_pid_file "$LOGCAT_PID_FILE")"
    fi
    if [ -n "$LOGCAT_PID" ]; then
        terminate_pid "$LOGCAT_PID" 5
        LOGCAT_PID=""
    fi
    [ -n "$APP_WATCHER_PID" ] && terminate_pid "$APP_WATCHER_PID" 5
    APP_WATCHER_PID=""

    # 1. Stop desktop session & all child apps first while X11 is still alive
    if [ -z "$SESSION_PID" ] && [ -r "$PGID_FILE" ]; then
        SESSION_PID="$(read_pid_file "$PGID_FILE")"
    fi
    if [ -n "$SESSION_PID" ]; then
        if kill -0 "$SESSION_PID" 2>/dev/null || kill -0 "-$SESSION_PID" 2>/dev/null; then
            kill -TERM "$SESSION_PID" 2>/dev/null || :
            kill -TERM "-$SESSION_PID" 2>/dev/null || :
            if ! wait_pid_exit "$SESSION_PID" 25 || ! wait_pgid_exit "$SESSION_PID" 10; then
                log "Force-stopping remaining session processes..."
                kill -KILL "-$SESSION_PID" 2>/dev/null || :
                kill -KILL "$SESSION_PID" 2>/dev/null || :
            fi
        fi
        SESSION_PID=""
    fi
    [ -n "$SESSION_WATCHER_PID" ] && terminate_pid "$SESSION_WATCHER_PID" 5
    SESSION_WATCHER_PID=""

    # 2. Stop GPU bridge if we started one
    stop_gpu_bridge

    # 3. Stop Termux:X11 server & Android UI cleanly
    stop_termux_x11_app
    if [ -z "$X11_PID" ] && [ -r "$X11_PID_FILE" ]; then
        X11_PID="$(read_pid_file "$X11_PID_FILE")"
    fi
    if [ -n "$X11_PID" ]; then
        terminate_pid "$X11_PID" 15
        X11_PID=""
    fi
    [ -n "$X11_WATCHER_PID" ] && terminate_pid "$X11_WATCHER_PID" 5
    X11_WATCHER_PID=""

    # 4. Stop PulseAudio if we started it
    stop_audio

    # 5. Close FIFO FD and clean runtime files
    exec 3>&- 2>/dev/null || :
    rm -f "$SOCKET_FILE" "$LOCK_FILE" "$PID_FILE" "$PGID_FILE" \
          "$X11_PID_FILE" "$LOGCAT_PID_FILE" "$VIRGL_PID_FILE" "$GPU_ENV_FILE" "$X11_PROFILE_FILE" \
          "$EVENT_FIFO" "$APP_LOG_FIFO" "$CLIP_SOCKET" "$XDG_RUNTIME_DIR/keyring/control"
    log "Session stopped cleanly."
}

# ---------------------------------------------------------------------------
# Inner X11 / D-Bus session (runs as leader of its own process group)
# ---------------------------------------------------------------------------
run_session_inner() {
    INNER_KEYRING_PID=""
    INNER_SLSTATUS_PID=""
    INNER_CLIP_PID=""
    INNER_DWM_PID=""
    INNER_CLEANED=0

    inner_cleanup() {
        [ "$INNER_CLEANED" -eq 1 ] && return 0
        INNER_CLEANED=1
        trap - EXIT
        trap '' INT TERM HUP

        if [ -n "$INNER_DWM_PID" ] && kill -0 "$INNER_DWM_PID" 2>/dev/null; then
            kill -TERM "$INNER_DWM_PID" 2>/dev/null || :
            wait_pid_exit "$INNER_DWM_PID" 20 || kill -KILL "$INNER_DWM_PID" 2>/dev/null || :
        fi
        if [ -n "$INNER_SLSTATUS_PID" ] && kill -0 "$INNER_SLSTATUS_PID" 2>/dev/null; then
            terminate_pid "$INNER_SLSTATUS_PID" 10
        fi
        if [ -n "$INNER_CLIP_PID" ] && kill -0 "$INNER_CLIP_PID" 2>/dev/null; then
            terminate_pid "$INNER_CLIP_PID" 10
        fi
        if [ -n "$INNER_KEYRING_PID" ] && kill -0 "$INNER_KEYRING_PID" 2>/dev/null; then
            terminate_pid "$INNER_KEYRING_PID" 10
        fi
        rm -f "$CLIP_SOCKET" "$XDG_RUNTIME_DIR/keyring/control"
    }

    trap 'inner_cleanup; exit 0' INT TERM HUP
    trap inner_cleanup EXIT

    if [ -f "$HOME/.xprofile" ]; then
        # shellcheck disable=SC1091
        . "$HOME/.xprofile"
    fi

    if [ -z "${DWM_EFFECTIVE_DPI:-}" ] || [ -z "${XCURSOR_SIZE:-}" ]; then
        resolve_display_scaling
    fi
    load_xresources

    if [ "${DWM_START_KEYRING:-true}" = "true" ] && [ -n "${DBUS_SESSION_BUS_ADDRESS:-}" ] && \
       command -v gnome-keyring-daemon >/dev/null 2>&1; then
        rm -f "$XDG_RUNTIME_DIR/keyring/control"
        export GNOME_KEYRING_CONTROL="$XDG_RUNTIME_DIR/keyring"
        gnome-keyring-daemon --replace --foreground --components=secrets >>"$LOG_FILE" 2>&1 </dev/null &
        INNER_KEYRING_PID=$!
    fi

    if [ -x "$CLIPBOARD_BIN" ]; then
        log "Starting clipboard bridge ($CLIPBOARD_BIN daemon --display $DISPLAY)..."
        "$CLIPBOARD_BIN" daemon --display "$DISPLAY" >>"$LOG_FILE" 2>&1 </dev/null &
        INNER_CLIP_PID=$!
    fi

    if [ -x "$SLSTATUS_BIN" ]; then
        log "Starting status bar ($SLSTATUS_BIN)..."
        (cd "$HOME" && exec "$SLSTATUS_BIN") >>"$LOG_FILE" 2>&1 </dev/null &
        INNER_SLSTATUS_PID=$!
    elif command -v slstatus >/dev/null 2>&1; then
        log "Starting slstatus from PATH..."
        (cd "$HOME" && exec slstatus) >>"$LOG_FILE" 2>&1 </dev/null &
        INNER_SLSTATUS_PID=$!
    fi

    if [ -x "$XDG_CONFIG_HOME/dwm/autostart.sh" ]; then
        log "Running $XDG_CONFIG_HOME/dwm/autostart.sh..."
        "$XDG_CONFIG_HOME/dwm/autostart.sh" >>"$LOG_FILE" 2>&1 &
    fi

    log "Starting dwm (DISPLAY=$DISPLAY, GPU=${GPU_STACK_BACKEND:-unknown}, DBUS=${DBUS_SESSION_BUS_ADDRESS:-none}, PULSE=${PULSE_SERVER:-none})..."
    dwm >>"$LOG_FILE" 2>&1 &
    INNER_DWM_PID=$!

    _rsi_rc=0
    wait "$INNER_DWM_PID" || _rsi_rc=$?
    INNER_DWM_PID=""
    log "dwm exited with status $_rsi_rc"
    inner_cleanup
    return "$_rsi_rc"
}

# ---------------------------------------------------------------------------
# Status & live audit reporting
# ---------------------------------------------------------------------------
show_status() {
    _ss_sup="stopped"
    if [ -f "$PID_FILE" ]; then
        _ss_pid="$(read_pid_file "$PID_FILE")"
        if [ -n "$_ss_pid" ] && kill -0 "$_ss_pid" 2>/dev/null; then
            _ss_sup="running (pid $_ss_pid)"
        else
            _ss_sup="stale pid file ($_ss_pid)"
        fi
    fi

    _ss_x11="down"
    [ -S "$SOCKET_FILE" ] && _ss_x11="socket active ($SOCKET_FILE)"

    _ss_virgl="inactive"
    if [ -f "$VIRGL_PID_FILE" ]; then
        _ss_vpid="$(read_pid_file "$VIRGL_PID_FILE")"
        if [ -n "$_ss_vpid" ] && kill -0 "$_ss_vpid" 2>/dev/null; then
            _ss_virgl="running (pid $_ss_vpid, socket: $( [ -S "$VIRGL_SOCKET" ] && printf active || printf missing ))"
        else
            _ss_virgl="stale pid file ($_ss_vpid)"
        fi
    fi

    export PULSE_RUNTIME_PATH="$XDG_RUNTIME_DIR/pulse"
    _ss_audio="not installed"
    if command -v pulseaudio >/dev/null 2>&1; then
        if pulse_is_healthy; then
            _ss_sink=""
            command -v pactl >/dev/null 2>&1 && _ss_sink="$(run_with_timeout 2 pactl get-default-sink 2>/dev/null || true)"
            _ss_audio="healthy (sink: ${_ss_sink:-unknown})"
        elif pulseaudio --check >/dev/null 2>&1; then
            _ss_audio="unresponsive (needs restart)"
        else
            _ss_audio="stopped"
        fi
    fi

    _ss_clip="inactive"
    if [ -S "$CLIP_SOCKET" ]; then
        _ss_clip="active ($CLIP_SOCKET)"
    elif [ ! -x "$CLIPBOARD_BIN" ]; then
        _ss_clip="not installed"
    fi

    _ss_prof="$(resolve_x11_profile)"
    _ss_prof_src="default"
    if [ -n "$DWM_X11_PROFILE" ]; then
        _ss_prof_src="override"
    elif [ -r "$X11_PROFILE_FILE" ]; then
        _ss_active_prof="$(read_pid_file "$X11_PROFILE_FILE")"
        if [ -n "$_ss_active_prof" ]; then
            _ss_prof="$_ss_active_prof"
            _ss_prof_src="active session"
        fi
    fi

    _ss_prefs_state="unknown"
    if [ -x "$X11_PREFS_BIN" ] && command -v termux-x11-preference >/dev/null 2>&1; then
        _ss_rc=0
        if [ "$DWM_FULLSCREEN_EXPLICIT" -eq 1 ]; then
            "$X11_PREFS_BIN" diff "$_ss_prof" --set "fullscreen=${DWM_FULLSCREEN}" --quiet >/dev/null 2>&1 || _ss_rc=$?
        else
            "$X11_PREFS_BIN" diff "$_ss_prof" --quiet >/dev/null 2>&1 || _ss_rc=$?
        fi
        case "$_ss_rc" in
            0) _ss_prefs_state="converged" ;;
            1) _ss_prefs_state="drifted (run 'termux-x11-prefs diff $_ss_prof')" ;;
            *) _ss_prefs_state="unavailable" ;;
        esac
    fi

    resolve_display_scaling

    printf 'Session:    %s\n' "$_ss_sup"
    printf 'Display:    %s (%s)\n' "$DISPLAY" "$_ss_x11"
    printf 'X11 Prefs:  profile=%s (%s, %s)\n' "$_ss_prof" "$_ss_prof_src" "$_ss_prefs_state"
    printf 'Scaling:    %sx (%s DPI, native framebuffer, fullscreen=%s, %s)\n' \
        "$DISPLAY_SCALE" "$X11_DPI" "$DWM_FULLSCREEN" "$DISPLAY_SCALE_REASON"
    printf 'Toolkits:   GDK_SCALE=%s GDK_DPI_SCALE=%s QT_SCALE_FACTOR=%s XCURSOR_SIZE=%s\n' \
        "$GDK_SCALE" "$GDK_DPI_SCALE" "$QT_SCALE_FACTOR" "$XCURSOR_SIZE"
    printf 'VirGL:      %s\n' "$_ss_virgl"
    printf 'Clipboard:  %s\n' "$_ss_clip"
    printf 'Audio:      %s\n' "$_ss_audio"
    printf 'Log file:   %s\n' "$LOG_FILE"
    if [ -x "$GPU_STACK_BIN" ]; then
        printf '\n--- GPU Stack Probe ---\n'
        "$GPU_STACK_BIN" probe --mode "${DWM_GPU_MODE:-auto}" --virgl-backend "${DWM_VIRGL_BACKEND:-auto}"
    fi
}

run_audit() {
    [ -x "$GPU_STACK_BIN" ] || die "'gpu-stack' not found at $GPU_STACK_BIN"
    if [ -r "$GPU_ENV_FILE" ]; then
        # shellcheck disable=SC1090
        . "$GPU_ENV_FILE"
    else
        eval "$("$GPU_STACK_BIN" env --mode "${DWM_GPU_MODE:-auto}" --virgl-backend "${DWM_VIRGL_BACKEND:-auto}")"
    fi
    exec "$GPU_STACK_BIN" audit
}

# ---------------------------------------------------------------------------
# Termux:X11 preferences (declarative & idempotent via ~/bin/termux-x11-prefs)
# ---------------------------------------------------------------------------
resolve_x11_profile() {
    if [ -n "${DWM_X11_PROFILE:-}" ]; then
        printf '%s\n' "$DWM_X11_PROFILE"
        return 0
    fi
    if [ -x "$X11_PREFS_BIN" ]; then
        "$X11_PREFS_BIN" default 2>/dev/null && return 0
    fi
    printf 'desktop\n'
}

configure_x11_preferences() {
    _cxp_interactive="${1:-0}"
    [ "${DWM_SKIP_X11_PREFS:-0}" = "1" ] && return 0
    command -v termux-x11-preference >/dev/null 2>&1 || return 0

    _cxp_prof="$(resolve_x11_profile)"

    if [ -x "$X11_PREFS_BIN" ]; then
        set -- apply "$_cxp_prof"
        if [ "$DWM_FULLSCREEN_EXPLICIT" -eq 1 ]; then
            set -- "$@" --set "fullscreen=${DWM_FULLSCREEN}"
        fi
        if _cxp_out="$("$X11_PREFS_BIN" "$@" 2>&1)"; then
            if [ "$_cxp_interactive" -eq 1 ]; then
                printf '%s\n' "$_cxp_out"
            else
                log "X11 preferences: $_cxp_out"
            fi
            if [ -d "$XDG_RUNTIME_DIR" ]; then
                printf '%s\n' "$_cxp_prof" >"$X11_PROFILE_FILE" 2>/dev/null || :
            fi
            return 0
        else
            if [ "$_cxp_interactive" -eq 1 ]; then
                printf '%s\n' "$_cxp_out" >&2
                return 1
            fi
            log "Warning: X11 preferences apply failed: $_cxp_out"
            return 1
        fi
    fi

    if ! termux-x11-preference \
        "displayResolutionMode:native" \
        "displayStretch:false" \
        "fullscreen:${DWM_FULLSCREEN}" \
        "hideCutout:true" \
        "clipboardEnable:true" \
        "showAdditionalKbd:false" \
        "additionalKbdVisible:false" \
        "enableAccessibilityServiceAutomatically:false" \
        "notificationButton1Action:exit" >/dev/null 2>&1; then
        log "Warning: failed to apply one or more termux-x11 preferences"
    fi
}

# ---------------------------------------------------------------------------
# Main entrypoint
# ---------------------------------------------------------------------------
main() {
    _m_keep_log=0
    _m_action="run"

    while [ $# -gt 0 ]; do
        case "$1" in
            -h|--help)
                usage
                exit 0
                ;;
            -p|--profile)
                [ $# -ge 2 ] || die "--profile requires a profile name"
                DWM_X11_PROFILE="$2"
                export DWM_X11_PROFILE
                shift 2
                ;;
            --profiles)
                _m_action="profiles"
                shift
                ;;
            --apply-prefs)
                _m_action="apply-prefs"
                shift
                ;;
            -s|--status)
                _m_action="status"
                shift
                ;;
            -a|--audit)
                _m_action="audit"
                shift
                ;;
            -k|--stop)
                _m_action="stop"
                shift
                ;;
            -b|--bg)
                _m_action="bg"
                shift
                ;;
            --_bg)
                _m_keep_log=1
                _m_action="run"
                shift
                ;;
            --_session)
                _m_action="session"
                shift
                ;;
            *)
                die "unknown option: $1 (use --help)"
                ;;
        esac
    done

    case "$_m_action" in
        profiles)
            [ -x "$X11_PREFS_BIN" ] || die "'termux-x11-prefs' not found at $X11_PREFS_BIN"
            exec "$X11_PREFS_BIN" profiles
            ;;
        apply-prefs)
            configure_x11_preferences 1
            exit $?
            ;;
        status)
            show_status
            exit 0
            ;;
        audit)
            run_audit
            exit $?
            ;;
        stop)
            stop_existing_session 1
            exit 0
            ;;
        bg)
            command -v termux-x11 >/dev/null 2>&1 || die "'termux-x11' not found in PATH"
            command -v dwm >/dev/null 2>&1 || die "'dwm' not found in PATH"
            if [ -n "$DWM_X11_PROFILE" ] && [ -x "$X11_PREFS_BIN" ]; then
                "$X11_PREFS_BIN" show "$DWM_X11_PROFILE" >/dev/null || exit 1
            fi
            mkdir -p "$LOG_DIR"
            : >"$LOG_FILE"
            if [ "$DWM_FULLSCREEN_EXPLICIT" -eq 1 ]; then
                export DWM_FULLSCREEN
            fi
            nohup "$SCRIPT_PATH" --_bg >>"$LOG_FILE" 2>&1 </dev/null &
            printf 'dwm session started in background (pid %s, profile: %s, log: %s)\n' \
                "$!" "$(resolve_x11_profile)" "$LOG_FILE"
            exit 0
            ;;
        session)
            run_session_inner
            exit $?
            ;;
    esac

    command -v termux-x11 >/dev/null 2>&1 || die "'termux-x11' not found in PATH"
    command -v dwm >/dev/null 2>&1 || die "'dwm' not found in PATH"
    if [ -n "$DWM_X11_PROFILE" ] && [ -x "$X11_PREFS_BIN" ]; then
        "$X11_PREFS_BIN" show "$DWM_X11_PROFILE" >/dev/null || exit 1
    fi

    mkdir -p "$XDG_RUNTIME_DIR" "$XDG_CONFIG_HOME" "$XDG_CACHE_HOME" \
             "$XDG_DATA_HOME" "$XDG_STATE_HOME" "$LOG_DIR" "$SOCKET_DIR"
    chmod 700 "$XDG_RUNTIME_DIR" 2>/dev/null || :

    if [ "$_m_keep_log" -eq 0 ]; then
        : >"$LOG_FILE"
    fi

    log "Initializing dwm session on $DISPLAY (supervisor pid $$)..."

    stop_existing_session 0
    printf '%s\n' "$$" >"$PID_FILE"
    trap cleanup EXIT
    trap 'on_signal INT' INT
    trap 'on_signal TERM' TERM
    trap 'on_signal HUP' HUP

    resolve_display_scaling
    log "Display scaling resolved: ${DISPLAY_SCALE}x (${X11_DPI} DPI, fullscreen=${DWM_FULLSCREEN}, ${DISPLAY_SCALE_REASON})"
    log "Toolkit scaling: GDK_SCALE=${GDK_SCALE} GDK_DPI_SCALE=${GDK_DPI_SCALE} QT_SCALE_FACTOR=${QT_SCALE_FACTOR} QT_FONT_DPI=${QT_FONT_DPI} XCURSOR_SIZE=${XCURSOR_SIZE}"

    configure_gpu
    start_audio

    # Create POSIX event FIFO for zero-polling supervision of X11 & dwm
    rm -f "$EVENT_FIFO"
    mkfifo -m 0600 "$EVENT_FIFO"
    exec 3<>"$EVENT_FIFO"

    # Launch Termux:X11 under a POSIX watcher subshell
    # -noreset prevents X.Org from wiping xrdb/Xft.dpi when short-lived setup clients exit
    # -dpi sets native server DPI matching the HiDPI scale at 1:1 physical panel resolution
    _m_x11_start_ts="$(date '+%m-%d %H:%M:%S.000')"
    (
        if command -v setsid >/dev/null 2>&1; then
            setsid termux-x11 "$DISPLAY" -br -noreset -dpi "$X11_DPI" >>"$LOG_FILE" 2>&1 </dev/null &
        else
            termux-x11 "$DISPLAY" -br -noreset -dpi "$X11_DPI" >>"$LOG_FILE" 2>&1 </dev/null &
        fi
        _xw_pid=$!
        printf '%s\n' "$_xw_pid" >"$X11_PID_FILE"
        trap 'kill -TERM "$_xw_pid" 2>/dev/null || :' TERM INT HUP
        _xw_rc=0
        wait "$_xw_pid" || _xw_rc=$?
        printf 'x11 %s\n' "$_xw_rc" >&3
    ) >>"$LOG_FILE" 2>&1 </dev/null &
    X11_WATCHER_PID=$!

    # Wait for X11 socket while verifying server stays alive
    _m_ready=0
    _m_i=0
    while [ "$_m_i" -lt 80 ]; do
        if [ -S "$SOCKET_FILE" ]; then
            _m_ready=1
            break
        fi
        if ! kill -0 "$X11_WATCHER_PID" 2>/dev/null; then
            break
        fi
        sleep 0.1
        _m_i=$((_m_i + 1))
    done

    X11_PID="$(read_pid_file "$X11_PID_FILE")"
    if [ "$_m_ready" -ne 1 ]; then
        log "ERROR: Termux:X11 failed to create $SOCKET_FILE"
        if [ "$_m_keep_log" -eq 0 ]; then
            cat "$LOG_FILE" >&2
        fi
        exit 1
    fi

    # Watch for Termux:X11 Android app close (zero-polling via logcat on our own X11 PID).
    # Backgrounding/switching apps emits one null surface (surfaceDestroyed) while keeping
    # the client socket open; closing/exiting the app emits a second null surface when the
    # client socketpair disconnects (handleLorieEvents -> X_NOTIFY_ERROR).
    if [ "$DWM_EXIT_ON_APP_CLOSE" = "true" ] && [ -n "$X11_PID" ] && \
       command -v logcat >/dev/null 2>&1; then
        rm -f "$APP_LOG_FIFO" "$LOGCAT_PID_FILE"
        mkfifo -m 0600 "$APP_LOG_FIFO"
        (
            logcat --pid="$X11_PID" -T "$_m_x11_start_ts" -v raw -s gles-renderer:D >"$APP_LOG_FIFO" 2>/dev/null </dev/null &
            _aw_lpid=$!
            printf '%s\n' "$_aw_lpid" >"$LOGCAT_PID_FILE"
            trap 'kill -TERM "$_aw_lpid" 2>/dev/null || :; exit 0' TERM INT HUP

            _aw_connected=0
            _aw_nulls=0
            while IFS= read -r _aw_line; do
                case "$_aw_line" in
                    "rendererSetWindow 0x0 "*|"rendererSetWindow (nil) "*|"rendererSetWindow 0 0 0"*)
                        if [ "$_aw_connected" -eq 1 ]; then
                            _aw_nulls=$((_aw_nulls + 1))
                            if [ "$_aw_nulls" -ge 2 ]; then
                                printf 'app_closed 0\n' >&3
                                break
                            fi
                        fi
                        ;;
                    "rendererSetWindow "*|"Xlorie: new surface applied:"*)
                        _aw_connected=1
                        _aw_nulls=0
                        ;;
                esac
            done <"$APP_LOG_FIFO"

            kill -TERM "$_aw_lpid" 2>/dev/null || :
            wait "$_aw_lpid" 2>/dev/null || :
        ) >>"$LOG_FILE" 2>&1 </dev/null &
        APP_WATCHER_PID=$!
    fi

    sleep 0.2
    configure_x11_preferences
    if [ "${DWM_NO_ACTIVITY_LAUNCH:-0}" != "1" ] && command -v am >/dev/null 2>&1; then
        am start --user 0 -n com.termux.x11/com.termux.x11.MainActivity >/dev/null 2>&1 || :
    fi

    # Launch dwm session in its own process group under a POSIX watcher subshell
    (
        _sw_setsid=""
        command -v setsid >/dev/null 2>&1 && _sw_setsid="setsid"
        if command -v dbus-run-session >/dev/null 2>&1; then
            $_sw_setsid dbus-run-session -- "$SCRIPT_PATH" --_session >>"$LOG_FILE" 2>&1 </dev/null &
        else
            log "Warning: dbus-run-session not found; starting without D-Bus"
            $_sw_setsid "$SCRIPT_PATH" --_session >>"$LOG_FILE" 2>&1 </dev/null &
        fi
        _sw_pid=$!
        printf '%s\n' "$_sw_pid" >"$PGID_FILE"
        trap 'kill -TERM "-$_sw_pid" "$_sw_pid" 2>/dev/null || :' TERM INT HUP
        _sw_rc=0
        wait "$_sw_pid" || _sw_rc=$?
        printf 'session %s\n' "$_sw_rc" >&3
    ) >>"$LOG_FILE" 2>&1 </dev/null &
    SESSION_WATCHER_PID=$!

    # Wait briefly for PGID_FILE so cleanup knows SESSION_PID immediately
    _m_j=0
    while [ "$_m_j" -lt 20 ]; do
        if [ -s "$PGID_FILE" ]; then
            SESSION_PID="$(read_pid_file "$PGID_FILE")"
            break
        fi
        sleep 0.05
        _m_j=$((_m_j + 1))
    done

    # Block cleanly until Termux:X11 server, Termux:X11 app, or dwm session exits
    _m_ev_src=""
    _m_ev_rc=0
    if IFS=' ' read -r _m_ev_src _m_ev_rc <&3; then
        case "$_m_ev_src" in
            x11)
                log "Termux:X11 exited (status ${_m_ev_rc:-0}); triggering graceful session shutdown..."
                X11_PID=""
                ;;
            app_closed)
                log "Termux:X11 app closed; triggering graceful session shutdown..."
                ;;
            session)
                log "dwm session exited (status ${_m_ev_rc:-0}); triggering graceful X11 shutdown..."
                SESSION_PID=""
                ;;
            *)
                log "Supervisor received unexpected event '$_m_ev_src'; shutting down..."
                ;;
        esac
    else
        log "Supervisor interrupted; shutting down..."
    fi
}

main "$@"
