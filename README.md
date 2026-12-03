# dots

dotfiles managed with a bare git repository.

## Setup

```sh
git clone --bare git@github.com:nukhes/dots.git "$HOME/.cfg"
alias config='git --git-dir=$HOME/.cfg/ --work-tree=$HOME'
config config --local status.showUntrackedFiles no
config checkout -f
~/bin/boot.sh
```

## Usage

```sh
config status
config add <file>
config commit -m "msg"
config push
```

