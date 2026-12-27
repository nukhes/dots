# Desktop, Shell, GPU Policy & App Config Skills (`~/.config/`)

Operational guide for coding agents editing Layer-1 application configs under `~/.config/`.

---

## 1. Layer-1 Portability Rules

Everything tracked directly under `~/.config/` is materialized on **every** Unix host (Linux desktop, Alpine/musl, NixOS, BSD, macOS, Termux):

- **NEVER** hardcode tablet/Android constants (`Xft.dpi: 192`, `cursor-size=48`, `rgba=none`, `module-sles-sink`, `/data/data/com.termux/...`) in Layer-1 files under `~/.config/`.
  - Platform-specific configs (such as Termux PulseAudio, Termux:X11 profiles, `90-tablet-no-subpixel.conf`, or Linux `keyd/default.conf`) belong in **`~/.local/share/dotfiles/os/<family>/.config/`** (see [`../.local/share/dotfiles/os/SKILLS.md`](../.local/share/dotfiles/os/SKILLS.md)).
  - Machine-specific overrides belong in untracked **Layer 3** files (`~/.config/shell/local.sh`, `~/.config/gpu/apps.local.conf`, `~/.Xresources.local`, `~/.config/dwm/autostart.sh`).
- **Keep XML/INI/KDL/TOML valid**: `~/bin/dots-doctor` runs structural and behavioral checks against configs under `~/.config/`.

---

## 2. Subdirectory Reference & Invariants

### `gpu/apps.conf` — Declarative GPU Acceleration Registry
Consumed by `~/bin/gpu` (`--match`, `--auto`, `--list`), `~/bin/dmenu_run`, and `~/bin/xdg-open`:
- **Format**: One executable name or POSIX shell glob pattern per line (`chromium-browser`, `mpv`, `firefox*`, `glxgears`, etc.). Blank lines and `#` comments are ignored.
- **Host overrides**: Put machine-specific additions or `!pattern` opt-outs in untracked `~/.config/gpu/apps.local.conf`, not in tracked `apps.conf`.
- **Verification**:
  ```sh
  ~/bin/gpu --list
  ~/bin/gpu --match chromium-browser && echo matched
  ~/bin/gpu --dry-run chromium-browser
  printf 'chromium-browser\n' | DMENU_RUN_DRY_RUN=1 DMENU_PATH_BIN=cat DMENU_BIN=cat ~/bin/dmenu_run
  ```

### `fontconfig/fonts.conf` & `gtk-{3.0,4.0}/settings.ini`
- Portable dark theme baseline: **`Adwaita-dark`** + **`Papirus-Dark`**, `antialias=1`, `hintstyle=hintslight`, `autohint=0`.
- Subpixel `rgba=none` for rotatable tablet panels lives in `os/termux/.config/fontconfig/conf.d/90-tablet-no-subpixel.conf`, NOT in common `fonts.conf`.
- Never bake `2x` scaling into GTK settings; `dwm-session` / `termux-dwm.sh` manage `GDK_SCALE` + `GDK_DPI_SCALE` dynamically to prevent 4x double-scaled text.
- Validate font resolution via `fc-match "BlexMono Nerd Font"` and `fc-match monospace`.

### `nvim/init.lua`, `zellij/config.kdl`, `starship.toml`, `bat/config`, `fish/config.fish`
- **Clipboard**: Keep Neovim (`unnamedplus`), Zellij, tmux (`~/.tmux.conf`), and Thunar custom actions wired to the platform-agnostic **`clip`** wrapper (`~/bin/clip`), never hardcoded to `xclip`, `wl-copy`, or `termux-clipboard-set`.
- **Theme consistency**: Match the repo's dark + purple palette (`#1a1b26` bg, `#7b2cbf` / `#bb9af7` purple accents, `BlexMono Nerd Font` icons).
- **Fish**: Keep `fish/config.fish` aligned with `.local/lib/sh/interactive.sh` modern CLI replacements (`eza`, `bat`, `fd`, `fzf`, `zoxide`, `starship`) and `PATH` ordering (`~/bin`, `~/.local/bin`).

### `mpv/mpv.conf` & `zathura/zathurarc`
- **`mpv`**: Launched hardware-accelerated via `gpu` (matched in `gpu/apps.conf`). On Termux/Android, `mpv-x` (not headless `mpv`) is required for X11 GPU contexts (`x11vk`, `x11egl`, `x11`).
- **`zathura`**: MuPDF PDF backend (see `~/.local/share/applications/org.pwmt.zathura-pdf-mupdf.desktop` and `mimeapps.list`). Scales cleanly at native resolution via `GDK_SCALE` + `GDK_DPI_SCALE`.

### `Thunar/uca.xml`, `tumbler/tumbler.rc`, `xfce4/`, `mimeapps.list`
- Keep `Thunar/uca.xml` and `xfce4/xfconf/xfce-perchannel-xml/*.xml` well-formed XML (validated by `dots-doctor`).
- Terminal emulator helper uses `st` (`~/.local/share/xfce4/helpers/custom-TerminalEmulator.desktop` + `xfce4/helpers.rc`).
- Archive integration uses Xarchiver (`thunar-archive-plugin`), thumbnails via `tumbler`, and virtual filesystems via GVFS (with `GVFS_DISABLE_FUSE=1` auto-set by `dwm-session` when `/dev/fuse` is absent).

---

## 3. Verification After Config Changes

```sh
~/bin/dots-doctor --skip-live
# Optional: also run active probes (headless nvim/tmux/clipboard checks)
~/bin/dots-doctor --skip-live --active-probes
```
