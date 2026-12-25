#!/bin/sh
set -eu

export PATH="$HOME/bin:$HOME/.local/bin:$PATH"

log() { printf '\033[1;32m==>\033[0m %s\n' "$1"; }
die() { printf 'boot: %s\n' "$1" >&2; exit 1; }
run() { [ -n "$1" ] || return 0; log "$1"; sh -ec "$1"; }

detect_distro() {
	if [ -r /etc/os-release ]; then
		sed -n 's/^ID=//p' /etc/os-release | tr -d "\"'" | head -n 1
	elif [ -n "${TERMUX_VERSION:-}" ] || [ -d /data/data/com.termux/files/usr ]; then
		printf 'termux\n'
	else
		uname -s | tr '[:upper:]' '[:lower:]'
	fi
}

DISTRO=${1:-$(detect_distro)}
PKG_FILE="$HOME/.local/share/package-manager/$DISTRO"
[ -n "$DISTRO" ] || die "cannot detect distro"
[ -f "$PKG_FILE" ] || die "missing $PKG_FILE"

if [ "$DISTRO" = termux ] && [ ! -e "$HOME/storage" ]; then
	log "storage"
	termux-setup-storage
fi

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

run "$UPDATE_CMD"
run "$UPGRADE_CMD"
if [ -n "$PKGS" ] && [ -n "$INSTALL_CMD" ]; then
	case "$INSTALL_CMD" in
		*"<PACKAGES>"*) CMD=${INSTALL_CMD%%"<PACKAGES>"*}$PKGS${INSTALL_CMD#*"<PACKAGES>"} ;;
		*) CMD="$INSTALL_CMD $PKGS" ;;
	esac
	run "$CMD"
fi

if [ "$DISTRO" != alpine ] && ! command -v agy >/dev/null 2>&1; then
	log "antigravity"
	AGY_SH=$(curl -fsSL https://antigravity.google/cli/install.sh)
	printf '%s\n' "$AGY_SH" \
		| sed 's/"[$]BINARY_PATH" install/"$BINARY_PATH" install --skip-path/g' \
		| bash
fi

SSH_KEY="$HOME/.ssh/id_ed25519"
if [ ! -f "$SSH_KEY" ]; then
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
