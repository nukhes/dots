#!/bin/sh
# termux-doctor.sh: Backwards-compatible Termux overlay shim for ~/bin/dots-doctor.

set -eu

if [ -x "$HOME/bin/dots-doctor" ]; then
	exec "$HOME/bin/dots-doctor" "$@"
fi
if command -v dots-doctor >/dev/null 2>&1; then
	exec dots-doctor "$@"
fi
printf 'termux-doctor.sh: dots-doctor not found in %s/bin or PATH\n' "$HOME" >&2
exit 1
