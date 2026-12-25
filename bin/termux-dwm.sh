#!/data/data/com.termux/files/usr/bin/bash
set -u

# ---------------------------------------------------------------------------
# Paths & Linux XDG session environment
# ---------------------------------------------------------------------------
PREFIX="${PREFIX:-/data/data/com.termux/files/usr}"
SCRIPT_PATH="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/$(basename "${BASH_SOURCE[0]}")"

export PATH="$HOME/bin:$HOME/.local/bin:$PATH"
export TMPDIR="${TMPDIR:-$PREFIX/tmp}"
export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-$TMPDIR}"
export XDG_CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"
export XDG_CACHE_HOME="${XDG_CACHE_HOME:-$HOME/.cache}"
export XDG_DATA_HOME="${XDG_DATA_HOME:-$HOME/.local/share}"
export XDG_STATE_HOME="${XDG_STATE_HOME:-$HOME/.local/state}"

export XDG_SESSION_TYPE="x11"
export XDG_CURRENT_DESKTOP="dwm"
export DESKTOP_SESSION="dwm"

export LANG="${LANG:-en_US.UTF-8}"
export LC_CTYPE="${LC_CTYPE:-en_US.UTF-8}"

# Toolkit & tiling WM compatibility
export GDK_BACKEND="x11"
export QT_QPA_PLATFORM="xcb"
export SDL_VIDEODRIVER="x11"
export CLUTTER_BACKEND="x11"
export MOZ_ENABLE_WAYLAND="0"
export _JAVA_AWT_WM_NONREPARENTING="1"

# GPU acceleration (Zink / Turnip)
export MESA_LOADER_DRIVER_OVERRIDE="${MESA_LOADER_DRIVER_OVERRIDE:-zink}"
export TU_DEBUG="${TU_DEBUG:-noconform}"

DISPLAY_NUM="${DWM_DISPLAY:-0}"
export DISPLAY=":${DISPLAY_NUM}"

SOCKET_DIR="$TMPDIR/.X11-unix"
SOCKET_FILE="$SOCKET_DIR/X${DISPLAY_NUM}"
LOG_DIR="$XDG_STATE_HOME/dwm"
LOG_FILE="$LOG_DIR/session.log"
PID_FILE="$XDG_RUNTIME_DIR/dwm-session.pid"
SLSTATUS_BIN="${SLSTATUS_BIN:-$HOME/bin/termux-status}"

X11_PID=""
SESSION_PID=""
SLSTATUS_PID=""
STARTED_PULSE=0
CLEANED_UP=0

log() {
    printf '[%s] %s\n' "$(date '+%H:%M:%S')" "$1" >>"$LOG_FILE"
}

die() {
    printf 'dwm.sh: %s\n' "$1" >&2
    exit 1
}

usage() {
    cat <<'EOF'
Usage: dwm.sh [OPTION]

Start a managed Linux-style X11 + D-Bus + PulseAudio + slstatus + dwm session
on Termux:X11.

Options:
  -b, --bg      Launch the managed session detached in the background
  -k, --stop    Stop an active dwm / Termux:X11 session
  -h, --help    Show this help message
EOF
}

stop_existing_session() {
    if [ -f "$PID_FILE" ]; then
        local old_pid
        old_pid="$(cat "$PID_FILE" 2>/dev/null || true)"
        if [ -n "$old_pid" ] && [ "$old_pid" != "$$" ] && kill -0 "$old_pid" 2>/dev/null; then
            kill "$old_pid" 2>/dev/null || true
            sleep 0.2
        fi
        rm -f "$PID_FILE"
    fi

    pkill -f "$SLSTATUS_BIN" >/dev/null 2>&1 || true
    pkill -x "dwm" >/dev/null 2>&1 || true
    pkill -f "termux.x11" >/dev/null 2>&1 || true
    rm -f "$SOCKET_FILE"
}

start_audio() {
    if ! command -v pulseaudio >/dev/null 2>&1; then
        return 0
    fi
    export PULSE_RUNTIME_PATH="$XDG_RUNTIME_DIR/pulse"
    if ! pulseaudio --check >/dev/null 2>&1; then
        log "Starting PulseAudio user session..."
        if pulseaudio --start >>"$LOG_FILE" 2>&1; then
            STARTED_PULSE=1
            for _ in $(seq 1 20); do
                pulseaudio --check >/dev/null 2>&1 && break
                sleep 0.1
            done
        else
            log "Warning: PulseAudio failed to start"
        fi
    fi
    if [ -S "$PULSE_RUNTIME_PATH/native" ]; then
        export PULSE_SERVER="unix:$PULSE_RUNTIME_PATH/native"
    fi
}

cleanup() {
    [ "$CLEANED_UP" -eq 1 ] && return 0
    CLEANED_UP=1

    log "Shutting down dwm session..."
    [ -n "$SESSION_PID" ] && kill "$SESSION_PID" 2>/dev/null || true
    [ -n "$SLSTATUS_PID" ] && kill "$SLSTATUS_PID" 2>/dev/null || true
    pkill -f "$SLSTATUS_BIN" >/dev/null 2>&1 || true
    pkill -x "dwm" >/dev/null 2>&1 || true
    [ -n "$X11_PID" ] && kill "$X11_PID" 2>/dev/null || true
    pkill -f "termux.x11" >/dev/null 2>&1 || true
    if [ "$STARTED_PULSE" -eq 1 ]; then
        pulseaudio --kill >/dev/null 2>&1 || true
    fi
    rm -f "$SOCKET_FILE" "$PID_FILE"
    am force-stop com.termux.x11 >/dev/null 2>&1 || true
}

run_session_inner() {
    # Standard Linux X11 session hooks
    if [ -f "$HOME/.xprofile" ]; then
        # shellcheck disable=SC1091
        . "$HOME/.xprofile"
    fi

    if command -v xrdb >/dev/null 2>&1 && [ -f "$HOME/.Xresources" ]; then
        xrdb -merge "$HOME/.Xresources" >>"$LOG_FILE" 2>&1 || true
    fi

    # Start slstatus status bar
    if [ -x "$SLSTATUS_BIN" ]; then
        log "Starting slstatus..."
        "$SLSTATUS_BIN" >>"$LOG_FILE" 2>&1 &
        SLSTATUS_PID=$!
    elif command -v slstatus >/dev/null 2>&1; then
        log "Starting slstatus from PATH..."
        slstatus >>"$LOG_FILE" 2>&1 &
        SLSTATUS_PID=$!
    fi

    # Optional user autostart script (standard dwm convention)
    if [ -x "$XDG_CONFIG_HOME/dwm/autostart.sh" ]; then
        log "Running $XDG_CONFIG_HOME/dwm/autostart.sh..."
        "$XDG_CONFIG_HOME/dwm/autostart.sh" >>"$LOG_FILE" 2>&1 &
    fi

    trap '[ -n "$SLSTATUS_PID" ] && kill "$SLSTATUS_PID" 2>/dev/null || true' EXIT INT TERM HUP

    log "Starting dwm (DBUS=${DBUS_SESSION_BUS_ADDRESS:-none})..."
    dwm >>"$LOG_FILE" 2>&1
    local status=$?
    log "dwm exited with status $status"
    return "$status"
}

main() {
    case "${1:-}" in
        -h|--help)
            usage
            exit 0
            ;;
        -k|--stop)
            stop_existing_session
            am force-stop com.termux.x11 >/dev/null 2>&1 || true
            exit 0
            ;;
        -b|--bg)
            mkdir -p "$LOG_DIR"
            nohup "$SCRIPT_PATH" >>"$LOG_FILE" 2>&1 </dev/null &
            printf 'dwm session started in background (pid %s, log: %s)\n' "$!" "$LOG_FILE"
            exit 0
            ;;
        --_session)
            run_session_inner
            exit $?
            ;;
        "")
            ;;
        *)
            die "unknown option: $1 (use --help)"
            ;;
    esac

    command -v termux-x11 >/dev/null 2>&1 || die "'termux-x11' not found in PATH"
    command -v dwm >/dev/null 2>&1 || die "'dwm' not found in PATH"

    mkdir -p "$XDG_RUNTIME_DIR" "$XDG_CONFIG_HOME" "$XDG_CACHE_HOME" \
             "$XDG_DATA_HOME" "$XDG_STATE_HOME" "$LOG_DIR" "$SOCKET_DIR"
    chmod 700 "$XDG_RUNTIME_DIR" 2>/dev/null || true

    : >"$LOG_FILE"
    log "Initializing dwm Linux session on $DISPLAY..."

    stop_existing_session
    printf '%s\n' "$$" >"$PID_FILE"
    trap cleanup EXIT INT TERM HUP

    start_audio

    # Start X11 server with black root background (-br)
    termux-x11 "$DISPLAY" -br >>"$LOG_FILE" 2>&1 &
    X11_PID=$!

    am start --user 0 -n com.termux.x11/com.termux.x11.MainActivity >/dev/null 2>&1 || true

    # Wait for X11 socket and confirm server is still alive
    local ready=0
    for _ in $(seq 1 80); do
        if [ -S "$SOCKET_FILE" ]; then
            ready=1
            break
        fi
        if ! kill -0 "$X11_PID" 2>/dev/null; then
            break
        fi
        sleep 0.1
    done

    if [ "$ready" -ne 1 ]; then
        log "ERROR: Termux:X11 failed to create $SOCKET_FILE"
        cat "$LOG_FILE" >&2
        exit 1
    fi

    sleep 0.3

    if command -v termux-x11-preference >/dev/null 2>&1; then
        termux-x11-preference \
            "displayResolutionMode"="native" \
            "showAdditionalKbd"="false" \
            "fullscreen"="false" \
            "hideCutout"="true" \
            "enableAccessibilityServiceAutomatically"="false" >/dev/null 2>&1 || true
    fi

    if command -v dbus-run-session >/dev/null 2>&1; then
        dbus-run-session -- "$SCRIPT_PATH" --_session &
        SESSION_PID=$!
        wait "$SESSION_PID"
    else
        log "Warning: dbus-run-session not found; starting without D-Bus"
        run_session_inner &
        SESSION_PID=$!
        wait "$SESSION_PID"
    fi
}

main "$@"
