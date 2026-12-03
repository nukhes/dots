# dots

Termux dotfiles managed with a bare git repository.

## Setup

```sh
pkg install -y git openssh
git clone --bare git@github.com:nukhes/dots.git "$HOME/.cfg"
alias config='git --git-dir=$HOME/.cfg/ --work-tree=$HOME'
config config --local status.showUntrackedFiles no
config checkout
```

If default files already exist, overwrite them:

```sh
config checkout -f
```

Reload shell and Termux settings:

```sh
. ~/.aliases
termux-reload-settings
```

## Bootstrap

Install packages and base environment on a fresh Termux install:

```sh
~/bin/boot.sh
```

## Usage

```sh
config status
config add <file>
config commit -m "msg"
config push
```

## Files

- `.aliases` - shell aliases (`config`, `ll`, `gs`)
- `.bashrc`, `.zshrc`, `.profile` - shell init and `PATH`
- `.gitconfig` - git settings and aliases
- `.tmux.conf` - tmux (`Ctrl-a` prefix, `|` / `-` splits)
- `.config/nvim/init.lua` - neovim config
- `.termux/termux.properties` - Termux settings
- `bin/boot.sh` - Termux bootstrap script
