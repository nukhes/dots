# ~/.profile: POSIX login shell initialization
if [ -r "$HOME/.local/lib/sh/env.sh" ]; then
	. "$HOME/.local/lib/sh/env.sh"
	dots_init_env
fi

# Interactive POSIX sh (dash/ash/ksh) automatically sources $ENV
[ -z "${ENV:-}" ] && [ -r "$HOME/.local/lib/sh/interactive.sh" ] && export ENV="$HOME/.local/lib/sh/interactive.sh"

[ -r "${XDG_CONFIG_HOME:-$HOME/.config}/shell/local.sh" ] && . "${XDG_CONFIG_HOME:-$HOME/.config}/shell/local.sh"

# On Linux/BSD/macOS login bash shells, source ~/.bashrc once if interactive
if [ -n "${BASH_VERSION:-}" ] && [ -z "${_DOTS_BASHRC_LOADED:-}" ]; then
	case "$-" in
		*i*) [ -r "$HOME/.bashrc" ] && . "$HOME/.bashrc" ;;
	esac
fi
