# Architecture & LLM Reference

## 1. Layered Repository Model (Common POSIX + Platform Overlays + Local)

- **Bare Git layout**: Git dir is `~/.cfg`, work-tree is `$HOME`, `status.showUntrackedFiles = no`, default branch `main`.
  - **Always** run Git commands against dotfiles via `git --git-dir="$HOME/.cfg" --work-tree="$HOME" ...` (or the `config` alias).
  - Never commit compiled `.o`/binaries under `~/src/suckless/` or host-local overrides (`~/.gitconfig.local`, `~/.config/shell/local.sh`, `~/.Xresources.local`).
- **Three configuration layers** (see [`docs/DOTFILES.md`](DOTFILES.md) for the full selective management strategy, resolution matrix, and operational runbook):
  1. **Common OS-agnostic layer** (directly in `$HOME`): works out of the box on Linux desktop, Alpine/musl, NixOS, FreeBSD/OpenBSD/NetBSD, macOS, and Termux with zero Android-only files or hardcoded 2×/48px tablet constants.
  2. **Platform overlays** (`~/.local/share/dotfiles/os/{termux,linux,bsd}/`): deployed selectively via `~/bin/dots-apply` (and `~/bin/bootstrap.sh`) as symlinks into `$HOME`:
     - `os/termux/`: Termux:X11 input profiles, PulseAudio Android (`module-sles-sink`, loopback TCP disabled by default), `.termux/termux.properties`, `.termux/boot/start-sshd`, tablet fontconfig/Xresources (`rgba=none`), and `termux-{dwm,doctor,steroids}.sh` + `termux-x11-prefs`.
     - `os/linux/` & `os/bsd/`: 1× (`96 DPI`, `24px` cursor) `.Xresources.platform` baseline; `os/linux/` additionally ships `.config/keyd/default.conf` (CapsLock `overload(control, esc)` + Space-hold Vim navigation layer) and `bin/keyd-apply`.
  3. **Host/user local overrides** (untracked): `~/.gitconfig.local`, `~/.config/shell/local.sh`, `~/.config/gpu/apps.local.conf`, `~/.Xresources.local`, `~/.config/termux-x11/local.conf`, `~/.config/termux-x11/default-profile`, `~/.xprofile`, `~/.config/dwm/autostart.sh`.
- **Portability & security invariants**:
  - All shell scripts and `~/.local/lib/sh/env.sh` are strictly **POSIX `sh` (`#!/bin/sh`)** — validated with `sh -n` and `dash -n`. No bashisms, no fractional `sleep` assumptions (`dots_sleep`), no GNU-only `timeout`/`grep` flags (`dots_run_timeout`), no predictable `$$` temp files (`dots_mktemp_dir` + `trap`).
  - `XDG_RUNTIME_DIR` never resolves to shared `/tmp` or `/var/tmp` (creates private `0700` `runtime-<uid>` when absent).
  - `PATH` precedence is normalized by `dots_init_env` in `~/.local/lib/sh/env.sh`: `$HOME/bin` first, `$HOME/.local/bin` second, ahead of system prefixes. `PYTHONDONTWRITEBYTECODE=1` prevents `__pycache__` in `~/bin`.

## 2. Tracked Files Map

| Area | Files | Purpose |
| --- | --- | --- |
| **Shared POSIX Lib, Deployer & Doctor** | `.local/lib/sh/env.sh`, `bin/dots-apply`, `bin/dots-doctor` | OS/prefix/tmpdir detection, safe `XDG_RUNTIME_DIR` (`0700`), deterministic `PATH`, `mktemp`, portable `timeout`/fractional `sleep`, canonical path resolution, shared HiDPI scaling math, platform overlay symlink deployer, and cross-platform/cross-device health, ABI, Fontconfig, GPU & runtime auditor. |
| **Shell & CLI** | `.profile`, `.zprofile`, `.bashrc`, `.zshrc`, `.aliases`, `.local/lib/sh/interactive.sh`, `.config/fish/config.fish`, `.config/starship.toml`, `.config/bat/config` | Minimal POSIX/bash/zsh/fish login & interactive shells sourcing `env.sh`, shared `interactive.sh` (modern CLI replacements: `eza` icons, `zoxide --cmd cd`, `fd`, `bat`, `fzf` previews/keybindings, shell-agnostic Starship prompt), and optional `~/.config/shell/local.sh`; subshell-isolated `upd()` supporting `pkg`, `nixos-rebuild`, `apk`, `apt-get`, `pacman`, `dnf`, `zypper`, `xbps-install`, `pkg_add`, `brew`. |
| **Dev Tools** | `.gitconfig`, `.tmux.conf`, `.config/zellij/config.kdl`, `.config/nvim/init.lua`, `.gemini/config/config.json` | Git workflow including untracked `~/.gitconfig.local`; tmux (`Ctrl-a` prefix), Zellij (`dots` theme, compact layout), and Neovim (`unnamedplus`, dark) wired to the platform-agnostic `clip` wrapper. |
| **Clipboard & MIME** | `bin/clip`, `bin/termux-clip`, `bin/xdg-open`, `.config/mimeapps.list`, `.local/share/applications/*.desktop` | Agnostic clipboard dispatcher (`wl-copy` → `termux-clip` → `xclip`/`xsel` → `pbcopy` → OSC 52/cache); hardened X11/XFixes `termux-clip` (dynamic `libX11`, sender `INCR`, `flock` singleton, async `Termux:API`, ICCCM timestamps); multi-arg context-aware `xdg-open`. |
| **Suckless Sources & Builder** | `src/suckless/{dwm,dmenu,st,slstatus,patches}/`, `bin/suckless`, `bin/dmenu_run`, `bin/dmenu-files` | Vendored upstream sources with documented patches in `src/suckless/patches/README.md`: `st` compiled natively with `BlexMono Nerd Font:size=10` (fallback `monospace:size=10`, no `~/bin/st` wrapper needed); `dwm` `MOD+p` decoupled GPU-aware `dmenu_run`, `MOD+Shift+p` `dmenu-files`, `SHCMD` via `sh`; `slstatus` 32-bit/bounds/BSD/Android/`$HOME` fixes. |
| **Unified X11 Session & GPU** | `.xinitrc`, `bin/dwm-session`, `bin/gpu-stack`, `bin/gpu`, `.config/gpu/apps.conf` | Shared `dwm-session` lifecycle with deterministic teardown (zero orphaned PipeWire/udiskie/slstatus daemons); `gpu-stack` leaves Linux/NixOS/BSD drivers untouched (`native`) and on Termux keeps `dwm` isolated in software (`llvmpipe`, `DWM_SESSION_ISOLATE=1`) while defaulting Mali devices with `~/.local/opt/panvk/` to `panvk-zink` (direct `/dev/mali0` PanVK Vulkan `1.3.370` + Mesa Zink GL `4.2`, zero VirGL daemon) with instant per-app `--profile <panvk\|panvk-zink\|virgl\|swrast>` fallback via `gpu`, consumed by `bin/dmenu_run` and `bin/xdg-open`. |
| **Theme & Desktop Apps** | `.Xresources`, `.config/fontconfig/fonts.conf`, `.gtkrc-2.0`, `.config/gtk-{3.0,4.0}/settings.ini`, `.config/Thunar/uca.xml`, `.config/tumbler/tumbler.rc`, `.config/xfce4/*`, `.config/zathura/zathurarc`, `.config/mpv/mpv.conf` | Portable dark theme (`Adwaita-dark` + `Papirus-Dark`), XDG/XFCE/Thunar + Xarchiver (`thunar-archive-plugin`) + Tumbler + GVFS setup, and font baseline without hardcoded 2×/48px tablet constants. |
| **Platform Overlays** | `.local/share/dotfiles/os/{termux,linux,bsd}/` | Isolated OS overrides: `termux-dwm.sh` (atomic lock, subshell `umask`, FIFO-safe `logcat`), `termux-x11-prefs` (`desktop`/`touch`/`touch-direct`/`kbd`/`stylus`), `termux-doctor.sh`, `termux-steroids.sh` (Android-guarded), PulseAudio Android (`module-sles-sink`), and Termux:X11 profiles. |
| **Bootstrap & Packages** | `bin/bootstrap.sh`, `.local/share/package-manager/{termux,alpine}` | Cross-distro package installer (`doas/sudo sh -ec`), automatic `dots-apply --force`, automatic SHA-256 verified PanVK `mali_kbase` staging (`~/.local/opt/panvk/` + `wsi-shims/`) on Termux Mali devices (`--with-panvk` / `--without-panvk`), opt-in `--with-agy` / `--gen-ssh-key`, NixOS skip, and `suckless install`. |
| **Documentation** | `docs/README.md`, `docs/DOTFILES.md`, `docs/SM-X400/GRAPHICS_STACK.md` | Architecture overview, [selective dotfiles strategy & runbook](DOTFILES.md), and [SM-X400 GPU stack diagnostics & benchmarks](SM-X400/GRAPHICS_STACK.md). |

## 3. Desktop Session Architecture (`dwm-session`, `.xinitrc` & `termux-dwm.sh`)

```text
Linux / Alpine / NixOS / BSD:
  startx -> ~/.xinitrc -> gpu-stack env (native no-op) -> dbus-run-session -> ~/bin/dwm-session

Termux / Android:
  termux-dwm.sh (supervisor, atomic lock, FIFO event loop)
   ├── 1. dots_resolve_display_scaling() -> DISPLAY_SCALE, X11_DPI, GDK/QT/XCURSOR
   ├── 2. gpu-stack env (dwm llvmpipe isolation + Vulkan ICD) + VirGL bridge (native GLES) -> $XDG_RUNTIME_DIR/dwm-gpu-<N>.env (0600)
   ├── 3. PulseAudio health check / deadlock recovery (module-sles-sink)
   ├── 4. termux-x11 :N -br -noreset -dpi <DPI> + termux-x11-prefs apply <profile>
   └── 5. dbus-run-session -> ~/bin/dwm-session
          ├── ~/.xprofile + xrdb merge (.Xresources -> .Xresources.platform -> .Xresources.local)
          ├── gnome-keyring-daemon (secrets) + termux-clip daemon + slstatus + autostart.sh
          └── dwm (foreground child + EXIT trap for deterministic daemon teardown)
```

## 4. Critical Platform Invariants (Do Not Break)

- **GPU stack on Termux/Android (`SM-X400` / Mali-G68 MP5)**:
  - Never install `vulkan-loader-android` and keep `mesa-vulkan-icd-swrast` removed; keep `vulkan-loader-generic` + `libxcb` + `libxshmfence` + `libandroid-shmem` + `pipetto-crypto-vulkan-icd-wrapper` + `angle-android` + `virglrenderer-android` + `XDG_DATA_DIRS` including `$PREFIX/share`.
  - Keep `dwm` and the base X11 shell isolated in software (`llvmpipe` / `LIBGL_ALWAYS_SOFTWARE=1` via `DWM_SESSION_ISOLATE=1`).
  - **Primary backend (`panvk-zink`):** `bootstrap.sh` stages SHA-256 verified `panvk-kbase-v27.0.0` (`libvulkan_panfrost-android-aarch64.so`) + `panfrost_icd.aarch64.json` + 9 versioned XCB/xshmfence symlinks in untracked `~/.local/opt/panvk/wsi-shims/` (never mutating `$PREFIX/lib`). `gpu-stack` verifies X11 WSI (`VK_KHR_xcb/xlib_surface`), `VK_EXT/KHR_robustness2(nullDescriptor)` and `VK_EXT_extended_dynamic_state`, and selects `panvk-zink` automatically on `termux-dwm.sh` boot (zero VirGL daemon needed; `gpu`/`dmenu_run`/`xdg-open` run OpenGL 4.2 + GLES 3.1 + Vulkan 1.3.370 directly on `/dev/mali0` rootless).
  - **Instant fallback (`virgl` / `swrast`):** `gpu --profile virgl <app>` (or `DWM_GPU_MODE=virgl` / `DWM_PREFER_PANVK=0`) reverts cleanly to `virpipe` → `virgl_test_server_android` (`native` GLES default — `--angle-vulkan` corrupts Chromium Skia `R8`/alpha glyph atlases) with all Mesa 26.3 VirGL guards (`LIBGL_KOPPER_DISABLE=1`, `MESA_EXTENSION_OVERRIDE=-GL_EXT_multisampled_render_to_texture`, Chromium `--use-angle=gles-egl --gpu-rasterization-msaa-sample-count=0`).
  - Standardized GPU app binding lives in `~/.config/gpu/apps.conf` (plus optional untracked `~/.config/gpu/apps.local.conf` with `!pattern` opt-out); `~/bin/dmenu_run` and `~/bin/xdg-open` query `gpu --match` so apps like `chromium-browser` and `mpv` launch hardware-accelerated automatically while upstream `src/suckless/dmenu/dmenu_run` stays unmodified.
  - On non-Android Unix (Linux/NixOS/BSD/macOS), `gpu-stack` defaults to `native` (never injects `LIBGL_ALWAYS_SOFTWARE=1`) and `~/bin/gpu` executes `exec "$@"` as a clean no-op (or delegates to `GPU_OFFLOAD_CMD` if explicitly set, e.g., `prime-run`).
- **PulseAudio on Termux/Android**:
  - Keep `module-sles-sink` in `os/termux/.config/pulse/default.pa` (`module-aaudio-sink` deadlocks on Android 16 / Exynos) and `autospawn = no` in `os/termux/.config/pulse/client.conf` (prevents orphaned immortal daemons; `termux-dwm.sh` manages PulseAudio lifecycle deterministically).
  - Loopback TCP (`127.0.0.1`) is disabled by default for security; uncomment only if explicitly using `PULSE_SERVER=127.0.0.1` inside `proot`.
- **Media playback on Termux/Android**:
  - Install `mpv-x` (not headless `mpv`) so X11 GPU contexts (`x11vk`, `x11egl`, `x11`) are compiled in.
- **Termux:X11 preferences (`termux-x11-prefs`)**:
  - `termux-x11-preference` truncates values containing `:`, so `extra_keys_config` stays colon-free.
  - `-noreset` on `termux-x11` prevents X.Org Server Reset from wiping `Xft.dpi` in `RESOURCE_MANAGER`.
- **Suckless builds (`~/bin/suckless`)**:
  - `config.def.h` is the tracked source of truth; `suckless` automatically syncs `config.def.h` → `config.h` when newer.
  - All local C customizations are cataloged in [`src/suckless/patches/README.md`](../src/suckless/patches/README.md).

## 5. Verification Workflow

```sh
~/bin/dots-apply --force            # Deploy current OS platform overlay
~/bin/suckless install              # Rebuild dwm, dmenu, st, slstatus into ~/.local/bin
~/bin/dots-doctor --skip-live       # Cross-platform behavioral health, ABI, font, GPU & runtime audit (zero-mutation default; alias: termux-doctor.sh)
~/bin/dots-doctor --active-probes   # Optional active probes (e.g. headless nvim/tmux runtime verification)
~/bin/termux-dwm.sh --status        # Session, scaling, VirGL, clipboard, audio, GPU probe
~/bin/termux-dwm.sh --audit         # Live X11/Vulkan/GLX/EGL/VirGL verification
~/bin/clip status                   # Active clipboard backend check
~/bin/gpu-stack probe               # Graphics capability probe
```
