#!/bin/sh
set -eu

DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)

# This is the default Google Antigravity install script, it will be used for all Linux Distros except Termux
AGY_INSTALL_SCRIPT="https://antigravity.google/cli/install.sh"

log() { printf '\033[1;32m==>\033[0m %s\n' "$1"; }
die() { printf 'boot: %s\n' "$1" >&2; exit 1; }
run() { [ -n "$1" ] || return 0; log "$1"; sh -ec "$1"; }

detect_distro() {
	if [ -r /etc/os-release ]; then
		sed -n 's/^ID=//p' /etc/os-release | tr -d "\"'" | head -n 1
	elif [ -n "${TERMUX_VERSION:-}" ] || [ -d /data/data/com.termux/files/usr ]; then
		printf 'termux\n'
		AGY_INSTALL_SCRIPT="https://raw.githubusercontent.com/wallentx/antigravity-cli-termux/dev/install.sh"
	else
		uname -s | tr '[:upper:]' '[:lower:]'
	fi
}

DISTRO=${1:-$(detect_distro)}
PKG_FILE="$HOME/.local/share/package-manager/$DISTRO"

[ -n "$DISTRO" ] || die "cannot detect distro"
[ -f "$PKG_FILE" ] || die "missing $PKG_FILE"

# Termux storage setup
if [ "$DISTRO" = termux ] && [ ! -e "$HOME/storage" ]; then
	log "storage"
	termux-setup-storage
fi

# Install base packages
{
	IFS= read -r UPDATE_CMD || :
	IFS= read -r UPGRADE_CMD || :
	IFS= read -r INSTALL_CMD || :
	PKGS=
	while read -r pkg || [ -n "$pkg" ]; do
		case "$pkg" in
			""|\#*) continue ;;
		esac
		PKGS="${PKGS:+$PKGS }$pkg"
	done
} < "$PKG_FILE"
run "$UPDATE_CMD"
run "$UPGRADE_CMD"
if [ -n "$PKGS" ] && [ -n "$INSTALL_CMD" ]; then
	case "$INSTALL_CMD" in
		*"<PACKAGES>"*)
			CMD=${INSTALL_CMD%%"<PACKAGES>"*}$PKGS${INSTALL_CMD#*"<PACKAGES>"}
			;;
		*)
			CMD="$INSTALL_CMD $PKGS"
			;;
	esac
	run "$CMD"
fi

# Antigravity script based install
if [ ! -e "$HOME/.antigravity" ]; then
	log "antigravity"
	curl -fsSL "$AGY_INSTALL_SCRIPT" | bash
fi

# If missing ssh key we create one
SSH_KEY="$HOME/.ssh/id_ed25519"
if [ ! -f "$SSH_KEY" ]; then
	log "ssh key"
	mkdir -p "$HOME/.ssh"
	chmod 700 "$HOME/.ssh"
	ssh-keygen -t ed25519 -N "" -f "$SSH_KEY" >/dev/null
fi

chmod +x "$HOME/bin/*.sh"

log "done"
