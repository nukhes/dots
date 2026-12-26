#!/bin/sh
# bootstrap.sh: Cross-Unix POSIX dotfiles bootstrapper.
set -eu

# shellcheck disable=SC1091
[ -r "$HOME/.local/lib/sh/env.sh" ] && . "$HOME/.local/lib/sh/env.sh"
if command -v dots_init_env >/dev/null 2>&1; then
	dots_init_env
else
	export PATH="$HOME/bin:$HOME/.local/bin:$PATH"
fi

OPT_WITH_AGY="${BOOTSTRAP_INSTALL_AGY:-0}"
OPT_GEN_SSH="${BOOTSTRAP_GEN_SSH:-0}"
EXPLICIT_DISTRO=""

log() { printf '\033[1;32m==>\033[0m %s\n' "$1"; }
warn() { printf 'bootstrap: warning: %s\n' "$1" >&2; }
die() { printf 'bootstrap: %s\n' "$1" >&2; exit 1; }

usage() {
	cat <<EOF
Usage: bootstrap.sh [OPTIONS] [DISTRO]

Bootstrap packages, platform overlays, permissions, and suckless tools.

Options:
  --with-agy       Opt-in install of Antigravity CLI (Linux/Termux glibc only)
  --gen-ssh-key    Generate ~/.ssh/id_ed25519 interactively if absent
  -h, --help       Show this help message
EOF
}

run_pkg_cmd() {
	[ -n "$1" ] || return 0
	_cmd="$1"
	log "$_cmd"
	if [ "$DISTRO" != termux ] && [ "$(id -u)" -ne 0 ]; then
		case "$_cmd" in
			"apk "*|"apt-get "*|"apt "*|"pacman "*|"dnf "*|"zypper "*|"xbps-install "*|"pkg "*|"pkg_add "*)
				if command -v doas >/dev/null 2>&1; then
					doas sh -ec "$_cmd"
					return $?
				elif command -v sudo >/dev/null 2>&1; then
					sudo sh -ec "$_cmd"
					return $?
				fi
				;;
		esac
	fi
	sh -ec "$_cmd"
}

detect_distro() {
	if [ -e /etc/NIXOS ]; then
		printf 'nixos\n'
	elif [ -r /etc/os-release ]; then
		sed -n 's/^ID=//p' /etc/os-release | tr -d "\"'\r" | head -n 1
	elif [ -n "${TERMUX_VERSION:-}" ] || [ -d /data/data/com.termux/files/usr ]; then
		printf 'termux\n'
	else
		uname -s | tr '[:upper:]' '[:lower:]'
	fi
}

while [ $# -gt 0 ]; do
	case "$1" in
		--with-agy)    OPT_WITH_AGY=1; shift ;;
		--gen-ssh-key) OPT_GEN_SSH=1; shift ;;
		-h|--help)     usage; exit 0 ;;
		-*)            die "unknown option: $1" ;;
		*)             EXPLICIT_DISTRO="$1"; shift ;;
	esac
done

DISTRO="${EXPLICIT_DISTRO:-$(detect_distro)}"
PKG_FILE="${XDG_DATA_HOME:-$HOME/.local/share}/package-manager/$DISTRO"
[ -n "$DISTRO" ] || die "cannot detect distro"

if [ "$DISTRO" = termux ] && [ ! -e "$HOME/storage" ] && command -v termux-setup-storage >/dev/null 2>&1; then
	log "storage"
	termux-setup-storage
fi

if [ "$DISTRO" = nixos ]; then
	log "NixOS detected: skipping imperative package installation (manage packages declaratively)"
elif [ -f "$PKG_FILE" ]; then
	UPDATE_CMD=""
	UPGRADE_CMD=""
	INSTALL_CMD=""
	PKGS=""
	{
		IFS= read -r UPDATE_CMD || :
		IFS= read -r UPGRADE_CMD || :
		IFS= read -r INSTALL_CMD || :
		UPDATE_CMD="$(printf '%s' "$UPDATE_CMD" | tr -d '\r')"
		UPGRADE_CMD="$(printf '%s' "$UPGRADE_CMD" | tr -d '\r')"
		INSTALL_CMD="$(printf '%s' "$INSTALL_CMD" | tr -d '\r')"
		while IFS= read -r pkg || [ -n "$pkg" ]; do
			pkg="$(printf '%s' "$pkg" | tr -d '\r')"
			pkg="${pkg%%#*}"
			pkg="${pkg#"${pkg%%[! 	]*}"}"
			pkg="${pkg%"${pkg##*[! 	]}"}"
			[ -n "$pkg" ] || continue
			case "$pkg" in
				*[!A-Za-z0-9.+:@/_-]*)
					die "unsafe package token in $PKG_FILE: '$pkg'"
					;;
			esac
			PKGS="${PKGS:+$PKGS }$pkg"
		done
	} < "$PKG_FILE"

	run_pkg_cmd "$UPDATE_CMD"
	run_pkg_cmd "$UPGRADE_CMD"
	if [ -n "$PKGS" ] && [ -n "$INSTALL_CMD" ]; then
		case "$INSTALL_CMD" in
			*"<PACKAGES>"*) CMD=${INSTALL_CMD%%"<PACKAGES>"*}$PKGS${INSTALL_CMD#*"<PACKAGES>"} ;;
			*) CMD="$INSTALL_CMD $PKGS" ;;
		esac
		run_pkg_cmd "$CMD"
	fi
elif [ -n "$EXPLICIT_DISTRO" ]; then
	die "missing $PKG_FILE"
else
	warn "no package manifest for '$DISTRO' ($PKG_FILE); skipping OS package installation"
fi

# Deploy OS-specific dotfile overlays
if [ -x "$HOME/bin/dots-apply" ]; then
	log "platform overlay (dots-apply)"
	"$HOME/bin/dots-apply" --force
fi

# Ensure common non-symlink scripts in ~/bin and boot scripts have owner +x
for _f in "$HOME/bin"/*; do
	[ -f "$_f" ] && [ ! -L "$_f" ] || continue
	chmod u+x "$_f"
done
[ -f "$HOME/.termux/boot/start-sshd" ] && chmod u+x "$HOME/.termux/boot/start-sshd" 2>/dev/null || :

# Opt-in Antigravity CLI install (only on supported glibc Linux / Termux)
_agy_cmd="$(command -v agy 2>/dev/null || :)"
if [ "$OPT_WITH_AGY" = "1" ] && { [ -z "$_agy_cmd" ] || { [ "$_agy_cmd" = "$HOME/bin/agy" ] && [ ! -x "$HOME/.local/bin/agy" ]; }; }; then
	_is_musl=0
	if command -v ldd >/dev/null 2>&1 && ldd --version 2>&1 | grep -qi musl; then
		_is_musl=1
	fi
	case "$DISTRO" in
		alpine|nixos|*bsd*|darwin)
			warn "skipping antigravity CLI install (unsupported platform: $DISTRO)"
			;;
		*)
			if [ "$_is_musl" -eq 1 ]; then
				warn "skipping antigravity CLI install (musl libc detected)"
			elif command -v curl >/dev/null 2>&1 && command -v bash >/dev/null 2>&1; then
				log "antigravity (opt-in)"
				_agy_dir="$(dots_mktemp_dir "bootstrap-agy" 2>/dev/null || mktemp -d)"
				_agy_raw="$_agy_dir/install.sh"
				_agy_patched="$_agy_dir/install-patched.sh"
				if curl --proto '=https' --tlsv1.2 -fsSL https://antigravity.google/cli/install.sh -o "$_agy_raw"; then
					if [ -n "${AGY_INSTALL_SHA256:-}" ] && command -v sha256sum >/dev/null 2>&1; then
						printf '%s  %s\n' "$AGY_INSTALL_SHA256" "$_agy_raw" | sha256sum -c - || {
							rm -rf "$_agy_dir"
							die "antigravity installer SHA-256 verification failed"
						}
					fi
					sed 's/"[$]BINARY_PATH" install/"$BINARY_PATH" install --skip-path/g' "$_agy_raw" >"$_agy_patched"
					if cmp -s "$_agy_raw" "$_agy_patched"; then
						warn "antigravity installer pattern changed; running unmodified script may alter shell rc files"
					fi
					bash "$_agy_patched"
				else
					warn "failed to download antigravity CLI installer"
				fi
				rm -rf "$_agy_dir"
			else
				warn "skipping antigravity CLI install (requires curl and bash)"
			fi
			;;
	esac
fi

# Opt-in SSH key generation (never silently creates an empty-passphrase key)
SSH_KEY="$HOME/.ssh/id_ed25519"
if [ "$OPT_GEN_SSH" = "1" ] && [ ! -f "$SSH_KEY" ] && command -v ssh-keygen >/dev/null 2>&1; then
	log "ssh key (interactive passphrase recommended)"
	mkdir -p -m 0700 "$HOME/.ssh"
	ssh-keygen -t ed25519 -f "$SSH_KEY"
fi

if [ -x "$HOME/bin/suckless" ] && [ -d "$HOME/src/suckless" ]; then
	if "$HOME/bin/suckless" probe 2>/dev/null | grep -q 'Core X11/Xft:[[:space:]]*OK'; then
		log "suckless (dwm, dmenu, st, slstatus)"
		"$HOME/bin/suckless" install
	else
		warn "skipping suckless build (X11/Xft headers not available in current environment)"
	fi
fi

log "done"
