# ~/.zshrc: Interactive zsh initialization
[ -n "${_DOTS_ZSHRC_LOADED:-}" ] && return 0
_DOTS_ZSHRC_LOADED=1

if [ -r "$HOME/.local/lib/sh/env.sh" ]; then
	. "$HOME/.local/lib/sh/env.sh"
	dots_init_env
fi

# Initialize zsh completion cleanly under XDG_CACHE_HOME before fzf & zoxide
if [[ -o interactive ]]; then
	_dots_zcomp_dir="${XDG_CACHE_HOME:-$HOME/.cache}/zsh"
	mkdir -p "$_dots_zcomp_dir" 2>/dev/null || :
	autoload -Uz compinit
	compinit -d "$_dots_zcomp_dir/zcompdump"
	unset _dots_zcomp_dir
fi

[ -r "$HOME/.local/lib/sh/interactive.sh" ] && . "$HOME/.local/lib/sh/interactive.sh"
[ -r "${XDG_CONFIG_HOME:-$HOME/.config}/shell/local.sh" ] && . "${XDG_CONFIG_HOME:-$HOME/.config}/shell/local.sh"
