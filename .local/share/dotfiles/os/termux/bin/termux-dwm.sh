#!/bin/sh
# termux-dwm.sh: POSIX managed Termux:X11 + D-Bus + PulseAudio + GPU stack + dwm
# session supervisor (Termux/Android platform overlay).
#
# GPU probing/env/audit is delegated to ~/bin/gpu-stack.
# Inner X11 session lifecycle is shared with Linux/BSD via ~/bin/dwm-session.

set -u

# shellcheck disable=SC1091
[ -r "$HOME/.local/lib/sh/env.sh" ] && . "$HOME/.local/lib/sh/env.sh"

if command -v dots_init_env >/dev/null 2>&1; then
    dots_init_env
    SYS_PREFIX="$(dots_detect_prefix)"
    TMPDIR="$(dots_detect_tmpdir "$SYS_PREFIX")"
else
    SYS_PREFIX="${PREFIX:-/data/data/com.termux/files/usr}"
    TMPDIR="${TMPDIR:-$SYS_PREFIX/tmp}"
fi
export TMPDIR

SCRIPT_NAME="$(basename -- "$0")"
SCRIPT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
SCRIPT_PATH="$SCRIPT_DIR/$SCRIPT_NAME"

resolve_helper() {
    _rh_override="$1"
    _rh_name="$2"
    if [ -n "$_rh_override" ]; then
        printf '%s\n' "$_rh_override"
    elif [ -x "$HOME/bin/$_rh_name" ]; then
        printf '%s\n' "$HOME/bin/$_rh_name"
    elif command -v "$_rh_name" >/dev/null 2>&1; then
        command -v "$_rh_name"
    else
        printf '%s\n' "$SCRIPT_DIR/$_rh_name"
    fi
}

GPU_STACK_BIN="$(resolve_helper "${GPU_STACK_BIN:-}" "gpu-stack")"
X11_PREFS_BIN="$(resolve_helper "${X11_PREFS_BIN:-}" "termux-x11-prefs")"
CLIPBOARD_BIN="$(resolve_helper "${CLIPBOARD_BIN:-}" "termux-clip")"
DWM_SESSION_BIN="$(resolve_helper "${DWM_SESSION_BIN:-}" "dwm-session")"
SLSTATUS_BIN="${SLSTATUS_BIN:-$(command -v slstatus 2>/dev/null || printf '%s\n' "$HOME/.local/bin/slstatus")}"

export XDG_SESSION_TYPE="x11"
export XDG_CURRENT_DESKTOP="dwm"
export DESKTOP_SESSION="dwm"
case ":${XDG_DATA_DIRS:-}:" in
    *":${SYS_PREFIX}/share:"*) ;;
    "::") export XDG_DATA_DIRS="${SYS_PREFIX}/share:/usr/local/share:/usr/share" ;;
    *)    export XDG_DATA_DIRS="${SYS_PREFIX}/share:${XDG_DATA_DIRS}" ;;
esac

if [ -z "${BROWSER:-}" ]; then
    for _br in chromium-browser chromium firefox librewolf; do
        if command -v "$_br" >/dev/null 2>&1; then
            BROWSER="$_br"
            break
        fi
    done
    BROWSER="${BROWSER:-chromium}"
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
    export QT_STYLE_OVERRIDE="${QT_STYLE_OVERRIDE:-Fusion}"
    export COLORFGBG="${COLORFGBG:-15;0}"
fi

# Display fullscreen & native-resolution HiDPI scaling
DWM_FULLSCREEN_EXPLICIT=0
[ "${DWM_FULLSCREEN+set}" = "set" ] && DWM_FULLSCREEN_EXPLICIT=1
DWM_FULLSCREEN="${DWM_FULLSCREEN:-true}"
DWM_X11_PROFILE="${DWM_X11_PROFILE:-}"
DWM_SCALE="${DWM_SCALE:-auto}"
DWM_DPI="${DWM_DPI:-}"
DWM_EXIT_ON_APP_CLOSE="${DWM_EXIT_ON_APP_CLOSE:-true}"
DWM_START_KEYRING="${DWM_START_KEYRING:-true}"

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
SUP_LOCK_DIR="$XDG_RUNTIME_DIR/dwm-supervisor-${DISPLAY_NUM}.lock"
PID_FILE="$XDG_RUNTIME_DIR/dwm-session-${DISPLAY_NUM}.pid"
PGID_FILE="$XDG_RUNTIME_DIR/dwm-session-${DISPLAY_NUM}.pgid"
X11_PID_FILE="$XDG_RUNTIME_DIR/dwm-x11-${DISPLAY_NUM}.pid"
LOGCAT_PID_FILE="$XDG_RUNTIME_DIR/dwm-logcat-${DISPLAY_NUM}.pid"
VIRGL_PID_FILE="$XDG_RUNTIME_DIR/dwm-virgl-${DISPLAY_NUM}.pid"
GPU_ENV_FILE="$XDG_RUNTIME_DIR/dwm-gpu-${DISPLAY_NUM}.env"
X11_PROFILE_FILE="$XDG_RUNTIME_DIR/dwm-x11-profile-${DISPLAY_NUM}"
EVENT_FIFO="$XDG_RUNTIME_DIR/dwm-events-${DISPLAY_NUM}.fifo"
APP_LOG_FIFO="$XDG_RUNTIME_DIR/dwm-x11log-${DISPLAY_NUM}.fifo"
VIRGL_SOCKET="${GPU_VIRGL_SOCKET:-$SYS_PREFIX/tmp/.virgl_test}"
CLIP_SOCKET="$XDG_RUNTIME_DIR/termux-clip-${DISPLAY_NUM}.sock"
CLIP_LOCK="$XDG_RUNTIME_DIR/termux-clip-${DISPLAY_NUM}.lock"
ANDROID_USER_ID="${TERMUX__USER_ID:-0}"
case "$ANDROID_USER_ID" in *[!0-9]*|"") ANDROID_USER_ID="0" ;; esac

X11_WATCHER_PID=""
APP_WATCHER_PID=""
LOGCAT_PID=""
SESSION_WATCHER_PID=""
X11_PID=""
SESSION_PID=""
VIRGL_PID=""
STARTED_PULSE=0
CLEANED_UP=0
HAS_LOCK=0

# ---------------------------------------------------------------------------
# Logging & portable process helpers
# ---------------------------------------------------------------------------
log() {
    printf '[%s] %s\n' "$(date '+%H:%M:%S')" "$1" >>"$LOG_FILE"
}

die() {
    printf '%s: %s\n' "$SCRIPT_NAME" "$1" >&2
    exit 1
}

sh_quote() {
    if command -v dots_sh_quote >/dev/null 2>&1; then
        dots_sh_quote "$1"
    else
        printf "'"
        printf '%s' "$1" | sed "s/'/'\\\\''/g"
        printf "'"
    fi
}

sleep_short() {
    if command -v dots_sleep >/dev/null 2>&1; then
        dots_sleep "$1"
    else
        sleep 1
    fi
}

run_with_timeout() {
    if command -v dots_run_timeout >/dev/null 2>&1; then
        dots_run_timeout "$@"
    else
        _rwt_s="$1"; shift
        if command -v timeout >/dev/null 2>&1; then
            timeout "$_rwt_s" "$@"
        else
            "$@"
        fi
    fi
}

read_pid_file() {
    if command -v dots_read_pid >/dev/null 2>&1; then
        dots_read_pid "$1"
    elif [ -r "$1" ]; then
        _rpf_val=""
        IFS= read -r _rpf_val <"$1" || :
        [ -n "$_rpf_val" ] && printf '%s\n' "$_rpf_val"
    fi
}

usage() {
    cat <<EOF
Usage: $SCRIPT_NAME [OPTION]

Start a managed POSIX Termux:X11 + D-Bus + PulseAudio + GPU stack + status bar + dwm session.

Options:
  -b, --bg            Launch the managed session detached in the background
  -p, --profile NAME  Apply Termux:X11 input profile (desktop, touch, touch-direct, kbd, stylus)
      --apply-prefs   Idempotently apply the selected Termux:X11 profile without restarting dwm
      --profiles      List available Termux:X11 input profiles
  -k, --stop          Gracefully stop an active dwm / Termux:X11 session
  -s, --status        Show current session, audio, preferences, and GPU stack status
  -a, --audit         Run a live graphics stack audit against the active display
  -h, --help          Show this help message
EOF
}

acquire_supervisor_lock() {
    if (umask 077 && mkdir "$SUP_LOCK_DIR" 2>/dev/null); then
        printf '%s\n' "$$" >"$SUP_LOCK_DIR/pid.tmp" && mv -f "$SUP_LOCK_DIR/pid.tmp" "$SUP_LOCK_DIR/pid"
        HAS_LOCK=1
        trap release_supervisor_lock EXIT
        return 0
    fi
    # Brief wait in case another supervisor just created the lock dir and is writing pid
    if [ ! -s "$SUP_LOCK_DIR/pid" ]; then
        sleep_short 0.1
    fi
    _asl_pid="$(read_pid_file "$SUP_LOCK_DIR/pid")"
    if [ -n "$_asl_pid" ] && [ "$_asl_pid" != "$$" ] && kill -0 "$_asl_pid" 2>/dev/null; then
        terminate_pid "$_asl_pid" 40
        stop_existing_session 0
    fi
    # Only clear lock dir if the previous holder is confirmed dead
    if [ -n "$_asl_pid" ] && [ "$_asl_pid" != "$$" ] && kill -0 "$_asl_pid" 2>/dev/null; then
        die "another supervisor (pid $_asl_pid) is still active on $DISPLAY ($SUP_LOCK_DIR)"
    fi
    rm -rf "$SUP_LOCK_DIR" 2>/dev/null || :
    if (umask 077 && mkdir "$SUP_LOCK_DIR" 2>/dev/null); then
        printf '%s\n' "$$" >"$SUP_LOCK_DIR/pid.tmp" && mv -f "$SUP_LOCK_DIR/pid.tmp" "$SUP_LOCK_DIR/pid"
        HAS_LOCK=1
        trap release_supervisor_lock EXIT
        return 0
    fi
    die "another supervisor is starting on $DISPLAY ($SUP_LOCK_DIR)"
}

release_supervisor_lock() {
    if [ "$HAS_LOCK" -eq 1 ]; then
        rm -rf "$SUP_LOCK_DIR" 2>/dev/null || :
        HAS_LOCK=0
    fi
}

wait_pid_exit() {
    _wpe_pid="$1"
    _wpe_max="${2:-30}"
    _wpe_i=0
    while [ "$_wpe_i" -lt "$_wpe_max" ]; do
        kill -0 "$_wpe_pid" 2>/dev/null || return 0
        sleep_short 0.1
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
        sleep_short 0.1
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
        am broadcast --user "$ANDROID_USER_ID" -a com.termux.x11.ACTION_STOP -p com.termux.x11 >/dev/null 2>&1 || :
    fi
}

# ---------------------------------------------------------------------------
# Native-resolution HiDPI scaling (delegated to shared env.sh)
# ---------------------------------------------------------------------------
resolve_display_scaling() {
    dots_resolve_display_scaling
    export GDK_SCALE GDK_DPI_SCALE QT_ENABLE_HIGHDPI_SCALING \
           QT_AUTO_SCREEN_SCALE_FACTOR QT_SCALE_FACTOR QT_FONT_DPI \
           XCURSOR_SIZE DWM_EFFECTIVE_SCALE DWM_EFFECTIVE_DPI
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
        unset MESA_LOADER_DRIVER_OVERRIDE TU_DEBUG GALLIUM_DRIVER LIBGL_ALWAYS_SOFTWARE LIBGL_KOPPER_DISABLE EGL_LOG_LEVEL MESA_NO_ERROR MESA_EXTENSION_OVERRIDE MESA_GL_VERSION_OVERRIDE MESA_GLSL_VERSION_OVERRIDE VK_ICD_FILENAMES VK_DRIVER_FILES
        export GALLIUM_DRIVER="llvmpipe"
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

    if [ "${DISPLAY_SCALE:-1}" != "1" ]; then
        case " ${CHROMIUM_USER_FLAGS:-} " in
            *" --force-device-scale-factor="*) ;;
            *)
                CHROMIUM_USER_FLAGS="${CHROMIUM_USER_FLAGS:+$CHROMIUM_USER_FLAGS }--force-device-scale-factor=$DISPLAY_SCALE"
                export CHROMIUM_USER_FLAGS
                ;;
        esac
    fi

    if [ "${DWM_DARK_THEME:-true}" = "true" ]; then
        case " ${CHROMIUM_USER_FLAGS:-} " in
            *" --force-dark-mode "*) ;;
            *)
                CHROMIUM_USER_FLAGS="${CHROMIUM_USER_FLAGS:+$CHROMIUM_USER_FLAGS }--force-dark-mode"
                export CHROMIUM_USER_FLAGS
                ;;
        esac
    fi

    # Confine umask 077 to subshell so child session processes keep standard umask
    (
        umask 077
        _age_disp_safe="$(printf '%s' "$DISPLAY" | tr '\r\n' '  ')"
        {
            printf '# Active dwm GPU & HiDPI stack snapshot for DISPLAY=%s\n' "$_age_disp_safe"
            printf 'export DISPLAY=%s\n' "$(sh_quote "$DISPLAY")"
            printf '%s\n' "$_age_script"
            if [ -n "${GPU_VIRGL_SOCKET:-}" ]; then
                printf 'export GPU_VIRGL_SOCKET=%s\n' "$(sh_quote "$GPU_VIRGL_SOCKET")"
            fi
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
    )
}

start_virgl_bridge() {
    _svb_cmd=""
    if [ -x "$GPU_STACK_BIN" ]; then
        _svb_cmd="$("$GPU_STACK_BIN" virgl-cmd --virgl-backend "${DWM_VIRGL_BACKEND:-auto}" 2>>"$LOG_FILE" || true)"
    fi

    if [ -z "$_svb_cmd" ]; then
        if command -v virgl_test_server_android >/dev/null 2>&1; then
            _svb_cmd="$(command -v virgl_test_server_android)"
        elif command -v virgl_test_server >/dev/null 2>&1; then
            _svb_cmd="$(command -v virgl_test_server)"
        else
            log "Warning: VirGL server binary not found"
            return 1
        fi
    fi

    # Pass --socket-path as discrete quoted arguments when socket differs from compiled default
    set -f
    # shellcheck disable=SC2086
    set -- $_svb_cmd
    set +f
    _svb_default_sock="$SYS_PREFIX/tmp/.virgl_test"
    if [ "$VIRGL_SOCKET" != "$_svb_default_sock" ]; then
        if "$1" -? 2>&1 | grep -q -- '--socket-path'; then
            set -- "$@" --socket-path "$VIRGL_SOCKET"
        fi
    fi

    rm -f "$VIRGL_SOCKET"
    log "Starting VirGL bridge: $* (VK_ICD=${VK_ICD_FILENAMES:-auto})"
    _svb_setsid=""
    command -v setsid >/dev/null 2>&1 && _svb_setsid="setsid"
    $_svb_setsid env -u LIBGL_ALWAYS_SOFTWARE -u GALLIUM_DRIVER -u MESA_LOADER_DRIVER_OVERRIDE \
        -u LIBGL_KOPPER_DISABLE -u EGL_LOG_LEVEL -u MESA_NO_ERROR -u MESA_EXTENSION_OVERRIDE \
        -u MESA_GL_VERSION_OVERRIDE -u MESA_GLSL_VERSION_OVERRIDE -u VTEST_SOCKET_NAME \
        "$@" >>"$LOG_FILE" 2>&1 </dev/null &
    VIRGL_PID=$!
    printf '%s\n' "$VIRGL_PID" >"$VIRGL_PID_FILE"

    _svb_i=0
    while [ "$_svb_i" -lt 30 ]; do
        if [ -S "$VIRGL_SOCKET" ] && kill -0 "$VIRGL_PID" 2>/dev/null; then
            log "VirGL bridge ready (pid $VIRGL_PID, socket $VIRGL_SOCKET)"
            return 0
        fi
        kill -0 "$VIRGL_PID" 2>/dev/null || break
        sleep_short 0.1
        _svb_i=$((_svb_i + 1))
    done

    log "Warning: VirGL bridge failed to create socket $VIRGL_SOCKET"
    terminate_pid "$VIRGL_PID" 10
    VIRGL_PID=""
    rm -f "$VIRGL_PID_FILE" "$VIRGL_SOCKET"
    return 1
}

stop_gpu_bridge() {
    if [ -r "$VIRGL_PID_FILE" ]; then
        _sgb_file_pid="$(read_pid_file "$VIRGL_PID_FILE")"
        [ -n "$_sgb_file_pid" ] && VIRGL_PID="$_sgb_file_pid"
    fi
    if [ -n "$VIRGL_PID" ]; then
        if command -v setsid >/dev/null 2>&1; then
            terminate_pgid "$VIRGL_PID" 10
        fi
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
        run_with_timeout 2 env PULSE_SERVER="unix:$PULSE_RUNTIME_PATH/native" pactl info >/dev/null 2>&1 || return 1
    fi
    return 0
}

kill_pulse_daemon() {
    _kpd_pid="$(read_pid_file "$PULSE_RUNTIME_PATH/pid")"
    _kpd_uid="$(id -u)"
    run_with_timeout 2 pulseaudio --kill >/dev/null 2>&1 || :

    _kpd_i=0
    while [ "$_kpd_i" -lt 20 ]; do
        _kpd_alive=0
        pulseaudio --check >/dev/null 2>&1 && _kpd_alive=1
        [ -n "$_kpd_pid" ] && kill -0 "$_kpd_pid" 2>/dev/null && _kpd_alive=1
        if command -v pgrep >/dev/null 2>&1 && pgrep -u "$_kpd_uid" -x pulseaudio >/dev/null 2>&1; then
            _kpd_alive=1
        fi
        if [ "$_kpd_alive" -eq 0 ]; then
            rm -f "$PULSE_RUNTIME_PATH/pid" "$PULSE_RUNTIME_PATH/native"
            return 0
        fi
        sleep_short 0.1
        _kpd_i=$((_kpd_i + 1))
    done

    if [ -n "$_kpd_pid" ] && kill -0 "$_kpd_pid" 2>/dev/null; then
        terminate_pid "$_kpd_pid" 10
    fi
    if command -v pkill >/dev/null 2>&1 && pgrep -u "$_kpd_uid" -x pulseaudio >/dev/null 2>&1; then
        pkill -TERM -u "$_kpd_uid" -x pulseaudio >/dev/null 2>&1 || :
        sleep_short 0.3
        pkill -KILL -u "$_kpd_uid" -x pulseaudio >/dev/null 2>&1 || :
    fi
    rm -f "$PULSE_RUNTIME_PATH/pid" "$PULSE_RUNTIME_PATH/native"
}

start_audio() {
    command -v pulseaudio >/dev/null 2>&1 || return 0

    export PULSE_RUNTIME_PATH="$XDG_RUNTIME_DIR/pulse"
    mkdir -p -m 0700 "$PULSE_RUNTIME_PATH"

    if pulse_is_healthy; then
        export PULSE_SERVER="unix:$PULSE_RUNTIME_PATH/native"
        log "Reusing healthy PulseAudio session ($PULSE_SERVER)"
        return 0
    fi

    if pulseaudio --check >/dev/null 2>&1 || \
       (command -v pgrep >/dev/null 2>&1 && pgrep -u "$(id -u)" -x pulseaudio >/dev/null 2>&1); then
        log "Detected unresponsive PulseAudio daemon; restarting cleanly..."
        kill_pulse_daemon
    fi

    log "Starting PulseAudio user session..."
    if pulseaudio --start --exit-idle-time=-1 >>"$LOG_FILE" 2>&1; then
        STARTED_PULSE=1
        _sa_i=0
        while [ "$_sa_i" -lt 30 ]; do
            pulse_is_healthy && break
            sleep_short 0.1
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
        if [ -n "$_ses_vpid" ]; then
            command -v setsid >/dev/null 2>&1 && terminate_pgid "$_ses_vpid" 10
            terminate_pid "$_ses_vpid" 10
        fi
        rm -f "$VIRGL_PID_FILE"
    fi

    if [ -f "$X11_PID_FILE" ]; then
        _ses_xpid="$(read_pid_file "$X11_PID_FILE")"
        if [ -n "$_ses_xpid" ]; then
            command -v setsid >/dev/null 2>&1 && terminate_pgid "$_ses_xpid" 15
            terminate_pid "$_ses_xpid" 15
        fi
        rm -f "$X11_PID_FILE"
    fi

    if [ -f "$LOGCAT_PID_FILE" ]; then
        _ses_lpid="$(read_pid_file "$LOGCAT_PID_FILE")"
        [ -n "$_ses_lpid" ] && terminate_pid "$_ses_lpid" 5
        rm -f "$LOGCAT_PID_FILE"
    fi

    if [ "$_ses_stopped" -eq 0 ] && command -v pgrep >/dev/null 2>&1 && command -v pkill >/dev/null 2>&1; then
        _ses_uid="$(id -u)"
        _ses_disp_re="(^|[[:space:]]):${DISPLAY_NUM}([[:space:]]|$)"
        if pgrep -u "$_ses_uid" -f '^([^[:space:]]*/)?virgl_test_server' >/dev/null 2>&1; then
            pkill -TERM -u "$_ses_uid" -f '^([^[:space:]]*/)?virgl_test_server' >/dev/null 2>&1 || :
            sleep_short 0.2
            pkill -KILL -u "$_ses_uid" -f '^([^[:space:]]*/)?virgl_test_server' >/dev/null 2>&1 || :
        fi
        if pgrep -u "$_ses_uid" -f "[c]om\.termux\.x11.*$_ses_disp_re" >/dev/null 2>&1 || \
           pgrep -u "$_ses_uid" -f "[t]ermux-x11.*$_ses_disp_re" >/dev/null 2>&1; then
            pkill -TERM -u "$_ses_uid" -f "[t]ermux-x11.*$_ses_disp_re" >/dev/null 2>&1 || :
            pkill -TERM -u "$_ses_uid" -f "[c]om\.termux\.x11.*$_ses_disp_re" >/dev/null 2>&1 || :
            sleep_short 0.2
            pkill -KILL -u "$_ses_uid" -f "[t]ermux-x11.*$_ses_disp_re" >/dev/null 2>&1 || :
            pkill -KILL -u "$_ses_uid" -f "[c]om\.termux\.x11.*$_ses_disp_re" >/dev/null 2>&1 || :
            stop_termux_x11_app
        elif [ "$_ses_force_app" -eq 1 ]; then
            stop_termux_x11_app
        fi
    elif [ "$_ses_force_app" -eq 1 ]; then
        stop_termux_x11_app
    fi

    # Remove stale supervisor lock if its owner is dead (when invoked via --stop)
    if [ "$_ses_force_app" -eq 1 ] && [ -d "$SUP_LOCK_DIR" ]; then
        _ses_lck_pid="$(read_pid_file "$SUP_LOCK_DIR/pid")"
        if [ -z "$_ses_lck_pid" ] || ! kill -0 "$_ses_lck_pid" 2>/dev/null; then
            rm -rf "$SUP_LOCK_DIR" 2>/dev/null || :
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

    if [ -z "$LOGCAT_PID" ] && [ -r "$LOGCAT_PID_FILE" ]; then
        LOGCAT_PID="$(read_pid_file "$LOGCAT_PID_FILE")"
    fi
    if [ -n "$LOGCAT_PID" ]; then
        terminate_pid "$LOGCAT_PID" 5
        LOGCAT_PID=""
    fi
    [ -n "$APP_WATCHER_PID" ] && terminate_pid "$APP_WATCHER_PID" 5
    APP_WATCHER_PID=""

    if [ -z "$SESSION_PID" ] && [ -r "$PGID_FILE" ]; then
        SESSION_PID="$(read_pid_file "$PGID_FILE")"
    fi
    if [ -n "$SESSION_PID" ]; then
        if kill -0 "$SESSION_PID" 2>/dev/null || kill -0 "-$SESSION_PID" 2>/dev/null; then
            if command -v setsid >/dev/null 2>&1; then
                kill -TERM "-$SESSION_PID" "$SESSION_PID" 2>/dev/null || :
                if ! wait_pgid_exit "$SESSION_PID" 30; then
                    log "Force-stopping remaining session process group -$SESSION_PID..."
                    kill -KILL "-$SESSION_PID" "$SESSION_PID" 2>/dev/null || :
                    wait_pgid_exit "$SESSION_PID" 5 || :
                fi
            else
                kill -TERM "$SESSION_PID" 2>/dev/null || :
                if ! wait_pid_exit "$SESSION_PID" 25; then
                    log "Force-stopping remaining session process $SESSION_PID..."
                    kill -KILL "$SESSION_PID" 2>/dev/null || :
                fi
            fi
        fi
        SESSION_PID=""
    fi
    [ -n "$SESSION_WATCHER_PID" ] && terminate_pid "$SESSION_WATCHER_PID" 5
    SESSION_WATCHER_PID=""

    stop_gpu_bridge

    stop_termux_x11_app
    if [ -z "$X11_PID" ] && [ -r "$X11_PID_FILE" ]; then
        X11_PID="$(read_pid_file "$X11_PID_FILE")"
    fi
    if [ -n "$X11_PID" ]; then
        command -v setsid >/dev/null 2>&1 && terminate_pgid "$X11_PID" 15
        terminate_pid "$X11_PID" 15
        X11_PID=""
    fi
    [ -n "$X11_WATCHER_PID" ] && terminate_pid "$X11_WATCHER_PID" 5
    X11_WATCHER_PID=""

    stop_audio

    exec 3>&- 2>/dev/null || :
    rm -f "$SOCKET_FILE" "$LOCK_FILE" "$PID_FILE" "$PGID_FILE" \
          "$X11_PID_FILE" "$LOGCAT_PID_FILE" "$VIRGL_PID_FILE" "$GPU_ENV_FILE" "$X11_PROFILE_FILE" \
          "$EVENT_FIFO" "$APP_LOG_FIFO" "$CLIP_SOCKET" "$XDG_RUNTIME_DIR/keyring/control"
    release_supervisor_lock
    log "Session stopped cleanly."
}

# ---------------------------------------------------------------------------
# Inner X11 / D-Bus session (delegated to shared ~/bin/dwm-session)
# ---------------------------------------------------------------------------
run_session_inner() {
    if [ -z "${DWM_EFFECTIVE_DPI:-}" ] || [ -z "${XCURSOR_SIZE:-}" ]; then
        resolve_display_scaling
    fi
    export SLSTATUS_BIN CLIPBOARD_BIN DWM_START_KEYRING
    export DWM_START_CLIP_DAEMON="1"
    log "Starting dwm-session (DISPLAY=$DISPLAY, GPU=${GPU_STACK_BACKEND:-unknown}, DBUS=${DBUS_SESSION_BUS_ADDRESS:-none}, PULSE=${PULSE_SERVER:-none})..."
    if [ -x "$DWM_SESSION_BIN" ]; then
        exec "$DWM_SESSION_BIN"
    fi
    exec dwm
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
            command -v pactl >/dev/null 2>&1 && _ss_sink="$(run_with_timeout 2 env PULSE_SERVER="unix:$PULSE_RUNTIME_PATH/native" pactl get-default-sink 2>/dev/null || true)"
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
    if [ -f "$GPU_ENV_FILE" ] && [ ! -L "$GPU_ENV_FILE" ] && [ -O "$GPU_ENV_FILE" ] && [ -r "$GPU_ENV_FILE" ]; then
        # shellcheck disable=SC1090
        . "$GPU_ENV_FILE"
    else
        eval "$("$GPU_STACK_BIN" env --mode "${DWM_GPU_MODE:-auto}" --virgl-backend "${DWM_VIRGL_BACKEND:-auto}")"
    fi
    exec "$GPU_STACK_BIN" audit
}

# ---------------------------------------------------------------------------
# Termux:X11 preferences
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
            [ -d "$XDG_RUNTIME_DIR" ] && printf '%s\n' "$_cxp_prof" >"$X11_PROFILE_FILE" 2>/dev/null || :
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

    termux-x11-preference \
        "displayResolutionMode:native" \
        "displayStretch:false" \
        "fullscreen:${DWM_FULLSCREEN}" \
        "hideCutout:true" \
        "clipboardEnable:true" \
        "showAdditionalKbd:false" \
        "additionalKbdVisible:false" \
        "enableAccessibilityServiceAutomatically:false" \
        "notificationButton1Action:exit" >/dev/null 2>&1 || \
        log "Warning: failed to apply one or more termux-x11 preferences"
}

# ---------------------------------------------------------------------------
# Main entrypoint
# ---------------------------------------------------------------------------
main() {
    _m_keep_log=0
    _m_action="run"

    while [ $# -gt 0 ]; do
        case "$1" in
            -h|--help)     usage; exit 0 ;;
            -p|--profile)
                [ $# -ge 2 ] || die "--profile requires a profile name"
                DWM_X11_PROFILE="$2"
                export DWM_X11_PROFILE
                shift 2
                ;;
            --profiles)    _m_action="profiles"; shift ;;
            --apply-prefs) _m_action="apply-prefs"; shift ;;
            -s|--status)   _m_action="status"; shift ;;
            -a|--audit)    _m_action="audit"; shift ;;
            -k|--stop)     _m_action="stop"; shift ;;
            -b|--bg)       _m_action="bg"; shift ;;
            --_bg)         _m_keep_log=1; _m_action="run"; shift ;;
            --_session)    _m_action="session"; shift ;;
            *)             die "unknown option: $1 (use --help)" ;;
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
            [ "$DWM_FULLSCREEN_EXPLICIT" -eq 1 ] && export DWM_FULLSCREEN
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

    [ "$_m_keep_log" -eq 0 ] && : >"$LOG_FILE"

    log "Initializing dwm session on $DISPLAY (supervisor pid $$)..."

    acquire_supervisor_lock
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

    rm -f "$EVENT_FIFO"
    mkfifo -m 0600 "$EVENT_FIFO"
    exec 3<>"$EVENT_FIFO"

    _m_x11_start_ts="$(date '+%m-%d %H:%M:%S.000')"
    (
        if command -v setsid >/dev/null 2>&1; then
            setsid termux-x11 "$DISPLAY" -br -noreset -nolisten tcp -dpi "$X11_DPI" >>"$LOG_FILE" 2>&1 </dev/null 3>&- &
        else
            termux-x11 "$DISPLAY" -br -noreset -nolisten tcp -dpi "$X11_DPI" >>"$LOG_FILE" 2>&1 </dev/null 3>&- &
        fi
        _xw_pid=$!
        printf '%s\n' "$_xw_pid" >"$X11_PID_FILE"
        trap 'kill -TERM "-$_xw_pid" "$_xw_pid" 2>/dev/null || :' TERM INT HUP
        _xw_rc=0
        wait "$_xw_pid" || _xw_rc=$?
        printf 'x11 %s\n' "$_xw_rc" >&3
    ) >>"$LOG_FILE" 2>&1 </dev/null &
    X11_WATCHER_PID=$!

    _m_ready=0
    _m_i=0
    while [ "$_m_i" -lt 80 ]; do
        if [ -S "$SOCKET_FILE" ] && [ -s "$X11_PID_FILE" ]; then
            _m_ready=1
            break
        fi
        kill -0 "$X11_WATCHER_PID" 2>/dev/null || break
        sleep_short 0.1
        _m_i=$((_m_i + 1))
    done

    X11_PID="$(read_pid_file "$X11_PID_FILE")"
    if [ "$_m_ready" -ne 1 ]; then
        log "ERROR: Termux:X11 failed to create $SOCKET_FILE"
        [ "$_m_keep_log" -eq 0 ] && cat "$LOG_FILE" >&2
        exit 1
    fi

    # Pipe-backed watcher (avoids FIFO write-end EOF deadlock if logcat exits)
    if [ "$DWM_EXIT_ON_APP_CLOSE" = "true" ] && [ -n "$X11_PID" ] && \
       command -v logcat >/dev/null 2>&1; then
        rm -f "$LOGCAT_PID_FILE"
        (
            _aw_connected=0
            _aw_nulls=0
            {
                logcat --pid="$X11_PID" -T "$_m_x11_start_ts" -v raw -s gles-renderer:D 2>/dev/null </dev/null 3>&- &
                _aw_lpid=$!
                printf '%s\n' "$_aw_lpid" >"$LOGCAT_PID_FILE"
                trap 'kill -TERM "$_aw_lpid" 2>/dev/null || :; exit 0' TERM INT HUP
                wait "$_aw_lpid" 2>/dev/null || :
            } | while IFS= read -r _aw_line; do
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
            done
        ) >>"$LOG_FILE" 2>&1 </dev/null &
        APP_WATCHER_PID=$!
    fi

    sleep_short 0.2
    configure_x11_preferences
    if [ "${DWM_NO_ACTIVITY_LAUNCH:-0}" != "1" ] && command -v am >/dev/null 2>&1; then
        am start --user "$ANDROID_USER_ID" -n com.termux.x11/com.termux.x11.MainActivity >/dev/null 2>&1 || :
    fi

    (
        _sw_setsid=""
        command -v setsid >/dev/null 2>&1 && _sw_setsid="setsid"
        if command -v dbus-run-session >/dev/null 2>&1; then
            $_sw_setsid dbus-run-session -- "$SCRIPT_PATH" --_session >>"$LOG_FILE" 2>&1 </dev/null 3>&- &
        else
            log "Warning: dbus-run-session not found; starting without D-Bus"
            $_sw_setsid "$SCRIPT_PATH" --_session >>"$LOG_FILE" 2>&1 </dev/null 3>&- &
        fi
        _sw_pid=$!
        printf '%s\n' "$_sw_pid" >"$PGID_FILE"
        trap 'kill -TERM "-$_sw_pid" "$_sw_pid" 2>/dev/null || :' TERM INT HUP
        _sw_rc=0
        wait "$_sw_pid" || _sw_rc=$?
        printf 'session %s\n' "$_sw_rc" >&3
    ) >>"$LOG_FILE" 2>&1 </dev/null &
    SESSION_WATCHER_PID=$!

    _m_j=0
    while [ "$_m_j" -lt 20 ]; do
        if [ -s "$PGID_FILE" ]; then
            SESSION_PID="$(read_pid_file "$PGID_FILE")"
            break
        fi
        sleep_short 0.05
        _m_j=$((_m_j + 1))
    done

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
