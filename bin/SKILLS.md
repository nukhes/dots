# Operational Scripts Skills (`~/bin/`)

Guidelines and workflows for coding agents editing or running scripts in `~/bin/` (Layer 1 — common, OS-agnostic POSIX executables).

> **Important:** Documentation files in `~/bin/` (including this `SKILLS.md`) must stay non-executable (`chmod 644`) so `dmenu_path` (`stest -flx`) and shell tab completion never expose them as commands. `~/bin/bootstrap.sh` skips `*.md` when setting `chmod u+x` on `~/bin/*`.

---

## 1. Strict POSIX `sh` & Security Invariants

Every script in `~/bin/` must obey these rules (verified by `~/bin/dots-doctor` Section 3):

- **Shebang**: `#!/bin/sh` with `set -eu` (or `set -u` for session/audit scripts that handle non-zero exit codes explicitly).
- **Zero bashisms**: No `[[ ]]`, `local`, arrays, `${BASH_SOURCE}`, `source`, `wait -n -p`, or `echo -e`. Always validate with:
  ```sh
  sh -n "$HOME/bin/<script>"
  command -v dash >/dev/null 2>&1 && dash -n "$HOME/bin/<script>"
  ```
- **Source shared POSIX library**:
  ```sh
  [ -r "$HOME/.local/lib/sh/env.sh" ] && . "$HOME/.local/lib/sh/env.sh"
  ```
- **Portable primitives (from `env.sh`)**:
  - Temp dirs: `dots_mktemp_dir "<tag>"` + `trap` cleanup on `EXIT INT TERM HUP` (never predictable `$$` files in `/tmp`).
  - Timeouts: `dots_run_timeout <sec> <cmd...>` (never assume GNU `timeout -k`).
  - Sub-second sleeps: `dots_sleep <sec>` (never assume fractional POSIX `sleep`).
  - Canonical paths: `dots_canonical_path <path>` (never assume GNU `readlink -f`).
  - Shell quoting: `dots_sh_quote <str>`.
  - Numeric `awk`: always prefix with `LC_ALL=C awk` (protects against comma-decimal locales like `pt_BR.UTF-8`).
- **Privacy & hygiene**:
  - Never accept `/tmp`, `/var/tmp`, or raw `$TMPDIR` as `XDG_RUNTIME_DIR` (use `dots_init_xdg` -> `0700` `runtime-<uid>`).
  - Run `umask 077` inside a subshell `(umask 077 && ...)` when creating `0600`/`0700` files so caller `umask` never leaks.
  - Keep `PYTHONDONTWRITEBYTECODE=1` so `python3` scripts (`termux-clip`, inline socket probes) never create `~/bin/__pycache__`.

---

## 2. Script Inventory & Workflows

### `bootstrap.sh` — Cross-Unix Provisioner
Installs distro packages (from `~/.local/share/package-manager/<distro>`), deploys overlays (`dots-apply --force`), sets `chmod u+x` on non-symlink scripts in `~/bin/`, applies `keyd-apply` on non-NixOS Linux when `keyd` is installed, stages SHA-256 verified PanVK `mali_kbase` + 9 `wsi-shims/` on Termux Mali devices, and runs `suckless install` when X11/Xft headers are available.

```sh
~/bin/bootstrap.sh                  # Full bootstrap for detected distro
~/bin/bootstrap.sh --with-panvk     # Force/refresh PanVK staging in ~/.local/opt/panvk
~/bin/bootstrap.sh --without-panvk  # Skip PanVK staging on Termux Mali
~/bin/bootstrap.sh --with-agy       # Opt-in Antigravity CLI install (glibc Linux/Termux; skips musl/NixOS/BSD/macOS)
~/bin/bootstrap.sh --gen-ssh-key    # Opt-in interactive ~/.ssh/id_ed25519 generation
~/bin/bootstrap.sh alpine           # Override distro detection
```

Key invariants:
- **NixOS**: Detects `/etc/NIXOS` and skips imperative package installation and `keyd-apply`.
- **Privilege elevation**: Wraps package commands in `doas sh -ec` or `sudo sh -ec` on non-Termux non-root hosts.
- **PanVK staging (`~/.local/opt/panvk/`)**: Downloads pinned `PANVK_VERSION` (`v27.0.0`), verifies `PANVK_SHA256`, writes `panfrost_icd.aarch64.json`, and links 9 versioned XCB/xshmfence SONAMEs into `~/.local/opt/panvk/wsi-shims/` without ever mutating `$PREFIX/lib`.
- **Opt-in installs**: Keep `--with-agy` and `--gen-ssh-key` opt-in; never auto-generate empty-passphrase SSH keys or run unguarded upstream shell installers that mutate shell rc files (`--skip-path` patch check).

### `dots-apply` — Idempotent Platform Overlay Deployer
Symlinks files from `~/.local/share/dotfiles/os/<family>/` into `$HOME`.

```sh
~/bin/dots-apply --dry-run                # Preview changes for current OS
~/bin/dots-apply --dry-run --os linux     # Simulate Linux overlay
~/bin/dots-apply --dry-run --os bsd       # Simulate BSD overlay
~/bin/dots-apply --dry-run --os termux    # Simulate Termux overlay
~/bin/dots-apply --force                  # Deploy/relink (backs up conflicting dirs)
```

Key invariants:
- Rejects path traversal in `--os` (`*/*`, `*..*`, non-`[A-Za-z0-9._-]`) — tested by `dots-doctor`.
- Protects foreign symlinks (e.g., NixOS `/nix/store/*`) unless `--force` is passed.

### `dots-doctor` — Cross-Platform Behavioral Diagnostic Auditor
Zero-mutation auditor by default; executes behavioral probes (clean `env -i` login `sh`/`zsh` subshells, `LC_NUMERIC=pt_BR.UTF-8` HiDPI math, ELF/Mach-O ABI checks, suckless freshness, GPU policy/`dmenu_run`/`xdg-open` dry-runs, AF_UNIX socket liveness, PPK process budget, fontconfig/PUA glyph coverage, MIME/editor/clipboard checks).

```sh
~/bin/dots-doctor --skip-live                 # Standard CI/offline/agent verification
~/bin/dots-doctor --skip-live --active-probes # Include opt-in live probes (clipboard roundtrip, etc.)
~/bin/dots-doctor --skip-live --strict        # Exit 1 on any WARN or FAIL
~/bin/dots-doctor --os linux --skip-live      # Simulate another OS
~/bin/dots-doctor -d 0                        # Full audit including live X11/GLX/EGL/xrdb checks on :0
```

Audit sections:
1. Environment, Clean Subshells, Platform Traps & Dotfiles
2. Compute Resources (Hardware-Calibrated RAM, Swap & Disk)
3. Scripts, Suckless ABI/C Sanity, Terminfo & Packages
4. Behavioral Graphics Stack, GPU Policy, `dmenu_run` & `mpv` (+ `4b` Live X11 & Graphics Audit)
5. Process Hygiene, Orphans, D-Bus, Audio & SSH Security
6. Display, Termux:X11 Prefs & Real Fontconfig / Glyph Coverage
7. Data-Driven MIME/XDG, Editors, Archives & Clipboard

### `suckless` — Cross-OS Suckless Builder
See [`../src/suckless/SKILLS.md`](../src/suckless/SKILLS.md) for the complete build and patching workflow.

### `gpu-stack`, `gpu`, `dmenu_run`, `xdg-open` — Graphics & App Dispatch
- **`gpu-stack`**: Capability-based probe (`probe`, `env`, `virgl-cmd`, `audit`).
  - On Linux/NixOS/BSD/macOS: defaults to `native` (never injects `LIBGL_ALWAYS_SOFTWARE=1`).
  - On Termux: keeps base `dwm` isolated in software (`DWM_SESSION_ISOLATE=1` / `llvmpipe`), checks real capabilities (`VK_KHR_xcb/xlib_surface`, `VK_EXT/KHR_robustness2(nullDescriptor)`, `VK_EXT_extended_dynamic_state`), and selects `panvk-zink` automatically when `~/.local/opt/panvk/` passes; falls back cleanly to `virgl` (`native` GLES — never default to `--angle-vulkan`, which corrupts Chromium Skia `R8` glyph atlases) or `swrast`.
- **`gpu`**: On-demand hardware launcher & declarative app-policy engine reading `~/.config/gpu/apps.conf` + untracked `~/.config/gpu/apps.local.conf` (`!pattern` opt-out).
  ```sh
  ~/bin/gpu --list
  ~/bin/gpu --match chromium-browser
  ~/bin/gpu --dry-run chromium-browser
  ~/bin/gpu --profile virgl chromium-browser
  ~/bin/gpu --profile panvk-zink glxinfo -B
  ~/bin/gpu --profile swrast glxgears
  ```
  - On non-Termux Unix: `exec "$@"` no-op unless `GPU_OFFLOAD_CMD` (e.g., `prime-run`) is set.
  - Preserves caller overrides when hydrating `$XDG_RUNTIME_DIR/dwm-gpu-<N>.env`.
  - Enforces VirGL Mesa 26.3 guards (`LIBGL_KOPPER_DISABLE=1`, `MESA_EXTENSION_OVERRIDE=-GL_EXT_multisampled_render_to_texture`, Chromium `--use-angle=gles-egl --gpu-rasterization-msaa-sample-count=0`).
- **`dmenu_run`**: Precedes `~/.local/bin/dmenu_run` in `PATH`, forwards all CLI flags to `dmenu`, queries `gpu --match` for single non-compound commands, and supports non-interactive testing via `DMENU_RUN_DRY_RUN=1 DMENU_PATH_BIN=cat DMENU_BIN=cat`.
- **`xdg-open`**: Multi-arg context-aware opener querying `gpu --match` on resolved `.desktop` executables (with `--detached` so VirGL survives short-lived launchers like `gio open`).

### `dwm-session` — Unified X11 Session Lifecycle
Shared by `~/.xinitrc` (Linux/Alpine/NixOS/BSD) and `termux-dwm.sh` (Termux:X11).
- Sets `XDG_DATA_DIRS`, disables `gvfsd-fuse` when `/dev/fuse` is unavailable (`GVFS_DISABLE_FUSE=1`), sources `~/.xprofile`, resolves HiDPI scaling, merges Xresources in deterministic order (`.Xresources` -> `.Xresources.platform` -> `.Xresources.local` -> dynamic DPI/cursor), starts desktop PipeWire/udiskie (non-Termux), `gnome-keyring-daemon`, `termux-clip` daemon (Termux default), `slstatus`, and `~/.config/dwm/autostart.sh`.
- Runs `dwm` as a foreground child (not `exec`) so the `EXIT` trap tears down all tracked daemons in reverse startup order with zero orphans.

### `clip`, `termux-clip`, `dmenu-files`
- **`clip`**: Agnostic clipboard dispatcher (`wl-copy` -> `termux-clip` IPC -> `xclip`/`xsel` -> `pbcopy` -> `termux-clip` -> OSC 52 + `0600` cache). Subcommands: `copy`, `paste`, `clear`, `status`, `backend`.
- **`termux-clip`**: Hardened Python X11/XFixes bridge (dynamic `libX11`, sender `INCR`, `flock` singleton, async `Termux:API`, ICCCM timestamps).
- **`dmenu-files`**: Non-hidden file picker under `$HOME` (`fd` with POSIX `find` fallback). Supports `--root`, `--lines`, `--prompt`, `--print`, `--list`, `--check-deps`, and forwards `dmenu` flags (including `-h <pixels>` for `lineheight`).

---

## 3. Verification Commands After Editing Any Script

```sh
# 1. Syntax check across all POSIX scripts in ~/bin
for f in "$HOME"/bin/*; do
    [ -f "$f" ] || continue
    case "$f" in *.md) continue ;; esac
    head -n 1 "$f" | grep -q '^#!/bin/sh' || continue
    sh -n "$f"
    command -v dash >/dev/null 2>&1 && dash -n "$f"
done

# 2. Behavioral verification
~/bin/dots-doctor --skip-live
printf 'chromium-browser\n' | DMENU_RUN_DRY_RUN=1 DMENU_PATH_BIN=cat DMENU_BIN=cat ~/bin/dmenu_run
~/bin/gpu --dry-run chromium-browser
~/bin/dmenu-files --check-deps
```
