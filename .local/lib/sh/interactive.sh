# ~/.local/lib/sh/interactive.sh
# Shared interactive shell bootstrapper (bash, zsh, and POSIX sh).
# Wires up modern CLI defaults (eza, bat, fd, fzf, zoxide) and Starship prompt
# cleanly without leaking temporary variables or touching non-interactive runs.

# Only run inside interactive shells
case "$-" in
	*i*) ;;
	*) return 0 ;;
esac

if [ -n "${ZSH_VERSION:-}" ]; then
	_dots_sh="zsh"
elif [ -n "${BASH_VERSION:-}" ]; then
	_dots_sh="bash"
else
	_dots_sh="posix"
fi

# 1. Shared aliases (eza, bat, fd, fzf, zoxide, git, upd)
[ -r "$HOME/.aliases" ] && . "$HOME/.aliases"

# 2. Detect modern CLI binaries (including Debian/Ubuntu names)
_dots_bat=""
if command -v bat >/dev/null 2>&1; then
	_dots_bat="bat"
elif command -v batcat >/dev/null 2>&1; then
	_dots_bat="batcat"
fi

_dots_fd=""
if command -v fd >/dev/null 2>&1; then
	_dots_fd="fd"
elif command -v fdfind >/dev/null 2>&1; then
	_dots_fd="fdfind"
fi

# Colorized man pages via bat when available
if [ -n "$_dots_bat" ] && command -v col >/dev/null 2>&1; then
	export MANPAGER="sh -c 'col -bx | $_dots_bat -l man -p'"
	export MANROFFOPT="-c"
fi

# 3. fzf global defaults, theme (#1a1b26 + #7b2cbf), previews & keybindings
if command -v fzf >/dev/null 2>&1; then
	if [ -n "$_dots_fd" ]; then
		export FZF_DEFAULT_COMMAND="$_dots_fd --type f --strip-cwd-prefix --hidden --follow --exclude .git"
		export FZF_CTRL_T_COMMAND="$FZF_DEFAULT_COMMAND"
		export FZF_ALT_C_COMMAND="$_dots_fd --type d --strip-cwd-prefix --hidden --follow --exclude .git"
	fi

	export FZF_DEFAULT_OPTS="\
--height=45% \
--layout=reverse \
--border=rounded \
--margin=0,1 \
--padding=0,1 \
--info=inline-right \
--prompt='❯ ' \
--pointer='▶' \
--marker='✓' \
--color=bg+:#24283b,bg:-1,spinner:#bb9af7,hl:#7aa2f7 \
--color=fg:#c0caf5,header:#7aa2f7,info:#bb9af7,pointer:#7b2cbf \
--color=marker:#9ece6a,fg+:#eeeeee,prompt:#bb9af7,hl+:#7dcfff \
--color=border:#7b2cbf,label:#bb9af7"

	if [ -n "$_dots_bat" ] && command -v eza >/dev/null 2>&1; then
		export FZF_CTRL_T_OPTS="--preview 'if [ -d {} ]; then eza --tree --level=2 --icons=always --color=always -- {}; else $_dots_bat --color=always --style=numbers --line-range=:300 -- {}; fi'"
	elif [ -n "$_dots_bat" ]; then
		export FZF_CTRL_T_OPTS="--preview 'if [ -d {} ]; then ls -la -- {}; else $_dots_bat --color=always --style=numbers --line-range=:300 -- {}; fi'"
	elif command -v eza >/dev/null 2>&1; then
		export FZF_CTRL_T_OPTS="--preview 'if [ -d {} ]; then eza --tree --level=2 --icons=always --color=always -- {}; else head -n 200 -- {}; fi'"
	fi

	if command -v eza >/dev/null 2>&1; then
		export FZF_ALT_C_OPTS="--preview 'eza --tree --level=2 --icons=always --color=always -- {}'"
		export _ZO_FZF_OPTS="$FZF_DEFAULT_OPTS --preview 'eza --tree --level=2 --icons=always --color=always -- {2..}'"
	else
		export FZF_ALT_C_OPTS="--preview 'ls -la -- {}'"
		export _ZO_FZF_OPTS="$FZF_DEFAULT_OPTS"
	fi

	case "$_dots_sh" in
		bash|zsh)
			_dots_fzf_init="$(fzf "--$_dots_sh" 2>/dev/null || true)"
			if [ -n "$_dots_fzf_init" ]; then
				eval "$_dots_fzf_init"
			else
				_dots_prefix="$(dots_detect_prefix 2>/dev/null || printf '/usr')"
				for _dots_fzf_dir in \
					"$_dots_prefix/share/fzf" \
					"/usr/share/fzf" \
					"/usr/share/doc/fzf/examples" \
					"/opt/homebrew/opt/fzf/shell" \
					"/usr/local/share/examples/fzf/shell"; do
					if [ -r "$_dots_fzf_dir/key-bindings.$_dots_sh" ]; then
						. "$_dots_fzf_dir/key-bindings.$_dots_sh"
						[ -r "$_dots_fzf_dir/completion.$_dots_sh" ] && . "$_dots_fzf_dir/completion.$_dots_sh"
						break
					fi
				done
				unset _dots_prefix _dots_fzf_dir
			fi
			unset _dots_fzf_init
			;;
	esac
fi

# 4. Starship shell-agnostic prompt (skipped under TERM=dumb)
export STARSHIP_CONFIG="${STARSHIP_CONFIG:-${XDG_CONFIG_HOME:-$HOME/.config}/starship.toml}"
if [ "${TERM:-}" != "dumb" ] && command -v starship >/dev/null 2>&1; then
	case "$_dots_sh" in
		bash|zsh)
			eval "$(starship init "$_dots_sh")"
			;;
	esac
fi

# 5. zoxide drop-in replacement for cd (initialized last per upstream guidance)
if command -v zoxide >/dev/null 2>&1; then
	case "$_dots_sh" in
		bash|zsh)
			eval "$(zoxide init "$_dots_sh" --cmd cd)"
			;;
		posix)
			eval "$(zoxide init posix --hook prompt --cmd cd)"
			;;
	esac
fi

unset _dots_sh _dots_bat _dots_fd
