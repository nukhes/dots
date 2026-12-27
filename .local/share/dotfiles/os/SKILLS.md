# Platform Overlays Skills (`~/.local/share/dotfiles/os/`)

Operational guide for coding agents modifying OS-specific dotfiles in Layer 2 (`termux/`, `linux/`, `bsd/`).

> **CRITICAL:** Place documentation files ONLY in this parent `os/` directory (never inside `os/termux/`, `os/linux/`, or `os/bsd/`). `~/bin/dots-apply` recursively symlinks every regular file and symlink inside `os/<family>/` directly into `$HOME/<relative-path>`.

---

## 1. Golden Rule of Platform Overlays

- **NEVER** run `config add` on a deployed symlink in `$HOME` (such as `~/bin/termux-dwm.sh`, `~/.config/pulse/default.pa`, `~/.Xresources.platform`, or `~/bin/keyd-apply`).
- **ALWAYS** create, edit, and stage the real source file inside `~/.local/share/dotfiles/os/<family>/`:
  ```sh
  # 1. Edit or add under os/<family>/
  $EDITOR "$HOME/.local/share/dotfiles/os/linux/.config/foo/bar.conf"

  # 2. Preview and deploy symlinks into $HOME
  ~/bin/dots-apply --dry-run
  ~/bin/dots-apply --force

  # 3. Stage the source file inside os/<family>/ (NOT the symlink in $HOME)
  git --git-dir="$HOME/.cfg" --work-tree="$HOME" add \
      "$HOME/.local/share/dotfiles/os/linux/.config/foo/bar.conf"
  ```
- **When deleting an overlay file**, also remove its orphaned symlink from `$HOME` (`dots-apply` does not auto-prune removed overlay entries):
  ```sh
  git --git-dir="$HOME/.cfg" --work-tree="$HOME" rm \
      "$HOME/.local/share/dotfiles/os/<family>/<relpath>"
  rm -f "$HOME/<relpath>"
  ```

---

## 2. Overlay Family Mapping (`dots_os_family` in `env.sh`)

| Directory | Matched OSes | Deployed Contents |
| --- | --- | --- |
| `os/termux/` | Termux / Android | `.Xresources.platform` (`rgba=none`), `.config/fontconfig/conf.d/90-tablet-no-subpixel.conf`, `.config/pulse/{client.conf,daemon.conf,default.pa}`, `.config/termux-x11/{base.conf,profiles/*.conf}`, `.termux/{termux.properties,boot/start-sshd}`, `bin/{agy,termux-doctor.sh,termux-dwm.sh,termux-steroids.sh,termux-x11-prefs}` |
| `os/linux/` | Linux desktop, Alpine/musl, NixOS | `.Xresources.platform` (`Xft.dpi: 96`, `Xcursor.size: 24`), `.config/keyd/default.conf`, `bin/keyd-apply` |
| `os/bsd/` | FreeBSD, OpenBSD, NetBSD, DragonFly | `.Xresources.platform` (`Xft.dpi: 96`, `Xcursor.size: 24`) |

Cross-OS simulation commands:
```sh
~/bin/dots-apply --dry-run --os termux
~/bin/dots-apply --dry-run --os linux
~/bin/dots-apply --dry-run --os bsd
```

---

## 3. Termux Overlay (`os/termux/`) Invariants

All scripts under `os/termux/bin/` must remain strictly **POSIX `sh` (`#!/bin/sh`)** validated with `sh -n` and `dash -n`.

### `termux-dwm.sh` — Session Supervisor
- Uses an atomic lock, subshell `umask 077` for `0600` runtime snapshot `$XDG_RUNTIME_DIR/dwm-gpu-<N>.env`, and a kernel-blocking POSIX FIFO (`$XDG_RUNTIME_DIR/dwm-events-<N>.fifo`, zero idle CPU polling).
- Launches `termux-x11` with **`-br -noreset -dpi "$X11_DPI"`** (`-noreset` prevents X.Org Server Reset from wiping `RESOURCE_MANAGER` / `Xft.dpi` before `dwm` connects).
- Keeps `dwm` isolated in software (`llvmpipe` / `DWM_SESSION_ISOLATE=1`); defaults Mali devices with `~/.local/opt/panvk/` to `panvk-zink` (zero VirGL daemon needed), with fallback to VirGL `native` or `swrast`.
- Useful commands:
  ```sh
  ~/bin/termux-dwm.sh --bg             # Start detached session
  ~/bin/termux-dwm.sh --profile kbd    # Switch Termux:X11 input profile
  ~/bin/termux-dwm.sh --apply-prefs    # Reconcile prefs without restarting dwm
  ~/bin/termux-dwm.sh --status         # Session, scaling, VirGL, audio, prefs, GPU status
  ~/bin/termux-dwm.sh --audit          # Live X11/Vulkan/GLX/EGL/VirGL audit
  ~/bin/termux-dwm.sh --stop           # Deterministic reverse-order teardown
  ```

### `termux-x11-prefs` & `.config/termux-x11/`
- Declarative, idempotent preference manager with layers: `base.conf` -> `profiles/<profile>.conf` (`desktop`, `touch`, `touch-direct`, `kbd`, `stylus`) -> optional untracked `~/.config/termux-x11/local.conf` -> `--set KEY=VALUE`.
- **Colon restriction**: `termux-x11-preference` truncates values containing `:`. Keep `extra_keys_config` and all config values colon-free.
- **Native resolution**: Keep `displayResolutionMode=native` and `displayStretch=false` (avoid `scaled` blur; HiDPI scaling is handled via `Xft.dpi` + `GDK_SCALE`/`GDK_DPI_SCALE` + `QT_SCALE_FACTOR` + Chromium `--force-device-scale-factor`).
- Commands: `apply`, `diff`, `show`, `profiles`, `default`, `current` (supports `--dry-run`, `--force`, `--verify`, `--set KEY=VALUE`).

### PulseAudio (`.config/pulse/`)
- Keep **`module-sles-sink`** in `default.pa` (`module-aaudio-sink` deadlocks on Android 16 / Exynos).
- Keep **`autospawn = no`** in `client.conf` (prevents immortal orphaned daemons with `--exit-idle-time=-1`; `termux-dwm.sh` owns PulseAudio lifecycle).
- Keep TCP loopback (`127.0.0.1`) **disabled by default** for security (only uncomment explicitly if `proot` requires `PULSE_SERVER=127.0.0.1`).

### `agy` Wrapper (`os/termux/bin/agy`)
- Resolves the real `~/.local/bin/agy` binary (never loops on itself, keeps `~/.local/bin/agy` untouched for built-in self-updates).
- Exports `DBUS_SESSION_BUS_ADDRESS="disabled:"` when no D-Bus session bus is active to prevent `godbus`/`gnome-keyring-daemon` startup deadlocks and leaked `dbus-daemon` processes on Termux.

### `termux-doctor.sh` & `termux-steroids.sh`
- `termux-doctor.sh` is a backwards-compatible shim calling `exec "$HOME/bin/dots-doctor" "$@"`. Put all new diagnostic checks in `~/bin/dots-doctor`, not here.
- `termux-steroids.sh` must stay strictly Android/Termux-guarded, root-checked (`tsu`), and reversible (`--apply`, `--reset`, `--status`) without disabling thermal throttling or zRAM swap.

### Tablet Fontconfig & Xresources
- Keep `rgba=none` in `.Xresources.platform` and `90-tablet-no-subpixel.conf` (prevents colored subpixel fringes on rotatable tablet displays).

---

## 4. Linux Overlay (`os/linux/`) Invariants

- `.Xresources.platform`: Maintain 1x desktop baseline (`Xft.dpi: 96`, `Xcursor.size: 24`). Per-monitor HiDPI overrides belong in untracked Layer-3 `~/.Xresources.local`.
- `.config/keyd/default.conf` & `bin/keyd-apply`:
  - Maps CapsLock to `overload(control, esc)` and Space-hold Vim navigation layer.
  - Validate with `~/bin/keyd-apply --check` and preview with `~/bin/keyd-apply --dry-run`.
  - On **NixOS**, `keyd-apply` intentionally exits 0 as a no-op (manage `services.keyd` declaratively).
  - Never mutate `/etc/keyd/default.conf` without `keyd-apply` validation (`[ids]`/`[main]` + `keyd check`).

---

## 5. BSD Overlay (`os/bsd/`) Invariants

- `.Xresources.platform`: Maintain 1x baseline (`Xft.dpi: 96`, `Xcursor.size: 24`).
- Keep any BSD-specific helpers strictly POSIX `sh` with zero GNU flags (`stat -f`, no `readlink -f`, no `timeout -k`).

---

## 6. Verification Checklist

```sh
# Syntax-check all overlay scripts
for f in "$HOME"/.local/share/dotfiles/os/*/bin/*; do
    [ -f "$f" ] || continue
    sh -n "$f"
    command -v dash >/dev/null 2>&1 && dash -n "$f"
done

# Verify convergence and cross-OS dry-runs
~/bin/dots-apply --dry-run --os termux
~/bin/dots-apply --dry-run --os linux
~/bin/dots-apply --dry-run --os bsd
~/bin/dots-apply --force
~/bin/dots-doctor --skip-live
```
