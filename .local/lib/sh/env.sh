# ~/.local/lib/sh/env.sh
# Shared strictly POSIX sh environment, platform detection, and utility library.
# Safe to source from interactive shells (.profile/.bashrc/.zshrc) and scripts.
# No bashisms; avoids leaking temporary variables into interactive shells.

dots_detect_os() {
	if [ -n "${TERMUX_VERSION:-}" ] || [ -d /data/data/com.termux/files/usr ]; then
		printf 'termux\n'
		return 0
	fi
	_ddo_u="$(uname -s 2>/dev/null | tr '[:upper:]' '[:lower:]' || printf 'posix')"
	case "$_ddo_u" in
		linux)
			if [ -e /etc/NIXOS ]; then
				printf 'nixos\n'
			else
				printf 'linux\n'
			fi
			;;
		*)
			printf '%s\n' "$_ddo_u"
			;;
	esac
	unset _ddo_u
}

dots_os_family() {
	case "$(dots_detect_os)" in
		termux) printf 'termux\n' ;;
		*bsd*|dragonfly) printf 'bsd\n' ;;
		darwin) printf 'darwin\n' ;;
		*) printf 'linux\n' ;;
	esac
}

dots_detect_prefix() {
	if [ -n "${PREFIX:-}" ] && [ -d "$PREFIX" ]; then
		printf '%s\n' "$PREFIX"
	elif [ "$(dots_detect_os)" = "termux" ] && [ -d /data/data/com.termux/files/usr ]; then
		printf '/data/data/com.termux/files/usr\n'
	elif [ "$(dots_os_family)" = "bsd" ] && [ -d /usr/local ]; then
		printf '/usr/local\n'
	elif [ -d /usr/X11R6 ] && [ "$(dots_detect_os)" = "openbsd" ]; then
		printf '/usr/X11R6\n'
	else
		printf '/usr\n'
	fi
}

dots_detect_tmpdir() {
	_ddt_prefix="${1:-$(dots_detect_prefix)}"
	if [ -n "${TMPDIR:-}" ] && [ -d "$TMPDIR" ] && [ -w "$TMPDIR" ]; then
		printf '%s\n' "$TMPDIR"
	elif [ -d "$_ddt_prefix/tmp" ] && [ -w "$_ddt_prefix/tmp" ]; then
		printf '%s\n' "$_ddt_prefix/tmp"
	else
		printf '/tmp\n'
	fi
	unset _ddt_prefix
}

# Prepend directories in argument order ahead of existing PATH, deduplicating
# and promoting them if they already appeared later in PATH.
dots_prepend_path() {
	_dpp_new=""
	for _dpp_d in "$@"; do
		[ -n "$_dpp_d" ] || continue
		case ":$_dpp_new:" in
			*":$_dpp_d:"*) ;;
			*) _dpp_new="${_dpp_new:+$_dpp_new:}$_dpp_d" ;;
		esac
	done

	_dpp_old_ifs="$IFS"
	IFS=:
	set -f
	for _dpp_d in ${PATH:-}; do
		[ -n "$_dpp_d" ] || continue
		case ":$_dpp_new:" in
			*":$_dpp_d:"*) ;;
			*) _dpp_new="${_dpp_new:+$_dpp_new:}$_dpp_d" ;;
		esac
	done
	set +f
	IFS="$_dpp_old_ifs"

	PATH="$_dpp_new"
	export PATH
	unset _dpp_new _dpp_d _dpp_old_ifs
}

dots_init_xdg() {
	export XDG_CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"
	export XDG_CACHE_HOME="${XDG_CACHE_HOME:-$HOME/.cache}"
	export XDG_DATA_HOME="${XDG_DATA_HOME:-$HOME/.local/share}"
	export XDG_STATE_HOME="${XDG_STATE_HOME:-$HOME/.local/state}"

	_dix_prefix="$(dots_detect_prefix)"
	_dix_tmp="$(dots_detect_tmpdir "$_dix_prefix")"

	# Never accept world-writable shared /tmp or /var/tmp as XDG_RUNTIME_DIR
	_dix_need_rt=0
	case "${XDG_RUNTIME_DIR:-}" in
		""|/tmp|/tmp/|/var/tmp|/var/tmp/)
			_dix_need_rt=1
			;;
		*)
			if [ ! -d "$XDG_RUNTIME_DIR" ] || [ ! -w "$XDG_RUNTIME_DIR" ]; then
				_dix_need_rt=1
			fi
			;;
	esac

	if [ "$_dix_need_rt" -eq 1 ]; then
		_dix_uid="$(id -u 2>/dev/null || printf '0')"
		XDG_RUNTIME_DIR="${_dix_tmp%/}/runtime-${_dix_uid}"
		if [ ! -d "$XDG_RUNTIME_DIR" ]; then
			mkdir -p -m 0700 "$XDG_RUNTIME_DIR" 2>/dev/null || :
		fi
		chmod 700 "$XDG_RUNTIME_DIR" 2>/dev/null || :
	fi
	export XDG_RUNTIME_DIR

	# Prevent Python from dropping __pycache__ inside ~/bin
	export PYTHONDONTWRITEBYTECODE="${PYTHONDONTWRITEBYTECODE:-1}"

	unset _dix_prefix _dix_tmp _dix_need_rt _dix_uid
}

dots_init_env() {
	dots_prepend_path "$HOME/bin" "$HOME/.local/bin"
	dots_init_xdg
}

dots_sh_quote() {
	printf "'"
	printf '%s' "$1" | sed "s/'/'\\\\''/g"
	printf "'"
}

dots_read_pid() {
	if [ -r "$1" ]; then
		IFS= read -r _drp_val <"$1" || _drp_val=""
		printf '%s\n' "$_drp_val"
		unset _drp_val
	fi
}

# Portable temporary directory creator (never reuses predictable $$ paths)
dots_mktemp_dir() {
	_dmd_tag="${1:-dots}"
	_dmd_base="${2:-$(dots_detect_tmpdir)}"
	if command -v mktemp >/dev/null 2>&1; then
		mktemp -d "${_dmd_base%/}/${_dmd_tag}.XXXXXX"
		_dmd_rc=$?
		unset _dmd_tag _dmd_base
		return "$_dmd_rc"
	fi
	_dmd_i=0
	while [ "$_dmd_i" -lt 64 ]; do
		_dmd_cand="${_dmd_base%/}/${_dmd_tag}.$$.${_dmd_i}"
		if (umask 077 && mkdir "$_dmd_cand" 2>/dev/null); then
			printf '%s\n' "$_dmd_cand"
			unset _dmd_tag _dmd_base _dmd_i _dmd_cand
			return 0
		fi
		_dmd_i=$((_dmd_i + 1))
	done
	unset _dmd_tag _dmd_base _dmd_i _dmd_cand
	return 1
}

# Portable timeout wrapper (handles GNU, BusyBox, FreeBSD, and missing OpenBSD timeout)
_DOTS_TIMEOUT_MODE=""
dots_run_timeout() {
	_drt_sec="$1"
	shift
	if [ -z "$_DOTS_TIMEOUT_MODE" ]; then
		if ! command -v timeout >/dev/null 2>&1; then
			_DOTS_TIMEOUT_MODE="none"
		elif timeout -k 1 1 true >/dev/null 2>&1; then
			_DOTS_TIMEOUT_MODE="kill"
		elif timeout 1 true >/dev/null 2>&1; then
			_DOTS_TIMEOUT_MODE="basic"
		else
			_DOTS_TIMEOUT_MODE="none"
		fi
	fi
	case "$_DOTS_TIMEOUT_MODE" in
		kill)  timeout -k 1 "$_drt_sec" "$@" ;;
		basic) timeout "$_drt_sec" "$@" ;;
		*)     "$@" ;;
	esac
}

# Portable fractional sleep (strict POSIX sleep only guarantees integers)
_DOTS_FLOAT_SLEEP=""
dots_sleep() {
	_ds_dur="$1"
	case "$_ds_dur" in
		*[!0-9.]*|"") sleep 1; return 0 ;;
		*.*)
			if [ -z "$_DOTS_FLOAT_SLEEP" ]; then
				if sleep 0.01 >/dev/null 2>&1; then
					_DOTS_FLOAT_SLEEP="native"
				elif command -v python3 >/dev/null 2>&1; then
					_DOTS_FLOAT_SLEEP="python3"
				elif command -v perl >/dev/null 2>&1; then
					_DOTS_FLOAT_SLEEP="perl"
				else
					_DOTS_FLOAT_SLEEP="int"
				fi
			fi
			case "$_DOTS_FLOAT_SLEEP" in
				native)  sleep "$_ds_dur" ;;
				python3) python3 -c "import sys, time; time.sleep(float(sys.argv[1]))" "$_ds_dur" ;;
				perl)    perl -e 'select(undef, undef, undef, $ARGV[0])' "$_ds_dur" ;;
				*)       sleep 1 ;;
			esac
			;;
		*)
			sleep "$_ds_dur"
			;;
	esac
	unset _ds_dur
}

# Resolve canonical path without GNU readlink -f
dots_canonical_path() {
	_dcp_p="$1"
	_dcp_depth=0
	while [ -L "$_dcp_p" ] && [ "$_dcp_depth" -lt 20 ]; do
		_dcp_dir="$(CDPATH= cd -- "$(dirname -- "$_dcp_p")" 2>/dev/null && pwd -P)" || break
		_dcp_link="$(readlink "$_dcp_p" 2>/dev/null)" || break
		case "$_dcp_link" in
			/*) _dcp_p="$_dcp_link" ;;
			*)  _dcp_p="${_dcp_dir}/${_dcp_link}" ;;
		esac
		_dcp_depth=$((_dcp_depth + 1))
	done
	_dcp_dir="$(CDPATH= cd -- "$(dirname -- "$_dcp_p")" 2>/dev/null && pwd -P)" || {
		printf '%s\n' "$_dcp_p"
		unset _dcp_p _dcp_depth _dcp_dir _dcp_link
		return 0
	}
	printf '%s/%s\n' "${_dcp_dir%/}" "$(basename -- "$_dcp_p")"
	unset _dcp_p _dcp_depth _dcp_dir _dcp_link
}

# Shared HiDPI scaling resolver (single source of truth for termux-dwm.sh & termux-doctor.sh)
dots_resolve_display_scaling() {
	_rds_dpi=""
	_rds_scale=""
	_rds_reason=""

	if [ -n "${DWM_DPI:-}" ]; then
		case "$DWM_DPI" in
			*[!0-9]*|"") ;;
			*)
				if [ "$DWM_DPI" -ge 72 ] && [ "$DWM_DPI" -le 480 ]; then
					_rds_dpi="$DWM_DPI"
					_rds_scale="$(awk -v d="$_rds_dpi" 'BEGIN {
						out = sprintf("%.2f", d / 96.0);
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
		fi
	fi

	if [ -z "$_rds_dpi" ] && command -v getprop >/dev/null 2>&1; then
		_rds_lcd="$(getprop ro.sf.lcd_density 2>/dev/null | tr -d '\r' || true)"
		case "$_rds_lcd" in
			*[!0-9]*|"") _rds_lcd="" ;;
		esac
		if [ -n "$_rds_lcd" ]; then
			if [ "$_rds_lcd" -ge 400 ]; then
				_rds_scale="3"; _rds_dpi="288"
			elif [ "$_rds_lcd" -ge 220 ]; then
				_rds_scale="2"; _rds_dpi="192"
			elif [ "$_rds_lcd" -ge 170 ]; then
				_rds_scale="1.5"; _rds_dpi="144"
			else
				_rds_scale="1"; _rds_dpi="96"
			fi
			_rds_reason="auto from Android ro.sf.lcd_density=$_rds_lcd"
		fi
	fi

	if [ -z "$_rds_dpi" ]; then
		for _rds_xrf in "$HOME/.Xresources.local" "$HOME/.Xresources.platform" "$HOME/.Xresources"; do
			[ -r "$_rds_xrf" ] || continue
			_rds_xr="$(sed -n 's/^[[:space:]]*Xft\.dpi[[:space:]]*:[[:space:]]*\([0-9][0-9]*\).*/\1/p' "$_rds_xrf" | head -n 1)"
			if [ -n "$_rds_xr" ] && [ "$_rds_xr" -ge 72 ] && [ "$_rds_xr" -le 480 ]; then
				_rds_dpi="$_rds_xr"
				_rds_scale="$(awk -v d="$_rds_dpi" 'BEGIN {
					out = sprintf("%.2f", d / 96.0);
					sub(/\.?0+$/, "", out);
					print out;
				}')"
				_rds_reason="from $_rds_xrf Xft.dpi=$_rds_dpi"
				break
			fi
		done
	fi

	if [ -z "$_rds_dpi" ]; then
		_rds_scale="1"
		_rds_dpi="96"
		_rds_reason="default 1x (96 DPI)"
	fi

	DISPLAY_SCALE="$_rds_scale"
	X11_DPI="$_rds_dpi"
	DISPLAY_SCALE_REASON="$_rds_reason"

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

	GDK_SCALE="$_rds_gdk_scale"
	GDK_DPI_SCALE="$_rds_gdk_dpi_scale"
	QT_ENABLE_HIGHDPI_SCALING="1"
	QT_AUTO_SCREEN_SCALE_FACTOR="0"
	QT_SCALE_FACTOR="$DISPLAY_SCALE"
	QT_FONT_DPI="96"
	XCURSOR_SIZE="$_rds_cursor"
	DWM_EFFECTIVE_SCALE="$DISPLAY_SCALE"
	DWM_EFFECTIVE_DPI="$X11_DPI"

	unset _rds_dpi _rds_scale _rds_reason _rds_valid _rds_lcd _rds_xrf _rds_xr _rds_gdk_scale _rds_gdk_dpi_scale _rds_cursor
}
