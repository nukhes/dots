#!/bin/sh
set -eu

export PATH="$HOME/bin:$HOME/.local/bin:$PATH"

log() { printf '\033[1;32m==>\033[0m %s\n' "$1"; }
warn() { printf 'bootstrap: warning: %s\n' "$1" >&2; }
die() { printf 'bootstrap: %s\n' "$1" >&2; exit 1; }

run_pkg_cmd() {
	[ -n "$1" ] || return 0
	_cmd="$1"
	if [ "$DISTRO" != termux ] && [ "$(id -u)" -ne 0 ]; then
		case "$_cmd" in
			"apk "*|"apt-get "*|"apt "*|"pacman "*|"dnf "*|"xbps-install "*|"pkg "*)
				if command -v doas >/dev/null 2>&1; then
					_cmd="doas $_cmd"
				elif command -v sudo >/dev/null 2>&1; then
					_cmd="sudo $_cmd"
				fi
				;;
		esac
	fi
	log "$_cmd"
	sh -ec "$_cmd"
}

detect_distro() {
	if [ -r /etc/os-release ]; then
		sed -n 's/^ID=//p' /etc/os-release | tr -d "\"'" | head -n 1
	elif [ -n "${TERMUX_VERSION:-}" ] || [ -d /data/data/com.termux/files/usr ]; then
		printf 'termux\n'
	else
		uname -s | tr '[:upper:]' '[:lower:]'
	fi
}

EXPLICIT_DISTRO="${1:-}"
DISTRO="${EXPLICIT_DISTRO:-$(detect_distro)}"
PKG_FILE="$HOME/.local/share/package-manager/$DISTRO"
[ -n "$DISTRO" ] || die "cannot detect distro"

if [ "$DISTRO" = termux ] && [ ! -e "$HOME/storage" ] && command -v termux-setup-storage >/dev/null 2>&1; then
	log "storage"
	termux-setup-storage
fi

if [ -f "$PKG_FILE" ]; then
	{
		IFS= read -r UPDATE_CMD || :
		IFS= read -r UPGRADE_CMD || :
		IFS= read -r INSTALL_CMD || :
		PKGS=
		while read -r pkg || [ -n "$pkg" ]; do
			case "$pkg" in ""|\#*) continue ;; esac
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

if [ "$DISTRO" != alpine ] && ! command -v agy >/dev/null 2>&1; then
	if command -v curl >/dev/null 2>&1 && command -v bash >/dev/null 2>&1; then
		log "antigravity"
		AGY_SH=$(curl -fsSL https://antigravity.google/cli/install.sh)
		printf '%s\n' "$AGY_SH" \
			| sed 's/"[$]BINARY_PATH" install/"$BINARY_PATH" install --skip-path/g' \
			| bash
	else
		warn "skipping antigravity CLI install (requires curl and bash)"
	fi
fi

SSH_KEY="$HOME/.ssh/id_ed25519"
if [ ! -f "$SSH_KEY" ] && command -v ssh-keygen >/dev/null 2>&1; then
	log "ssh key"
	mkdir -p "$HOME/.ssh" && chmod 700 "$HOME/.ssh"
	ssh-keygen -t ed25519 -N "" -f "$SSH_KEY" >/dev/null
fi

for f in "$HOME/bin"/*; do
	[ -f "$f" ] || continue
	chmod +x "$f"
done

if [ -x "$HOME/bin/suckless" ] && [ -d "$HOME/src/suckless" ]; then
	log "suckless (dwm, dmenu, st, slstatus)"
	"$HOME/bin/suckless" install
fi

log "done"
