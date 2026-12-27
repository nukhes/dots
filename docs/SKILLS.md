# Dotfiles Operational Skills (`~/.cfg` Bare Repository)

Actionable runbooks and invariants for coding agents operating in this cross-Unix POSIX dotfiles repository (`~/.cfg` bare Git dir, `$HOME` work-tree).

For architectural background, see [`AGENTS.md`](AGENTS.md), [`DOTFILES.md`](DOTFILES.md), [`README.md`](README.md), and [`SM-X400/GRAPHICS_STACK.md`](SM-X400/GRAPHICS_STACK.md).

---

## Directory Skills Index

Consult the local `SKILLS.md` before modifying files in any of these areas:

| Scope | File | Covers |
| --- | --- | --- |
| **Suckless hardfork** | [`../src/suckless/SKILLS.md`](../src/suckless/SKILLS.md) | `~/bin/suckless` build/install, `config.def.h` sync, 1-by-1 patching, theme/font rules, C invariants |
| **Operational scripts** | [`../bin/SKILLS.md`](../bin/SKILLS.md) | POSIX `sh` rules, `bootstrap.sh`, `dots-apply`, `dots-doctor`, `dwm-session`, `gpu-stack`/`gpu`, `clip`, `dmenu_run`, `xdg-open` |
| **Platform overlays** | [`../.local/share/dotfiles/os/SKILLS.md`](../.local/share/dotfiles/os/SKILLS.md) | `os/{termux,linux,bsd}/` Golden Rule, `dots-apply` simulation, Termux:X11/PulseAudio/PanVK/`agy`/`keyd` invariants |
| **Shared POSIX shell lib** | [`../.local/lib/sh/SKILLS.md`](../.local/lib/sh/SKILLS.md) | `env.sh` & `interactive.sh`, `XDG_RUNTIME_DIR` (`0700`), HiDPI `LC_ALL=C` math, `env -i` clean-subshell testing |
| **Desktop & app configs** | [`../.config/SKILLS.md`](../.config/SKILLS.md) | Layer-1 portable 1x configs, `.config/gpu/apps.conf`, GTK/fontconfig/Thunar/mpv/Zathura/Neovim/Zellij/Starship |
| **Package manifests** | [`../.local/share/package-manager/SKILLS.md`](../.local/share/package-manager/SKILLS.md) | `termux`/`alpine` manifest format, safe token rules, NixOS skip, Termux GPU/media package invariants |

---

## 1. Bare Git (`config`) Workflow

This repository uses a bare Git directory at `~/.cfg` with work-tree `$HOME`, default branch `main`, and `status.showUntrackedFiles = no`.

Always invoke Git against dotfiles explicitly (interactive shells expose the `config` alias from `~/.aliases`, but non-interactive scripts and agent shells must expand it):

```sh
git --git-dir="$HOME/.cfg" --work-tree="$HOME" status
git --git-dir="$HOME/.cfg" --work-tree="$HOME" diff
git --git-dir="$HOME/.cfg" --work-tree="$HOME" ls-files
git --git-dir="$HOME/.cfg" --work-tree="$HOME" add <path>
git --git-dir="$HOME/.cfg" --work-tree="$HOME" commit -m "<scope>: <summary>"
```

### Rules
- **Never** run `git init` inside subdirectories (especially `~/src/suckless/<tool>`).
- **Never** commit compiled artifacts (`*.o`, compiled binaries under `~/src/suckless/`), `__pycache__`, or host-local Layer 3 overrides.
- **Never** `config add` an overlay symlink deployed into `$HOME` by `~/bin/dots-apply` (for example `~/bin/termux-dwm.sh`, `~/.config/pulse/default.pa`, `~/.Xresources.platform`, or `~/bin/keyd-apply`). Always edit and stage the source file inside `~/.local/share/dotfiles/os/<family>/`.
- Because `status.showUntrackedFiles = no`, newly created files will **not** appear in `config status` until explicitly staged with `config add <path>`.

---

## 2. Three-Layer Placement Decision Matrix

Before creating or editing any file, decide which layer owns it:

1. **Layer 1 — Common (OS-agnostic, tracked directly in `$HOME`)**
   - Works on Linux desktop, Alpine/musl, NixOS, FreeBSD/OpenBSD/NetBSD, macOS, and Termux with zero Android-only files and zero hardcoded 2x/48px tablet constants.
   - Examples: `.local/lib/sh/`, `bin/{bootstrap.sh,dots-apply,dots-doctor,suckless,dwm-session,gpu,gpu-stack,clip,termux-clip,dmenu_run,dmenu-files,xdg-open}`, `.config/*`, `src/suckless/*`, `docs/*`.
2. **Layer 2 — Platform Overlays (tracked under `~/.local/share/dotfiles/os/<family>/`)**
   - Deployed selectively as symlinks into `$HOME` via `~/bin/dots-apply`.
   - Families: `termux`, `linux` (includes Alpine and NixOS), `bsd`.
   - After editing or adding an overlay file, run `~/bin/dots-apply --force` to reconcile symlinks.
   - After deleting an overlay file, also remove its orphaned symlink in `$HOME` manually (`dots-apply` does not prune deleted files automatically).
3. **Layer 3 — Host / User Local Overrides (strictly untracked)**
   - Never tracked in `~/.cfg`:
     - `~/.gitconfig.local` (Git `user.name`, `user.email`, signing keys)
     - `~/.config/shell/local.sh` (host env vars, tokens, `GPU_OFFLOAD_CMD=prime-run`)
     - `~/.config/gpu/apps.local.conf` (host GPU app rules and `!pattern` opt-outs)
     - `~/.Xresources.local` (per-monitor `Xft.dpi` / `Xcursor.size`)
     - `~/.xprofile`, `~/.config/dwm/autostart.sh`
     - `~/.config/termux-x11/local.conf`, `~/.config/termux-x11/default-profile`
     - `~/.local/opt/panvk/` (SHA-256 verified PanVK driver + 9 XCB/xshmfence `wsi-shims/`)

---

## 3. Core End-to-End Operational Workflows

### Bootstrap a Machine or Refresh Staging
```sh
~/bin/dots-apply --force            # Deploy current OS platform overlay
~/bin/bootstrap.sh                  # Install OS packages (skipped on NixOS), dots-apply, stage PanVK on Termux Mali, build suckless
~/bin/bootstrap.sh --with-panvk     # Explicitly install/refresh SHA-256 PanVK artifact in ~/.local/opt/panvk
~/bin/bootstrap.sh --without-panvk  # Skip PanVK staging on Termux Mali
~/bin/bootstrap.sh --gen-ssh-key    # Interactive ~/.ssh/id_ed25519 creation (opt-in)
~/bin/bootstrap.sh --with-agy       # Opt-in Antigravity CLI install (glibc Linux/Termux only)
```

### Build & Install Suckless Tools
```sh
~/bin/suckless probe                # Inspect detected OS, compiler, pkg-config, X11/Xft/Xinerama
~/bin/suckless install              # Build & install dwm, dmenu, st, slstatus into ~/.local/bin (auto-syncs config.def.h -> config.h & cleans .o)
~/bin/suckless install dwm          # Rebuild a single tool
~/bin/suckless status               # Verify source versions vs installed ~/.local/bin binaries
```

### Audit System Health (`dots-doctor`)
```sh
~/bin/dots-doctor --skip-live                 # Full behavioral audit without requiring an active X11 DISPLAY (zero mutation)
~/bin/dots-doctor --skip-live --active-probes # Include opt-in live probes (clipboard roundtrip, etc.)
~/bin/dots-doctor --skip-live --strict        # Fail (exit 1) on WARN as well as FAIL
~/bin/dots-doctor --os linux --skip-live      # Simulate cross-OS audit checks
```
On Termux, `~/bin/termux-doctor.sh` is an overlay shim delegating directly to `~/bin/dots-doctor`.

### Audit Live X11 / GPU / Clipboard Stack
```sh
~/bin/gpu-stack probe               # Hardware/ICD/Zink/VirGL capability probe
~/bin/gpu-stack env                 # Print POSIX exports for current backend
~/bin/gpu --dry-run chromium-browser # Inspect GPU dispatch without launching
~/bin/clip status                   # Active clipboard backend
~/bin/termux-dwm.sh --status        # Termux session, HiDPI scaling, audio, prefs, GPU status
~/bin/termux-dwm.sh --audit         # Live X11/Vulkan/GLX/EGL/VirGL verification (exit 0 = pass)
```

---

## 4. Mandatory Pre-Commit Verification Checklist

Run the checks relevant to every file you touched before finishing:

1. **Shell scripts (`bin/*`, `.local/lib/sh/*`, `os/*/bin/*`)**:
   ```sh
   sh -n <script> && { command -v dash >/dev/null 2>&1 && dash -n <script> || true; }
   ```
2. **Overlay changes (`os/{termux,linux,bsd}/*`)**:
   ```sh
   ~/bin/dots-apply --dry-run --os termux
   ~/bin/dots-apply --dry-run --os linux
   ~/bin/dots-apply --dry-run --os bsd
   ~/bin/dots-apply --force
   ```
3. **Suckless changes (`src/suckless/*`)**:
   ```sh
   ~/bin/suckless install <tool>
   ```
   Also update [`../src/suckless/patches/README.md`](../src/suckless/patches/README.md) with every C/patch divergence.
4. **Full behavioral regression check**:
   ```sh
   ~/bin/dots-doctor --skip-live
   ```
5. **Repo cleanliness check**:
   ```sh
   git --git-dir="$HOME/.cfg" --work-tree="$HOME" status --short
   ```
   Confirm no compiled `.o`/binaries, no `.rej`/`.orig` files, no `__pycache__`, and no accidental Layer-3 local files are staged.
