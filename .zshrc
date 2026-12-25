for p in "$HOME/.local/bin" "$HOME/bin"; do
	case ":$PATH:" in *":$p:"*) ;; *) PATH="$p:$PATH" ;; esac
done
export PATH
unset p

[ -f ~/.aliases ] && . ~/.aliases
