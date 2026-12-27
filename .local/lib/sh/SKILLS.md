# Shared POSIX Shell Library Skills (`~/.local/lib/sh/`)

Operational guide for coding agents editing `~/.local/lib/sh/env.sh` and `~/.local/lib/sh/interactive.sh` (plus the login/interactive entrypoints `.profile`, `.zprofile`, `.bashrc`, `.zshrc`, `.aliases`).

---

## 1. Strict Compatibility Contract

Both files are sourced directly by **interactive shells (`sh`, `bash`, `zsh`)** and **`env.sh` is sourced by every POSIX script in `~/bin/` and `os/*/bin/`**. Breaking either file breaks every shell and script in the repository.

### Hard Rules
1. **Strictly POSIX `sh` AND `zsh`-safe**:
   - No bashisms (`[[ ]]`, `local`, arrays, `source`, `echo -e`, `${var//a/b}`).
   - **Never rely on `IFS` word-splitting** of unquoted variables in functions called from `zsh` (zsh disables `SH_WORD_SPLIT` by default). Use pure POSIX parameter expansion loops (`%%:*` / `#*:`) as in `dots_prepend_path()`.
2. **Zero temporary variable leakage**:
   - Prefix internal variables (`_dix_*`, `_dpp_*`, `_rds_*`, `_dots_*`) and `unset` every temporary variable before returning so interactive user shells stay clean.
3. **Zero mutation of caller shell options**:
   - Never run `set -e` or `set -u` at top level in sourced library files (would kill interactive shells on any non-zero command).
4. **Locale-safe arithmetic**:
   - Prefix every `awk` math invocation with **`LC_ALL=C awk`** so decimal formatting never breaks under comma-decimal locales like `pt_BR.UTF-8` (verified by `dots-doctor`).

---

## 2. `env.sh` Responsibilities & Invariants

Single source of truth for environment normalization and portable primitives:

- **OS & path discovery**:
  - `dots_detect_os`: returns `termux`, `nixos`, `linux`, `freebsd`, `openbsd`, `netbsd`, `dragonfly`, `darwin`, etc.
  - `dots_os_family`: maps to overlay families `termux`, `linux` (includes `nixos`), `bsd`, `darwin`.
  - `dots_detect_prefix` / `dots_detect_tmpdir`: resolves `$PREFIX`, Termux `/data/data/com.termux/files/usr`, Homebrew `/opt/homebrew`, BSD `/usr/local`, or `/usr`.
- **`PATH` normalization (`dots_prepend_path` / `dots_init_env`)**:
  - Guarantees `$HOME/bin` first, `$HOME/.local/bin` second, ahead of system prefixes, deduplicated with zero duplicates even across repeated `zsh`/`sh` sourcing.
- **Private `XDG_RUNTIME_DIR` (`dots_init_xdg`)**:
  - Sets XDG base dirs (`XDG_CONFIG_HOME`, `XDG_CACHE_HOME`, `XDG_DATA_HOME`, `XDG_STATE_HOME`).
  - **Rejects** unset, `/tmp`, `/var/tmp`, raw `$TMPDIR` (prevents split-brain between `$TMPDIR` and `$TMPDIR/runtime-<uid>`), symlinks, or foreign-owned dirs.
  - Creates private `0700` `$TMPDIR/runtime-<uid>` inside a `(umask 077 && ...)` subshell (with safe fallback to `$XDG_STATE_HOME/runtime`).
  - Exports `PYTHONDONTWRITEBYTECODE=1` to prevent `~/bin/__pycache__`.
- **Portable utilities**:
  - `dots_sh_quote`, `dots_read_pid`, `dots_mktemp_dir` (random `mktemp -d` or `0700` fallback), `dots_run_timeout` (probes GNU `-k`, basic `timeout`, or fallback), `dots_sleep` (probes native fractional `sleep`, `python3`, `perl`, integer fallback), `dots_canonical_path` (no GNU `readlink -f`).
- **Shared HiDPI scaling (`dots_resolve_display_scaling`)**:
  - Resolution order: `DWM_DPI` (72..480) -> `DWM_SCALE` (0.75..4.0) -> Android `ro.sf.lcd_density` (>=400: 3x/288, >=220: 2x/192, >=170: 1.5x/144, else 1x/96) -> `Xft.dpi` from `~/.Xresources.local` / `.Xresources.platform` / `.Xresources` -> `1x / 96 DPI`.
  - Computes anti-double-scaling values: `GDK_SCALE` (ceil), `GDK_DPI_SCALE` (`1 / GDK_SCALE`), `QT_ENABLE_HIGHDPI_SCALING=1`, `QT_AUTO_SCREEN_SCALE_FACTOR=0`, `QT_SCALE_FACTOR`, `QT_FONT_DPI=96`, `XCURSOR_SIZE` (`24 * scale`).

---

## 3. `interactive.sh` & `.aliases` Responsibilities

- **Interactive-only guard**: `case "$-" in *i*) ;; *) return 0 ;; esac` — must be a fast no-op in non-interactive shells (`scp`, `ssh cmd`, scripts).
- **Graceful degradation**: Every modern CLI replacement (`eza`, `bat`/`batcat`, `fd`/`fdfind`, `fzf`, `starship`, `zoxide`) is guarded with `command -v` so minimal hosts degrade cleanly without breaking standard `ls`/`cat`/`find`/`cd`.
- **Initialization order**:
  1. Source `~/.aliases` (includes `config`, `gs`, `agy`, guarded CLI aliases, `fe`, and subshell-isolated `upd()`).
  2. Configure `MANPAGER` via `bat`/`batcat` + `col -bx`.
  3. Configure `fzf` theme (`#1a1b26` / `#7b2cbf` purple border/pointer), previews (`eza`/`bat` fallbacks), and keybindings.
  4. Initialize `starship` (skipped when `TERM=dumb`).
  5. Initialize **`zoxide` (`--cmd cd`) LAST** per upstream requirement.
- **Host-local hook**: Private/machine-specific env vars and aliases belong in untracked Layer-3 `~/.config/shell/local.sh` (never hardcoded into `env.sh`, `interactive.sh`, or `.aliases`).

---

## 4. Verification Workflow

Run all of these behavioral tests after editing `env.sh`, `interactive.sh`, or shell rc files:

```sh
# 1. POSIX syntax check
sh -n "$HOME/.local/lib/sh/env.sh" "$HOME/.local/lib/sh/interactive.sh" "$HOME/.aliases"
command -v dash >/dev/null 2>&1 && dash -n "$HOME/.local/lib/sh/env.sh" "$HOME/.local/lib/sh/interactive.sh" "$HOME/.aliases"

# 2. Clean login sh subshell (PATH order + private XDG_RUNTIME_DIR)
env -i HOME="$HOME" PREFIX="${PREFIX:-/usr}" TMPDIR="${TMPDIR:-/tmp}" PATH="${PREFIX:-/usr}/bin:/usr/bin:/bin" TERM=dumb \
    sh -lc 'printf "RT=%s\nPATH=%s\n" "${XDG_RUNTIME_DIR:-}" "$PATH"'

# 3. Clean login zsh subshell (if installed: zero PATH duplication)
command -v zsh >/dev/null 2>&1 && env -i HOME="$HOME" PREFIX="${PREFIX:-/usr}" TMPDIR="${TMPDIR:-/tmp}" PATH="${PREFIX:-/usr}/bin:/usr/bin:/bin" TERM=dumb \
    zsh -lc '. "$HOME/.local/lib/sh/env.sh"; dots_prepend_path "$HOME/bin" "$HOME/.local/bin"; printf "RT=%s\nPATH=%s\n" "${XDG_RUNTIME_DIR:-}" "$PATH"'

# 4. Comma-decimal locale HiDPI math probe (must print 1.5)
LC_NUMERIC=pt_BR.UTF-8 DWM_DPI=144 sh -c '. "$HOME/.local/lib/sh/env.sh"; dots_resolve_display_scaling; printf "%s\n" "$DISPLAY_SCALE"'

# 5. Full behavioral doctor check
~/bin/dots-doctor --skip-live
```
