# Suckless Compilation, Patching & Hardening Skills

Operational playbook for coding agents modifying `dwm`, `dmenu`, `st`, and `slstatus` under `~/src/suckless/`.

See also [`AGENTS.md`](AGENTS.md) and the local customization inventory in [`patches/README.md`](patches/README.md).

---

## 1. Repository & Hardfork Rules

- **Managed inside bare dotfiles repo `~/.cfg`**:
  - **NEVER** run `git init` inside `~/src/suckless/` or any tool subdirectory.
  - Always use `git --git-dir="$HOME/.cfg" --work-tree="$HOME" ...` (or the interactive `config` alias).
- **Frozen hardfork**:
  - Do not pull upstream git history, add `suckless.org` remotes, or upgrade base release versions (`dwm 6.8`, `st 0.9.3`, `dmenu 5.4`, `slstatus 1.1`).
- **Source of truth**:
  - Edit **`config.def.h`** first for configuration changes. `~/bin/suckless` automatically copies `config.def.h` to `config.h` whenever `config.def.h` is newer (or when `--sync-config` is passed).
  - Note: `dwm`, `dmenu`, and `st` currently track `config.h` in `~/.cfg` (while `slstatus` tracks only `config.def.h`). Always keep `config.def.h` and `config.h` in sync when committing `dwm`/`dmenu`/`st`, and never commit `*.o` or compiled binaries.
- **Cross-OS `config.mk` rule**:
  - **NEVER** hardcode OS- or distro-specific paths (e.g., `/usr/include/freetype2`, `/usr/X11R6`, `/data/data/com.termux/...`) into `config.mk`.
  - All host-specific compiler/include/lib flags are resolved dynamically by `~/bin/suckless` and passed via `make` CLI overrides.

---

## 2. Compilation & Installation Workflow (`~/bin/suckless`)

Always prefer `~/bin/suckless` over bare `make` or `sudo make install`. It installs rootlessly into `~/.local/bin` (ahead of system binaries via `dots_init_env`) and probes the host OS, compiler (`cc`/`clang`/`gcc`/`c99`), `pkg-config`/`pkgconf`, X11/Xft/Fontconfig/Freetype2/Xinerama, `-lm`/`-lrt`/`-lutil`, BSD macros (`_BSD_SOURCE` on OpenBSD/NetBSD, `__BSD_VISIBLE=1` on FreeBSD/DragonFly), FreeBSD/OpenBSD `sndio`/`kvm`, and user-owned `~/.terminfo` (`tic -sx st.info`).

### Commands
```sh
~/bin/suckless probe                    # Inspect detected OS, compiler, pkg-config, X11/Xft, Xinerama, flags
~/bin/suckless status                   # Show source versions vs installed binaries in ~/.local/bin
~/bin/suckless build [TOOLS...]         # Compile in-place without installing (leaves build artifacts)
~/bin/suckless install [TOOLS...]       # Build, install to ~/.local/bin, install st.info to ~/.terminfo, and run 'make clean'
~/bin/suckless clean [TOOLS...]         # Remove *.o and compiled binaries from source dirs
~/bin/suckless uninstall [TOOLS...]     # Remove binaries from ~/.local/bin
```

### Useful Options & Env Overrides
- `--sync-config`: Force `cp -f config.def.h config.h` before compiling.
- `--keep-build`: Keep `*.o` and binaries in source dirs after `install` (avoid before committing).
- `--no-xinerama`: Build `dwm`/`dmenu` without Xinerama.
- `--no-terminfo`: Skip `tic -sx st.info` when installing `st`.
- `--prefix DIR` / `SUCKLESS_PREFIX`: Override install prefix (default: `$HOME/.local`).
- `--cc COMPILER` / `SUCKLESS_CC` / `CC`: Override C compiler.

### Important Side Effects Handled Automatically
- **Clean before build**: `suckless build/install` runs `make clean` first so switching OS/libc/arch never links stale `.o` files.
- **Termux shebangs**: `dmenu_path` and `dmenu_run` installed to `~/.local/bin` get `termux-fix-shebang` on Termux. Note that `~/bin/dmenu_run` (Layer 1 GPU-aware wrapper) intentionally precedes `~/.local/bin/dmenu_run` in `PATH`, keeping `src/suckless/dmenu/dmenu_run` upstream-clean.
- **User terminfo**: `st.info` is compiled into `${TERMINFO:-$HOME/.terminfo}` so system `ncurses` upgrades cannot clobber `st-256color`.

---

## 3. Strict Patching Workflow (One Patch at a Time)

Execute inside `~/src/suckless/<tool>/` for each requested patch:

1. **Download & validate diff**:
   ```sh
   mkdir -p patches
   curl -fsSL "<official-suckless-diff-url>" -o "patches/<patch-name>.diff"
   head -n 30 "patches/<patch-name>.diff"
   ```
   Verify the file is a valid unified diff (not an HTML 404/error page).
2. **Dry-run**:
   ```sh
   patch --dry-run -p1 < "patches/<patch-name>.diff"
   ```
3. **Apply**:
   ```sh
   patch -p1 < "patches/<patch-name>.diff"
   ```
4. **Resolve conflicts (`.rej`) if any**:
   - Inspect every `*.rej` file and target `.c`/`.h` file.
   - Integrate manually using strict suckless C style (**tabs** for indentation, C99 compliance, clean guards against NULL/UB/overflow).
   - Delete all `*.rej` and `*.orig` files once resolved.
5. **Sync configuration (`config.def.h` -> `config.h`)**:
   - Port newly added variables, structs, and keybindings into `config.def.h` (preserving theme, font, and local bindings).
   - Sync `config.h` via `~/bin/suckless install --sync-config <tool>` (or verify the diff in `config.h` preserves all customizations).
6. **Build & install check**:
   ```sh
   ~/bin/suckless install <tool>
   ```
   Must build cleanly with zero errors. Never run `sudo make install`.
7. **Document the change**:
   - Update [`patches/README.md`](patches/README.md) with the patch name, version/date, and any hardening fixes.
8. **Verify with `dots-doctor`**:
   ```sh
   ~/bin/dots-doctor --skip-live
   ```
   Section 3 checks binary presence, ELF/Mach-O ABI links, source freshness (`config.def.h`/`*.c`/`*.h` vs `~/.local/bin/<tool>`), `dwm.c` `Xembed` atom sanity, `ClkLtSymbol`, `st` `alpha`, and Section 6 checks fontconfig coverage for `BlexMono Nerd Font`.
9. **Atomic commit** (when requested):
   ```sh
   git --git-dir="$HOME/.cfg" --work-tree="$HOME" add "$HOME/src/suckless/<tool>" "$HOME/src/suckless/patches/README.md"
   git --git-dir="$HOME/.cfg" --work-tree="$HOME" commit -m "suckless(<tool>): apply <patch-name> patch"
   ```
10. **Rollback on failure**:
    If compilation fails and cannot be fixed cleanly within 2 attempts, revert only the affected tool:
    ```sh
    git --git-dir="$HOME/.cfg" --work-tree="$HOME" checkout -- "$HOME/src/suckless/<tool>"
    rm -f "$HOME/src/suckless/<tool>"/*.rej "$HOME/src/suckless/<tool>"/*.orig "$HOME/src/suckless/<tool>"/*.o
    ```

---

## 4. Visual Identity & Theme Standardization

Maintain consistent fonts and colors across `dwm`, `st`, and `dmenu` (both `config.def.h` and `config.h`):

- **Primary font**: `BlexMono Nerd Font:size=10:antialias=true:autohint=false` (with fallback `"monospace:size=10"` in `dwm` and `dmenu`).
  - Always use **`size=10`** (points), never `pixelsize=...`, so `st`, `dwm`, and `dmenu` scale cleanly with `Xft.dpi` (96 DPI on 1x desktop, 192 DPI on 2x HiDPI tablet).
  - Verify installed font family name via `fc-list | grep -i blex` before changing font strings.
- **Palette (dark + purple accent, no default suckless blue `#005577`)**:
  - Background (`SchemeNorm` bg / `st` bg): `#1a1b26`
  - Normal border: `#444444`
  - Normal fg: `#bbbbbb`
  - Selected fg / `st` fg: `#eeeeee`
  - Active/selected accent (`SchemeSel` bg & border / `st` cursor): `#7b2cbf`
  - `dmenu` `SchemeOut`: `#5a189a`
  - Borders: `borderpx = 2` (`dwm`, `st`), `border_width = 2` (`dmenu`), `min_width = 700` (`dmenu`).

---

## 5. Per-Tool Invariants (Do Not Regress)

- **`dwm` (6.8)**:
  - Keep `SHCMD` executing `"sh"` (PATH-resolved, never `/bin/sh` hardcoded paths that break portability).
  - Keep `MOD+p` invoking `dmenu_run` (resolved to `~/bin/dmenu_run` for automatic GPU binding) and `MOD+Shift+p` invoking `dmenu-files`.
  - Keep autostart delegated exclusively to `~/bin/dwm-session` (`~/.config/dwm/autostart.sh`); do not reintroduce duplicate `runautostart()` in `dwm.c`.
  - Keep `systray` fixes: use `xatom[Xembed]` (NEVER `netatom[Xembed]`), keep `showsystray && systray` NULL guards and `getsystraywidth(void)`.
  - Keep `ClkLtSymbol` bindings on `Button1`/`Button3`, `pertag` `curtag == 0` UB guard + `free(mon->pertag)`, `vanitygaps` `MAX(1, ...)` clamping, and `actualfullscreen` `c->bw = borderpx` before `applyrules()`.
- **`st` (0.9.3)**:
  - Keep `alpha = 1.0` opaque default (so `st` renders properly without a compositor; transparency remains opt-in via `st -A <alpha>`).
  - Preserve `scrollback`, `scrollback-mouse`, `scrollback-mouse-altscreen`, `clipboard`, `anysize`, `boxdraw` (with `boxdraw`/`boxdraw_bold`/`boxdraw_braille` enabled), `CSI 3 J` scrollback clear, and modern escape-sequence ignores (OSC 8, Kitty keyboard, modifyOtherKeys, XTWINOPS, DECRQM).
- **`dmenu` (5.4)**:
  - Keep upstream `src/suckless/dmenu/dmenu_run` unmodified; GPU-aware launcher behavior lives in `~/bin/dmenu_run`.
  - Preserve `center` (`-c` toggle, `min_width = 700`), `border` (`border_width = 2`), and `lineheight` patches.
- **`slstatus` (1.1)**:
  - Preserve 32-bit `long` nanosecond literals (`1000000000L` / `1000000L`), `fmt_human()` bounds fix (`i + 1 < prefixlen`), ARM64 `(int8_t)*p` RSSI cast in `wifi.c`, `NULL -> $HOME` path resolution in `disk.c`, `__OpenBSD__ || (__FreeBSD__ && USE_SNDIO)` gating in `volume.c`, and silent `NULL` fallback on `__ANDROID__` in `load_avg.c`.
