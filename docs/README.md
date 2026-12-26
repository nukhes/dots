# dots

Cross-Unix POSIX dotfiles managed with a bare git repository (`~/.cfg`) and an idempotent platform overlay deployer (`~/bin/dots-apply`).

## Setup

```sh
# 1. Clone and checkout the bare repository
git clone --bare git@github.com:nukhes/dots.git "$HOME/.cfg"
alias config='git --git-dir=$HOME/.cfg/ --work-tree=$HOME'
config config --local status.showUntrackedFiles no
config checkout -f

# 2. Configure local Git identity (untracked; included by ~/.gitconfig)
cat > "$HOME/.gitconfig.local" <<'EOF'
[user]
	name = Your Name
	email = you@example.com
EOF

# 3. Deploy OS-specific platform overlay (termux | linux | bsd)
~/bin/dots-apply --force

# 4. Install OS packages (skipped on NixOS), apply overlay, and build suckless tools
~/bin/bootstrap.sh
# Optional flags:
#   ~/bin/bootstrap.sh --gen-ssh-key   # Interactive ~/.ssh/id_ed25519 generation
#   ~/bin/bootstrap.sh --with-agy      # Opt-in Antigravity CLI install (glibc Linux/Termux)
```

## Usage

```sh
config status
config add <file>
config commit -m "msg"
config push
```

