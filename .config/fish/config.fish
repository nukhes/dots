# ~/.config/fish/config.fish
# Interactive & login Fish setup aligned with ~/.local/lib/sh/{env,interactive}.sh.

# Deterministic PATH & XDG baseline
fish_add_path --prepend --move "$HOME/.local/bin" "$HOME/bin"

set -q XDG_CONFIG_HOME; or set -gx XDG_CONFIG_HOME "$HOME/.config"
set -q XDG_CACHE_HOME; or set -gx XDG_CACHE_HOME "$HOME/.cache"
set -q XDG_DATA_HOME; or set -gx XDG_DATA_HOME "$HOME/.local/share"
set -q XDG_STATE_HOME; or set -gx XDG_STATE_HOME "$HOME/.local/state"
set -q PYTHONDONTWRITEBYTECODE; or set -gx PYTHONDONTWRITEBYTECODE 1
set -q STARSHIP_CONFIG; or set -gx STARSHIP_CONFIG "$XDG_CONFIG_HOME/starship.toml"

status is-interactive; or return

set -g fish_greeting ""

# Dotfiles & Git
alias config='git --git-dir=$HOME/.cfg/ --work-tree=$HOME'
alias gs='git status'

# Antigravity CLI
alias agy='agy --dangerously-skip-permissions'

# Modern ls -> eza
if command -sq eza
    alias ls='eza --icons=auto --group-directories-first'
    alias l='eza -l --icons=auto --group-directories-first --git'
    alias la='eza -a --icons=auto --group-directories-first'
    alias ll='eza -la --icons=auto --group-directories-first --git --header'
    alias lt='eza --tree --level=2 --icons=auto --group-directories-first'
    alias lta='eza -a --tree --level=2 --icons=auto --group-directories-first'
    alias llt='eza -la --tree --level=2 --icons=auto --group-directories-first --git'
else
    alias ll='ls -lah'
end

# Modern cat -> bat
set -l _dots_bat ""
if command -sq bat
    set _dots_bat bat
else if command -sq batcat
    set _dots_bat batcat
    alias bat='batcat'
end
if test -n "$_dots_bat"
    alias cat="$_dots_bat --paging=never"
    alias catp="$_dots_bat --style=plain --paging=never"
    if command -sq col
        set -gx MANPAGER "sh -c 'col -bx | $_dots_bat -l man -p'"
        set -gx MANROFFOPT "-c"
    end
end

# Modern find -> fd
set -l _dots_fd ""
if command -sq fd
    set _dots_fd fd
else if command -sq fdfind
    set _dots_fd fdfind
    alias fd='fdfind'
end
if test -n "$_dots_fd"
    alias find="$_dots_fd"
    alias fda="$_dots_fd --hidden --no-ignore"
end

# Fuzzy finder -> fzf
if command -sq fzf
    if test -n "$_dots_fd"
        set -gx FZF_DEFAULT_COMMAND "$_dots_fd --type f --strip-cwd-prefix --hidden --follow --exclude .git"
        set -gx FZF_CTRL_T_COMMAND "$FZF_DEFAULT_COMMAND"
        set -gx FZF_ALT_C_COMMAND "$_dots_fd --type d --strip-cwd-prefix --hidden --follow --exclude .git"
    end

    set -gx FZF_DEFAULT_OPTS "--height=45% --layout=reverse --border=rounded --margin=0,1 --padding=0,1 --info=inline-right --prompt='❯ ' --pointer='▶' --marker='✓' --color=bg+:#24283b,bg:-1,spinner:#bb9af7,hl:#7aa2f7 --color=fg:#c0caf5,header:#7aa2f7,info:#bb9af7,pointer:#7b2cbf --color=marker:#9ece6a,fg+:#eeeeee,prompt:#bb9af7,hl+:#7dcfff --color=border:#7b2cbf,label:#bb9af7"

    set -l _dots_fzf_preview "if [ -d {} ]; then ls -la -- {}; else head -n 200 -- {}; fi"
    if test -n "$_dots_bat"; and command -sq eza
        set _dots_fzf_preview "if [ -d {} ]; then eza --tree --level=2 --icons=always --color=always -- {}; else $_dots_bat --color=always --style=numbers --line-range=:300 -- {}; fi"
    else if test -n "$_dots_bat"
        set _dots_fzf_preview "if [ -d {} ]; then ls -la -- {}; else $_dots_bat --color=always --style=numbers --line-range=:300 -- {}; fi"
    else if command -sq eza
        set _dots_fzf_preview "if [ -d {} ]; then eza --tree --level=2 --icons=always --color=always -- {}; else head -n 200 -- {}; fi"
    end

    set -gx FZF_CTRL_T_OPTS "--preview '$_dots_fzf_preview'"
    if command -sq eza
        set -gx FZF_ALT_C_OPTS "--preview 'eza --tree --level=2 --icons=always --color=always -- {}'"
        set -gx _ZO_FZF_OPTS "$FZF_DEFAULT_OPTS --preview 'eza --tree --level=2 --icons=always --color=always -- {2..}'"
    else
        set -gx FZF_ALT_C_OPTS "--preview 'ls -la -- {}'"
        set -gx _ZO_FZF_OPTS "$FZF_DEFAULT_OPTS"
    end

    alias f='fzf'
    alias fp="fzf --preview '$_dots_fzf_preview'"

    function fe --description 'Fuzzy-find file with preview and open in EDITOR'
        set -l prev "if [ -d {} ]; then ls -la -- {}; else head -n 200 -- {}; fi"
        if command -sq bat; and command -sq eza
            set prev "if [ -d {} ]; then eza --tree --level=2 --icons=always --color=always -- {}; else bat --color=always --style=numbers --line-range=:300 -- {}; fi"
        else if command -sq batcat; and command -sq eza
            set prev "if [ -d {} ]; then eza --tree --level=2 --icons=always --color=always -- {}; else batcat --color=always --style=numbers --line-range=:300 -- {}; fi"
        else if command -sq bat
            set prev "if [ -d {} ]; then ls -la -- {}; else bat --color=always --style=numbers --line-range=:300 -- {}; fi"
        else if command -sq batcat
            set prev "if [ -d {} ]; then ls -la -- {}; else batcat --color=always --style=numbers --line-range=:300 -- {}; fi"
        else if command -sq eza
            set prev "if [ -d {} ]; then eza --tree --level=2 --icons=always --color=always -- {}; else head -n 200 -- {}; fi"
        end
        set -l target (fzf --preview "$prev" $argv)
        and test -n "$target"
        and begin
            set -l ed nvim
            set -q EDITOR; and test -n "$EDITOR"; and set ed $EDITOR
            $ed -- "$target"
        end
    end

    fzf --fish 2>/dev/null | source
end

# Starship prompt (shell-agnostic)
if test "$TERM" != "dumb"; and command -sq starship
    starship init fish | source
end

# zoxide drop-in replacement for cd (initialized last)
if command -sq zoxide
    zoxide init fish --cmd cd | source
    alias z='cd'
    alias zi='cdi'
end

# Optional untracked host-local overrides
if test -r "$XDG_CONFIG_HOME/shell/local.fish"
    source "$XDG_CONFIG_HOME/shell/local.fish"
end
