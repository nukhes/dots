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

---

## Architecture & LLM Reference

### 1. Layered Repository Model (Common POSIX + Platform Overlays + Local)

- **Bare Git layout**: Git dir is `~/.cfg`, work-tree is `$HOME`, `status.showUntrackedFiles = no`, default branch `main`.
  - **Always** run Git commands against dotfiles via `git --git-dir="$HOME/.cfg" --work-tree="$HOME" ...` (or the `config` alias).
  - Never commit compiled `.o`/binaries under `~/src/suckless/` or host-local overrides (`~/.gitconfig.local`, `~/.config/shell/local.sh`, `~/.Xresources.local`).
- **Three configuration layers** (see [`docs/DOTFILES.md`](DOTFILES.md) for the full selective management strategy, resolution matrix, and operational runbook):
  1. **Common OS-agnostic layer** (directly in `$HOME`): works out of the box on Linux desktop, Alpine/musl, NixOS, FreeBSD/OpenBSD/NetBSD, macOS, and Termux with zero Android-only files or hardcoded 2×/48px tablet constants.
  2. **Platform overlays** (`~/.local/share/dotfiles/os/{termux,linux,bsd}/`): deployed selectively via `~/bin/dots-apply` (and `~/bin/bootstrap.sh`) as symlinks into `$HOME`:
     - `os/termux/`: Termux:X11 input profiles, PulseAudio Android (`module-sles-sink`, loopback TCP disabled by default), `.termux/termux.properties`, `.termux/boot/start-sshd`, tablet fontconfig/Xresources (`rgba=none`), and `termux-{dwm,doctor,steroids}.sh` + `termux-x11-prefs`.
     - `os/linux/` & `os/bsd/`: 1× (`96 DPI`, `24px` cursor) `.Xresources.platform` baseline.
  3. **Host/user local overrides** (untracked): `~/.gitconfig.local`, `~/.config/shell/local.sh`, `~/.Xresources.local`, `~/.config/termux-x11/local.conf`, `~/.config/termux-x11/default-profile`, `~/.xprofile`, `~/.config/dwm/autostart.sh`.
- **Portability & security invariants**:
  - All shell scripts and `~/.local/lib/sh/env.sh` are strictly **POSIX `sh` (`#!/bin/sh`)** — validated with `sh -n` and `dash -n`. No bashisms, no fractional `sleep` assumptions (`dots_sleep`), no GNU-only `timeout`/`grep` flags (`dots_run_timeout`), no predictable `$$` temp files (`dots_mktemp_dir` + `trap`).
  - `XDG_RUNTIME_DIR` never resolves to shared `/tmp` or `/var/tmp` (creates private `0700` `runtime-<uid>` when absent).
  - `PATH` precedence is normalized by `dots_init_env` in `~/.local/lib/sh/env.sh`: `$HOME/bin` first, `$HOME/.local/bin` second, ahead of system prefixes. `PYTHONDONTWRITEBYTECODE=1` prevents `__pycache__` in `~/bin`.

### 2. Tracked Files Map

| Area | Files | Purpose |
| --- | --- | --- |
| **Shared POSIX Lib & Deployer** | `.local/lib/sh/env.sh`, `bin/dots-apply` | OS/prefix/tmpdir detection, safe `XDG_RUNTIME_DIR` (`0700`), deterministic `PATH`, `mktemp`, portable `timeout`/fractional `sleep`, canonical path resolution, shared HiDPI scaling math, and platform overlay symlink deployer. |
| **Shell & CLI** | `.profile`, `.bashrc`, `.zshrc`, `.aliases` | Minimal shells sourcing `env.sh` + optional `~/.config/shell/local.sh`; subshell-isolated `upd()` supporting `pkg`, `nixos-rebuild`, `apk`, `apt-get`, `pacman`, `dnf`, `zypper`, `xbps-install`, `pkg_add`, `brew`. |
| **Dev Tools** | `.gitconfig`, `.tmux.conf`, `.config/nvim/init.lua`, `.gemini/config/config.json` | Git workflow including untracked `~/.gitconfig.local`; tmux (`Ctrl-a` prefix) and Neovim (`unnamedplus`, dark) wired to the platform-agnostic `clip` wrapper. |
| **Clipboard & MIME** | `bin/clip`, `bin/termux-clip`, `bin/xdg-open`, `.config/mimeapps.list`, `.local/share/applications/*.desktop` | Agnostic clipboard dispatcher (`wl-copy` → `termux-clip` → `xclip`/`xsel` → `pbcopy` → OSC 52/cache); hardened X11/XFixes `termux-clip` (dynamic `libX11`, sender `INCR`, `flock` singleton, async `Termux:API`, ICCCM timestamps); multi-arg context-aware `xdg-open`. |
| **Suckless Sources & Builder** | `src/suckless/{dwm,dmenu,st,slstatus,patches}/`, `bin/suckless`, `bin/dmenu-files` | Vendored upstream sources with documented patches in `src/suckless/patches/README.md`: `st` compiled natively with `monospace:size=10` (no `~/bin/st` wrapper needed); `dwm` `MOD+Shift+p` `dmenu-files` + `SHCMD` via `sh`; `slstatus` 32-bit/bounds/BSD/Android/`$HOME` fixes. |
| **Unified X11 Session & GPU** | `.xinitrc`, `bin/dwm-session`, `bin/gpu-stack` | Shared `dwm-session` lifecycle with deterministic teardown (zero orphaned PipeWire/udiskie/slstatus daemons); `gpu-stack` leaves Linux/NixOS/BSD drivers untouched (`native`) and runs capability-based hybrid Vulkan/Zink/VirGL selection on Termux/Android. |
| **Theme & Desktop Apps** | `.Xresources`, `.config/fontconfig/fonts.conf`, `.gtkrc-2.0`, `.config/gtk-{3.0,4.0}/settings.ini`, `.config/Thunar/uca.xml`, `.config/xfce4/*`, `.config/zathura/zathurarc`, `.config/mpv/mpv.conf` | Portable dark theme (`Adwaita-dark` + `Papirus-Dark`), XDG/XFCE/Thunar setup, and font baseline without hardcoded 2×/48px tablet constants. |
| **Platform Overlays** | `.local/share/dotfiles/os/{termux,linux,bsd}/` | Isolated OS overrides: `termux-dwm.sh` (atomic lock, subshell `umask`, FIFO-safe `logcat`), `termux-x11-prefs` (`desktop`/`touch`/`touch-direct`/`kbd`/`stylus`), `termux-doctor.sh`, `termux-steroids.sh` (Android-guarded), PulseAudio Android (`module-sles-sink`), and Termux:X11 profiles. |
| **Bootstrap & Packages** | `bin/bootstrap.sh`, `.local/share/package-manager/{termux,alpine}` | Cross-distro package installer (`doas/sudo sh -ec`), automatic `dots-apply --force`, opt-in `--with-agy` / `--gen-ssh-key`, NixOS skip, and `suckless install`. |
| **Documentation** | `docs/README.md`, `docs/DOTFILES.md`, `docs/SM-X400/GRAPHICS_STACK.md` | Architecture overview, [selective dotfiles strategy & runbook](DOTFILES.md), and [SM-X400 GPU stack diagnostics & benchmarks](SM-X400/GRAPHICS_STACK.md). |

### 3. Desktop Session Architecture (`dwm-session`, `.xinitrc` & `termux-dwm.sh`)

```text
Linux / Alpine / NixOS / BSD:
  startx -> ~/.xinitrc -> gpu-stack env (native no-op) -> dbus-run-session -> ~/bin/dwm-session

Termux / Android:
  termux-dwm.sh (supervisor, atomic lock, FIFO event loop)
   ├── 1. dots_resolve_display_scaling() -> DISPLAY_SCALE, X11_DPI, GDK/QT/XCURSOR
   ├── 2. gpu-stack env + VirGL bridge (if virgl) -> $XDG_RUNTIME_DIR/dwm-gpu-<N>.env (0600)
   ├── 3. PulseAudio health check / deadlock recovery (module-sles-sink)
   ├── 4. termux-x11 :N -br -noreset -dpi <DPI> + termux-x11-prefs apply <profile>
   └── 5. dbus-run-session -> ~/bin/dwm-session
          ├── ~/.xprofile + xrdb merge (.Xresources -> .Xresources.platform -> .Xresources.local)
          ├── gnome-keyring-daemon (secrets) + termux-clip daemon + slstatus + autostart.sh
          └── dwm (foreground child + EXIT trap for deterministic daemon teardown)
```

### 4. Critical Platform Invariants (Do Not Break)

- **GPU stack on Termux/Android (`SM-X400` / Mali-G68)**:
  - Never install `vulkan-loader-android`; keep `vulkan-loader-generic` + `XDG_DATA_DIRS` including `$PREFIX/share`.
  - Keep Mesa `virpipe` + `MESA_LOADER_DRIVER_OVERRIDE=kms_swrast` + `LIBGL_KOPPER_DISABLE=1` + `MESA_EXTENSION_OVERRIDE=-GL_EXT_multisampled_render_to_texture` + Chromium `--use-angle=gles-egl --gpu-rasterization-msaa-sample-count=0` paired (prevents WebGL2 AA `0x8d56` crashes).
  - On non-Android Unix (Linux/NixOS/BSD/macOS), `gpu-stack` defaults to `native` and never injects `LIBGL_ALWAYS_SOFTWARE=1`.
- **PulseAudio on Termux/Android**:
  - Keep `module-sles-sink` in `os/termux/.config/pulse/default.pa` (`module-aaudio-sink` deadlocks on Android 16 / Exynos).
  - Loopback TCP (`127.0.0.1`) is disabled by default for security; uncomment only if explicitly using `PULSE_SERVER=127.0.0.1` inside `proot`.
- **Termux:X11 preferences (`termux-x11-prefs`)**:
  - `termux-x11-preference` truncates values containing `:`, so `extra_keys_config` stays colon-free.
  - `-noreset` on `termux-x11` prevents X.Org Server Reset from wiping `Xft.dpi` in `RESOURCE_MANAGER`.
- **Suckless builds (`~/bin/suckless`)**:
  - `config.def.h` is the tracked source of truth; `suckless` automatically syncs `config.def.h` → `config.h` when newer.
  - All local C customizations are cataloged in [`src/suckless/patches/README.md`](../src/suckless/patches/README.md).

### 5. Verification Workflow

```sh
~/bin/dots-apply --force            # Deploy current OS platform overlay
~/bin/suckless install              # Rebuild dwm, dmenu, st, slstatus into ~/.local/bin
~/bin/termux-doctor.sh --skip-live  # Static health & use-case audit (Termux)
~/bin/termux-dwm.sh --status        # Session, scaling, VirGL, clipboard, audio, GPU probe
~/bin/termux-dwm.sh --audit         # Live X11/Vulkan/GLX/EGL/VirGL verification
~/bin/clip status                   # Active clipboard backend check
~/bin/gpu-stack probe               # Graphics capability probe
```
