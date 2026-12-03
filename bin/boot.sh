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

SSH_KEY="$HOME/.ssh/id_ed25519"
if [ ! -f "$SSH_KEY" ]; then
    log "Gerando chave SSH ed25519..."
    mkdir -p "$HOME/.ssh"
    chmod 700 "$HOME/.ssh"
    ssh-keygen -t ed25519 -N "" -f "$SSH_KEY" >/dev/null
fi

log "Ambiente pronto."
