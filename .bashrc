for p in "$HOME/.local/bin" "$HOME/bin"; do
	case ":$PATH:" in *":$p:"*) ;; *) PATH="$p:$PATH" ;; esac
done
export PATH
unset p

export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-${TMPDIR:-${PREFIX:+$PREFIX/tmp}}}"
: "${XDG_RUNTIME_DIR:=/tmp/runtime-$(id -u)}"

[ -f ~/.aliases ] && . ~/.aliases
