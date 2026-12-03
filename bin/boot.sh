#!/data/data/com.termux/files/usr/bin/sh
set -eu

PKGS="python proot ca-certificates mosh neovim tmux git ripgrep silversearcher-ag fd fzf openssh curl"

log() {
    printf '\033[1;32m==>\033[0m %s\n' "$1"
}

if [ ! -d "$HOME/storage" ]; then
    log "Configurando acesso ao armazenamento..."
    termux-setup-storage
fi

log "Atualizando indices e pacotes..."
pkg update -y && pkg upgrade -y

log "Verificando pacotes..."
for pkg_name in $PKGS; do
    if ! dpkg -s "$pkg_name" >/dev/null 2>&1; then
        log "Instalando $pkg_name..."
        pkg install -y "$pkg_name"
    fi
done

# Glib Compliance
pkg install glibc-repo -y
pkg install glibc-runner -y

# Google Antigravity
curl -fsSL https://raw.githubusercontent.com/wallentx/antigravity-cli-termux/dev/install.sh | bash

TMUX_CONF="$HOME/.tmux.conf"
if [ ! -f "$TMUX_CONF" ]; then
    log "Criando $TMUX_CONF minimalista..."
    cat << 'EOF' > "$TMUX_CONF"
set -g mouse on
set -g base-index 1
setw -g pane-base-index 1
set -g renumber-windows on
set -g default-terminal "tmux-256color"
set -sg escape-time 10

bind | split-window -h -c "#{pane_current_path}"
bind - split-window -v -c "#{pane_current_path}"
EOF
fi

NVIM_DIR="$HOME/.config/nvim"
NVIM_INIT="$NVIM_DIR/init.lua"
if [ ! -f "$NVIM_INIT" ]; then
    log "Criando $NVIM_INIT minimalista..."
    mkdir -p "$NVIM_DIR"
    cat << 'EOF' > "$NVIM_INIT"
vim.opt.number = true
vim.opt.relativenumber = true
vim.opt.expandtab = true
vim.opt.shiftwidth = 4
vim.opt.tabstop = 4
vim.opt.smartindent = true
vim.opt.clipboard = "unnamedplus"
vim.opt.ignorecase = true
vim.opt.smartcase = true
vim.opt.termguicolors = true
EOF
fi

SSH_KEY="$HOME/.ssh/id_ed25519"
if [ ! -f "$SSH_KEY" ]; then
    log "Gerando chave SSH ed25519..."
    mkdir -p "$HOME/.ssh"
    chmod 700 "$HOME/.ssh"
    ssh-keygen -t ed25519 -N "" -f "$SSH_KEY" >/dev/null
fi

PROFILE="$HOME/.profile"
PATH_LINE='case ":$PATH:" in *":$HOME/bin:"*) ;; *) export PATH="$HOME/bin:$PATH" ;; esac'
mkdir -p "$HOME/bin"
grep -qxF "$PATH_LINE" "$PROFILE" 2>/dev/null || printf '%s\n' "$PATH_LINE" >> "$PROFILE"

GIT_CONF="$HOME/.gitconfig"
if [ ! -f "$GIT_CONF" ]; then
    log "Criando $GIT_CONF..."
    cat << 'EOF' > "$GIT_CONF"
[init]
	defaultBranch = main

[core]
	editor = nvim
	autocrlf = input
	quotepath = false

[color]
	ui = auto

[pull]
	rebase = true

[push]
	default = simple
	autoSetupRemote = true
	followTags = true

[fetch]
	prune = true

[rebase]
	autoStash = true
	autoSquash = true

[merge]
	conflictstyle = zdiff3

[diff]
	algorithm = histogram
	colorMoved = default
	renames = true

[rerere]
	enabled = true

[branch]
	sort = -committerdate

[tag]
	sort = version:refname

[help]
	autocorrect = prompt

[alias]
	st = status
	s = status -sb
	co = checkout
	sw = switch
	br = branch
	ci = commit
	ca = commit --amend --no-edit
	df = diff
	ds = diff --staged
	lg = log --oneline --graph --decorate
	unstage = reset HEAD --
	last = log -1 HEAD
EOF
fi

log "Ambiente pronto."
