# ~/.bashrc: Interactive bash initialization
[ -n "${_DOTS_BASHRC_LOADED:-}" ] && return 0
_DOTS_BASHRC_LOADED=1

if [ -r "$HOME/.local/lib/sh/env.sh" ]; then
	. "$HOME/.local/lib/sh/env.sh"
	dots_init_env
fi

[ -r "$HOME/.local/lib/sh/interactive.sh" ] && . "$HOME/.local/lib/sh/interactive.sh"
[ -r "${XDG_CONFIG_HOME:-$HOME/.config}/shell/local.sh" ] && . "${XDG_CONFIG_HOME:-$HOME/.config}/shell/local.sh"
