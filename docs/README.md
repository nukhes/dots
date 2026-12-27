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

# 4. Install OS packages (skipped on NixOS), apply overlay, stage PanVK on Termux Mali, and build suckless tools
~/bin/bootstrap.sh
# Optional flags:
#   ~/bin/bootstrap.sh --without-panvk # Skip PanVK mali_kbase driver staging on Termux Mali
#   ~/bin/bootstrap.sh --gen-ssh-key   # Interactive ~/.ssh/id_ed25519 generation
#   ~/bin/bootstrap.sh --with-agy      # Opt-in Antigravity CLI install (glibc Linux/Termux)
```

## Termux / Android

For Android devices, install the official Termux app suite directly from GitHub (using matching release signatures):

- [Termux](https://github.com/termux/termux-app) — terminal emulator and base Linux environment
- [Termux:X11](https://github.com/termux/termux-x11) — X11 display server for the `dwm` session (`~/bin/termux-dwm.sh`)
- [Termux:API](https://github.com/termux/termux-api) — Android integration (clipboard bridge via `~/bin/termux-clip`)
- [Termux:Boot](https://github.com/termux/termux-boot) — runs `~/.termux/boot/` scripts on device startup (e.g., `start-sshd`)

## Usage

```sh
config status
config add <file>
config commit -m "msg"
config push
```

