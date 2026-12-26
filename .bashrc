# ~/.bashrc: Interactive bash initialization
if [ -r "$HOME/.local/lib/sh/env.sh" ]; then
	. "$HOME/.local/lib/sh/env.sh"
	dots_init_env
fi

[ -r "$HOME/.aliases" ] && . "$HOME/.aliases"
[ -r "${XDG_CONFIG_HOME:-$HOME/.config}/shell/local.sh" ] && . "${XDG_CONFIG_HOME:-$HOME/.config}/shell/local.sh"
