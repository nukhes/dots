for p in "$HOME/.local/bin" "$HOME/bin"; do
	case ":$PATH:" in *":$p:"*) ;; *) PATH="$p:$PATH" ;; esac
done
export PATH
unset p

export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-${TMPDIR:-${PREFIX:+$PREFIX/tmp}}}"
: "${XDG_RUNTIME_DIR:=/tmp/runtime-$(id -u)}"
[ -d "$XDG_RUNTIME_DIR" ] || mkdir -p -m 0700 "$XDG_RUNTIME_DIR" 2>/dev/null || :

[ -f "$HOME/.aliases" ] && . "$HOME/.aliases"
