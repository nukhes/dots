# dots

dotfiles managed with a bare git repository.

## Setup

```sh
git clone --bare git@github.com:nukhes/dots.git "$HOME/.cfg"
alias config='git --git-dir=$HOME/.cfg/ --work-tree=$HOME'
config config --local status.showUntrackedFiles no
config checkout -f
~/bin/bootstrap.sh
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

This section documents how the dotfiles, scripts, runtime invariants, and desktop subsystems work so an LLM or coding agent can inspect, debug, or modify this setup accurately without guessing.

### 1. Repository Model & Coding Rules

- **Bare Git layout**: Git dir is `~/.cfg`, work-tree is `$HOME`, `status.showUntrackedFiles = no`, default branch `main`, remote `git@github.com:nukhes/dots.git`.
  - **Always** run Git commands against the dotfiles with `git --git-dir="$HOME/.cfg" --work-tree="$HOME" ...` (or the `config` alias from `~/.aliases`). Do not run plain `git` in `$HOME`.
  - New files under `$HOME` do not appear in `config status` until explicitly staged with `config add <path>`.
- **Portability & language conventions**:
  - All shell scripts (`~/bin/*.sh`, `~/bin/gpu-stack`, `~/bin/termux-x11-prefs`, `~/bin/suckless`, `~/bin/dmenu-files`, `~/bin/st`, `~/bin/xdg-open`, `~/.xinitrc`) are **strictly POSIX `sh` (`#!/bin/sh`)** — no bashisms (`[[ ]]`, `local`, arrays, `wait -n`). Validate edits with `sh -n <file>` (and `dash -n <file>` if installed).
  - Python utilities (`~/bin/termux-clip`) target Python 3 stdlib + `ctypes` (`libX11`, `libXfixes`) with **zero** third-party pip packages.
  - Never hardcode device models, usernames, or `/data/data/com.termux/...` paths without fallbacks; scripts resolve `PREFIX`/`SYS_PREFIX`, `TMPDIR`, and `XDG_RUNTIME_DIR` dynamically and probe hardware capabilities at runtime.
- **Target environments**:
  - **Primary**: Termux on Android running a full X11 desktop (`Termux:X11` + `dwm`). Audited on Samsung Galaxy Tab S10 Lite (`SM-X400`, Exynos 1380, ARM Mali-G68 Valhall r38p1, Android 16, `2112×1320` @ 90 Hz, `ro.sf.lcd_density=240`).
  - **Secondary**: Traditional POSIX Linux / Alpine Linux (`.local/share/package-manager/alpine`, `~/.xinitrc`, and `gpu-stack`'s native `/dev/dri/renderD*` detection).

### 2. Tracked Files Map

| Area | Files | Purpose |
| --- | --- | --- |
| **Shell & CLI** | `.profile`, `.bashrc`, `.zshrc`, `.aliases` | Prepend `$HOME/.local/bin` and `$HOME/bin` ahead of `$PREFIX/bin`, export & create `XDG_RUNTIME_DIR` (`0700`), load aliases (`config`, `ll`, `gs`) and distro-agnostic `upd()` (`pkg`/`apk`/`apt-get`/`pacman`/`dnf`/`xbps-install`). |
| **Dev Tools** | `.gitconfig`, `.tmux.conf`, `.config/nvim/init.lua`, `.gemini/config/config.json` | Git workflow (`nvim` editor, rebase pull, `zdiff3`, `histogram` diff, `rerere`, aliases); tmux (`Ctrl-a` prefix, `\|`/`-` splits, mouse, OSC 52 + `termux-clip` copy hooks); Neovim (dark, `termguicolors`, 4-space indent, `termux-clip` `unnamedplus` clipboard); Gemini CLI config (`swarm` plugin enabled). |
| **Termux App** | `.termux/termux.properties` | Enables `allow-external-apps = true`, sets default working dir, hides extra keys (`extra-keys = []`). |
| **Bootstrap & Packages** | `bin/bootstrap.sh`, `.local/share/package-manager/{termux,alpine}`, `bin/termux-steroids.sh` | Cross-distro package installer + SSH key & `agy` CLI bootstrap; optional root-only (`tsu`) Android performance tuning script. |
| **Suckless Sources & Builder** | `src/suckless/{dwm,dmenu,st,slstatus}/`, `bin/suckless`, `bin/dmenu-files` | Vendored upstream source trees (no `.git`, no docs) for `dwm` (6.8, with `MOD+Shift+p` bound to `dmenu-files`), `dmenu` (5.4), `st` (0.9.3), and `slstatus` (1.1), built into `~/.local/bin` via `~/bin/suckless`, plus the POSIX `dmenu-files` home file launcher. |
| **Desktop Session & GPU** | `bin/termux-dwm.sh`, `bin/gpu-stack`, `bin/termux-x11-prefs`, `bin/st`, `.xinitrc`, `.config/termux-x11/{base.conf,profiles/*.conf}` | Managed `Termux:X11` + `dwm` supervisor, capability-driven GPU stack probe/env/audit tool, declarative idempotent Termux:X11 preference reconciler & input profiles (`desktop`, `touch`, `touch-direct`, `kbd`, `stylus`), HiDPI `st` wrapper, and portable Linux `.xinitrc`. |
| **Clipboard & MIME** | `bin/termux-clip`, `bin/xdg-open`, `.config/mimeapps.list`, `.local/share/applications/*.desktop` | Event-driven X11/Android/CLI clipboard bridge; context-aware X11 vs. Android `xdg-open` wrapper; default MIME associations and custom `.desktop` launchers (`st`, `st-nvim`, `mpv`, `zathura`). |
| **File Manager & XFCE** | `.config/Thunar/uca.xml`, `.config/xfce4/helpers.rc`, `.config/xfce4/xfconf/xfce-perchannel-xml/{thunar,xsettings}.xml`, `.local/share/xfce4/helpers/custom-TerminalEmulator.desktop` | Thunar preferences, custom context-menu actions (`Open Terminal Here`, `Open in Neovim`, `Copy Path`), and XFCE/exo helper bindings to `chromium`, `thunar`, and `st`. |
| **Audio** | `.config/pulse/{client.conf,daemon.conf,default.pa}` | Persistent PulseAudio user daemon (48 kHz, Unix + `127.0.0.1` TCP sockets, OpenSL ES `module-sles-sink`). |
| **Theme & Apps** | `.gtkrc-2.0`, `.config/gtk-{3.0,4.0}/settings.ini`, `.config/zathura/zathurarc`, `.config/mpv/mpv.conf` | Global dark theme (`Adwaita-dark` + `Papirus-Dark`), HiDPI font/cursor rules (`rgba=none`, `hintslight`, cursor `48`), dark recolored Zathura, and Vulkan+PulseAudio `mpv`. |
| **Diagnostics & Docs** | `bin/termux-doctor.sh`, `docs/SM-X400/GRAPHICS_STACK.md` | Full environment/GPU/session/use-case health checker and detailed hardware/graphics architecture documentation. |

> **Note on untracked local files**: Several files referenced or consumed by scripts may exist locally in `$HOME` without being tracked in `~/.cfg`:
> - `~/.Xresources` and `~/.config/fontconfig/fonts.conf` (loaded/checked by `termux-dwm.sh` and `termux-doctor.sh`).
> - Optional hooks: `~/.xprofile` and `~/.config/dwm/autostart.sh` (sourced/executed by `termux-dwm.sh` if present).
> - Optional local overrides: `~/.config/termux-x11/local.conf` and `~/.config/termux-x11/default-profile`.
- Termux app assets: `~/.termux/colors.properties`, `~/.termux/font.ttf`, `~/.termux/boot/*`.

### 3. Load-Bearing PATH Precedence & Wrappers

`.profile`, `.bashrc`, `.zshrc`, `bootstrap.sh`, and `termux-dwm.sh` all place `$HOME/bin` **ahead** of `$PREFIX/bin` (`$SYS_PREFIX/bin`). Two wrappers rely on this ordering:

1. **`~/bin/st`** — Shadows the underlying `st` binary (`~/.local/bin/st`, built from `~/src/suckless/st`, or fallback system `st`), which hardcodes a pixel-sized font and ignores `Xft.dpi`. Unless the caller explicitly passes `-f`, `-h`, or `-v` (scanning stops at `-e` or `--`), the wrapper finds the real `st` binary in `PATH` (`~/.local/bin/st` wins ahead of `$PREFIX/bin/st`) and execs it with `-f "${DWM_ST_FONT:-monospace:size=10:antialias=true:autohint=false}"`, using point size so glyphs scale crisply with `Xft.dpi`.
2. **`~/bin/xdg-open`** — Shadows Termux's default `xdg-open` symlink (which delegates to Android's `termux-open`), while remaining portable across Linux/Wayland/BSD/macOS.
   - When `DISPLAY` is set and its X11 Unix socket exists (or `--x11` / `XDG_OPEN_X11=1`), it hydrates `$XDG_RUNTIME_DIR/dwm-gpu-<N>.env` if called from an external shell, ensures `XDG_DATA_DIRS` includes `$PREFIX/share`, and dispatches via `gio open` (`mimeapps.list` + `~/.local/share/applications`) with fallback to the real system `xdg-open`.
   - Outside X11 on Termux (or with `--android` / `XDG_OPEN_ANDROID=1`), it falls back to `termux-open` (Android intents); on non-Termux Unix (e.g., Wayland/BSD/macOS), it delegates to the real system `xdg-open` or `open`.
   - Supports `--resolve <target>` to print `MODE=`, `MIME=`, and `HANDLER=` without launching anything.

### 4. Bootstrapping (`~/bin/bootstrap.sh`)

1. Detects the OS (`$1` override, `/etc/os-release` `ID`, `TERMUX_VERSION` / Termux prefix, or `uname -s`) and reads `~/.local/share/package-manager/<distro>`.
2. Manifest format:
   - Line 1: update command
   - Line 2: upgrade command
   - Line 3: install command template (replaces `<PACKAGES>` with all non-comment lines below it)
   - Lines 4+: one package per line (`#` comments and blank lines skipped)
3. On Termux, runs `termux-setup-storage` if `~/storage` does not exist.
4. On non-Alpine systems, installs `agy` (Antigravity CLI) with `--skip-path` if missing.
5. Generates `~/.ssh/id_ed25519` (empty passphrase) if missing, runs `chmod +x ~/bin/*`, and runs `~/bin/suckless install` to build and install `dwm`, `dmenu`, `st`, and `slstatus` into `~/.local/bin`.

#### Local Suckless Toolchain (`~/src/suckless/` & `~/bin/suckless`)

`dwm`, `dmenu`, `st`, and `slstatus` are maintained directly inside the dotfiles repo under `~/src/suckless/{dwm,dmenu,st,slstatus}` (vendored source code only — `.git` and docs stripped) rather than relying on OS packages.

- **`~/bin/suckless`** (`install`, `build`, `clean`, `uninstall`, `probe`, `status`) is strictly POSIX and system-agnostic:
  - Auto-detects host OS, compiler (`cc`/`clang`/`gcc`), `make`/`gmake`, and `pkg-config` flags for `x11`, `xft`, `fontconfig`, `freetype2`, and optional `xinerama` (with multi-OS header/lib path fallbacks).
  - Test-links optional libraries (`-lm`, `-lrt`, `-lutil`) with `$CC` so builds succeed identically across Termux/Android, Alpine/musl, glibc Linux, and BSDs without editing `config.mk`.
  - Installs binaries into `$SUCKLESS_PREFIX/bin` (default `$HOME/.local/bin`, ahead of `$PREFIX/bin` and `/usr/bin` in `PATH`, requiring no root), applies `termux-fix-shebang` to installed `dmenu_run`/`dmenu_path` on Termux, compiles `st.info` via `tic`, and cleans `*.o`/local binaries from the source tree afterward (unless `--keep-build`).
  - Do **not** commit compiled `.o`/binaries inside `~/src/suckless/`. To customize a tool, edit its `config.h` (or `config.def.h` + `suckless install --sync-config`) and track it explicitly with `config add`.

### 5. Desktop Session Supervisor (`~/bin/termux-dwm.sh`)

`termux-dwm.sh` is the single entrypoint for the X11 desktop (`--bg`, `-p/--profile NAME`, `--apply-prefs`, `--profiles`, `--stop`, `--status`, `--audit`, or foreground default).

```text
termux-dwm.sh (supervisor)
 ├── 1. resolve_display_scaling()   -> DISPLAY_SCALE, X11_DPI, GDK/QT/XCURSOR env
 ├── 2. configure_gpu()             -> eval "$(gpu-stack env)" + VirGL daemon (if virgl)
 │      └── writes $XDG_RUNTIME_DIR/dwm-gpu-<N>.env (0600)
 ├── 3. start_audio()               -> PulseAudio health check / deadlock recovery / launch
 ├── 4. termux-x11 :N -br -noreset -dpi <DPI>  (watcher -> EVENT_FIFO)
 │      ├── logcat watcher (DWM_EXIT_ON_APP_CLOSE=true -> EVENT_FIFO on 2nd null surface)
 │      ├── termux-x11-prefs apply <profile> (idempotent diff-only batch reconcile)
 │      └── am start com.termux.x11.MainActivity
 ├── 5. setsid dbus-run-session -- termux-dwm.sh --_session  (watcher -> EVENT_FIFO)
 │      ├── source ~/.xprofile (if present) + xrdb -merge ~/.Xresources + sync Xft.dpi
 │      ├── gnome-keyring-daemon --components=secrets (if DWM_START_KEYRING=true)
 │      ├── termux-clip daemon --display :N
 │      ├── slstatus
 │      ├── ~/.config/dwm/autostart.sh (if executable)
 │      └── dwm
 └── 6. Blocks on FIFO FD 3 (zero polling) until x11 | app_closed | session exits
        └── Deterministic teardown: logcat -> dwm PGID -> VirGL -> Termux:X11 -> Pulse -> runtime files
```

- **Key runtime files**:
  - Logs: `~/.local/state/dwm/session.log`
  - Supervisor / child state: `$XDG_RUNTIME_DIR/dwm-{session,x11,logcat,virgl}-<N>.pid`, `dwm-session-<N>.pgid`, `dwm-events-<N>.fifo`, `dwm-x11log-<N>.fifo`, `dwm-gpu-<N>.env`, `dwm-x11-profile-<N>`
  - Sockets: `$TMPDIR/.X11-unix/X<N>`, `$TMPDIR/.virgl_test`, `$XDG_RUNTIME_DIR/termux-clip-<N>.sock`, `$XDG_RUNTIME_DIR/pulse/native`
- **Important environment overrides**: `DWM_DISPLAY` (`0`), `DWM_X11_PROFILE` (`desktop` or `default-profile`), `DWM_FULLSCREEN` (`true`), `DWM_SCALE` (`auto`), `DWM_DPI`, `DWM_ST_FONT`, `DWM_GPU_MODE` (`auto`), `DWM_VIRGL_BACKEND` (`auto`), `DWM_VK_ICD`, `DWM_SKIP_X11_PREFS`, `DWM_EXIT_ON_APP_CLOSE` (`true`), `DWM_START_KEYRING` (`true`), `DWM_DARK_THEME` (`true`), `DWM_NO_ACTIVITY_LAUNCH`, `NO_AT_BRIDGE` (`1`), `CHROMIUM_USER_FLAGS`, `SLSTATUS_BIN`, `CLIPBOARD_BIN`, `X11_PREFS_BIN`.

#### Idempotent Termux:X11 Input Profiles (`~/bin/termux-x11-prefs`)

Instead of blindly mutating a partial list of preferences (which causes state leakage when switching between touch and keyboard/mouse sessions), `termux-x11-prefs` merges layered `key=value` files (`~/.config/termux-x11/base.conf` → `profiles/<name>.conf` → optional `local.conf` → `--set KEY=VALUE`), queries live `termux-x11-preference list`, computes the exact delta, and applies **only differing keys in a single batched invocation** (0 writes when already converged). Because `base.conf` explicitly declares the entire managed surface (~44 keys), switching between any two profiles leaves zero stale settings behind.

- **Built-in profiles**:
  - `desktop` (default): physical keyboard + mouse/trackpad (`Trackpad`, `dexMetaKeyCapture=true`, extra keys & mouse helper hidden).
  - `touch`: touch-only without keyboard/mouse (`Trackpad` precision + `showMouseHelper=true` + `dwm`-ready extra keys bar with `ALT`/`SHIFT`/`CTRL`/`ESC`/`TAB`/arrows visible on startup + swipe-down toggles EK bar, swipe-up/Back toggles soft keyboard).
  - `touch-direct`: touch-only direct tapping (`Simulated touchscreen`) for PDFs/browsing, with EK bar hidden until swiped down.
  - `kbd`: physical keyboard without mouse (`Trackpad` + `showMouseHelper=true`, EK bar & IME hidden).
  - `stylus`: S-Pen / stylus primary input (`stylusIsMouse=true`, `showStylusClickOverride=true`, `stylusButtonContactModifierMode=true`, `Simulated touchscreen`).
- **Usage**: `termux-dwm.sh -p touch --bg` (start with profile), `termux-dwm.sh -p touch --apply-prefs` or `termux-x11-prefs apply touch` (live switch without restarting `dwm`), `termux-x11-prefs diff <profile>`, `termux-x11-prefs default <profile>`.
- **Important invariant**: `termux-x11-preference` splits `key:value` on `:` and silently truncates values containing colons (e.g., object syntax `{key: '...'}` in `extra_keys_config`); `termux-x11-prefs` rejects values containing `:` before writing, so `extra_keys_config` uses colon-free key arrays.
- **Why `-noreset` on `termux-x11`**: Without it, X.Org resets `RESOURCE_MANAGER` when short-lived `xrdb` disconnects before `dwm` connects, silently reverting `Xft.dpi` to `96`.
- **Why `logcat` counts two null surfaces**: Backgrounding Termux:X11 emits one `rendererSetWindow 0x0` (`surfaceDestroyed`); closing the Android app emits a second null surface on socketpair disconnect, triggering clean session teardown without killing the session when switching Android apps.

### 6. Capability-Driven GPU Stack (`~/bin/gpu-stack`)

Subcommands: `probe`, `env`, `virgl-cmd`, `audit`. Supports `--mode auto|native|turnip|zink|virgl|swrast` and `--virgl-backend auto|native|angle-vulkan|angle-gl`.

- **Auto-selection priority**:
  1. `native`: non-Android Linux with writable `/dev/dri/renderD*` (leaves Mesa DRM/DRI3 clean).
  2. `turnip` / `zink`: hardware Vulkan ICD passes Zink capability probe (`VK_EXT/KHR_robustness2` + `VK_EXT_extended_dynamic_state` or live `glxinfo` acceleration).
  3. `virgl` (**hybrid dual-path**, selected on Mali-G68 `SM-X400`): native hardware Vulkan via ICD (`libvulkan_wrapper.so`) **plus** OpenGL/GLES/Chromium over `Mesa virpipe` → `virgl_test_server_android` (native Android GLES).
  4. `swrast`: `llvmpipe` fallback (also triggered automatically by `termux-dwm.sh` if the VirGL daemon fails to create its socket).

- **Critical GPU invariants (do not break)**:
  - **Never install `vulkan-loader-android`**; always use `vulkan-loader-generic` (required by Mesa and X11 WSI).
  - **`XDG_DATA_DIRS` must include `$PREFIX/share`** (in addition to exporting `VK_ICD_FILENAMES` and `VK_DRIVER_FILES`), otherwise Chromium's bundled `libvulkan.so.1` fails to locate ICDs.
  - **Mesa 26.3 + `virpipe` coexistence**: `GALLIUM_DRIVER=virpipe`, `MESA_LOADER_DRIVER_OVERRIDE=kms_swrast`, `LIBGL_KOPPER_DISABLE=1`, and `MESA_NO_ERROR=1` must stay paired so GLX, EGL/GLES, and native Vulkan all work simultaneously.
  - **WebGL2 antialias crash guard (`0x8d56`)**: `MESA_EXTENSION_OVERRIDE=-GL_EXT_multisampled_render_to_texture` and Chromium's `--gpu-rasterization-msaa-sample-count=0` with `--use-angle=gles-egl` are required to prevent `GL_FRAMEBUFFER_INCOMPLETE_MULTISAMPLE` crashes in `virglrenderer`.
  - **VirGL server default**: `native` (no `--angle-*` flag) avoids extra translation overhead and `texImage2D 0x0502` errors seen under `--angle-gl`.
  - For hardware diagnostics, benchmarks, and platform limits (e.g. software video decode, no DMA-BUF zero-copy), see [`docs/SM-X400/GRAPHICS_STACK.md`](docs/SM-X400/GRAPHICS_STACK.md).

### 7. HiDPI Scaling & Global Dark Theme

- **Native framebuffer HiDPI (zero blur)**: Termux:X11 always runs with `displayResolutionMode:native` and `displayStretch:false` (1:1 physical pixels). Auto-scale maps Android `ro.sf.lcd_density`: `>=400 → 3× (288 DPI)`, `>=220 → 2× (192 DPI)`, `>=170 → 1.5× (144 DPI)`, else `1× (96 DPI)`.
- **Anti-double-scaling alignment**:
  - **X11 / Xft**: `termux-x11 -dpi <DPI>` + `xrdb` `Xft.dpi: <DPI>` + `XCURSOR_SIZE = round(24 * scale)`.
  - **GTK3**: `GDK_SCALE = ceil(scale)` (integer) and `GDK_DPI_SCALE = 1 / GDK_SCALE` so widgets scale by `GDK_SCALE` while text scales exactly by `Xft.dpi / 96` (avoiding `scale²` oversized text).
  - **Qt**: `QT_ENABLE_HIGHDPI_SCALING=1`, `QT_AUTO_SCREEN_SCALE_FACTOR=0`, `QT_SCALE_FACTOR=<scale>`, `QT_FONT_DPI=96`.
  - **Chromium**: `termux-dwm.sh` appends `--force-device-scale-factor=<scale>` to `CHROMIUM_USER_FLAGS`.
  - **Font rendering**: `FREETYPE_PROPERTIES=truetype:interpreter-version=40`, `hintslight`, `antialias=1`, and `rgba=none` (avoids RGB subpixel fringing on rotatable tablet panels).
- **Dark theme alignment**: Coordinated across `termux-dwm.sh` (`GTK_THEME=Adwaita-dark`, `QT_STYLE_OVERRIDE=Fusion`, `COLORFGBG=15;0`, Chromium `--force-dark-mode`), GTK2/3/4 (`Adwaita-dark` + `Papirus-Dark`), XFCE (`xsettings.xml`), Zathura (`recolor true` + dark palette), and Neovim (`background=dark`, `termguicolors`).

### 8. Seamless Clipboard Bridge (`~/bin/termux-clip`)

Subcommands: `copy` (`set`/`in`/`-i`), `paste` (`get`/`out`/`-o`), `daemon`, `status` (`--json`), `clear`.

- **Architecture**: Single event-driven Python daemon using `libX11` + `libXfixes` via `ctypes` (0% idle CPU, supports `UTF8_STRING`, `XA_STRING`, and `INCR` transfers) + `0600` Unix socket `$XDG_RUNTIME_DIR/termux-clip-<N>.sock` (length-prefixed IPC commands: `G` get, `S` set, `C` clear, `P` status).
- **Non-intrusive manager**: Mirrors X11 `CLIPBOARD` ↔ `PRIMARY` (150 ms debounce on `PRIMARY`, SHA-256 loop guard) without stealing `CLIPBOARD` ownership from live apps (so Chromium keeps rich HTML/image clipboard formats), taking ownership only when the previous owner exits or when pushed from `PRIMARY`/CLI.
- **Android & offline fallbacks**:
  - Inside X11: Termux:X11 (`clipboardEnable:true`) bridges X11 `CLIPBOARD` ↔ Android natively.
  - Optional `Termux:API`: probed safely via `cmd package path com.termux.api` and guarded by a circuit breaker (exponential backoff) so a missing or Android-blocked APK never hangs callers.
  - When daemon is stopped: `copy` writes persistent cache (`$XDG_RUNTIME_DIR/termux-clip.cache`) + `Termux:API` (if healthy) + OSC 52 (with tmux passthrough wrapping); `paste` tries one-shot X11 read → `Termux:API` → cache.
- **Wired into**: Neovim (`~/.config/nvim/init.lua` `vim.g.clipboard` + `unnamedplus`), tmux (`~/.tmux.conf` `copy-command` & copy-mode bindings), and Thunar (`uca.xml` "Copy Path").

### 9. Audio, Status Bar, MIME Handlers & Root Tuning

- **PulseAudio (`~/.config/pulse/`)**:
  - Persistent daemon (`exit-idle-time = -1`), 48 kHz `s16le`, `flat-volumes = no`, `realtime-scheduling = no`.
  - Exposes both `module-native-protocol-unix` (Termux/X11) and `module-native-protocol-tcp auth-ip-acl=127.0.0.1 auth-anonymous=1` (proot/chroot sessions via `PULSE_SERVER=127.0.0.1`).
  - **Critical invariant**: Always keep **`module-sles-sink` (OpenSL ES)** for Android/Termux — **`module-aaudio-sink` deadlocks PulseAudio on Android 16 / Exynos**. `default.pa` also includes `module-udev-detect` and `module-detect` inside `.nofail` so standard Linux/BSD PulseAudio sessions detect hardware sinks automatically. `termux-dwm.sh` verifies responsiveness via `pactl info` and auto-restarts hung daemons.
- **Status bar (`slstatus`, built from `~/src/suckless/slstatus`)**:
  - Compiled C status monitor (`~/.local/bin/slstatus`) updating X11 root `WM_NAME` every 2 s (`RAM used/total | DSK free | date`). Patched with `#ifdef __ANDROID__` guards in `components/load_avg.c` and `components/volume.c` so all components compile cleanly on both Termux/Bionic and standard Linux/BSD. Supports `-s` (stdout) and `-1` (one-shot).
- **MIME & Desktop Routing (`.config/mimeapps.list` + `.local/share/applications/`)**:
  - HTTP/HTTPS/HTML → `chromium.desktop`
  - PDF/EPUB/DjVu/OXPS → `org.pwmt.zathura-pdf-mupdf.desktop` (`zathura`)
  - Directories → `thunar.desktop` (with `thunar-archive-plugin`, `file-roller`, `tumbler`, `gvfs`, and custom actions in `uca.xml`)
  - Images → `org.xfce.ristretto.desktop` (`ristretto`)
  - Audio/Video → `mpv.desktop` (`mpv` configured with `vo=gpu`, `gpu-api=auto`, `ao=pulse,pipewire,alsa,opensles,sndio,`, `hwdec=auto-safe`)
  - Archives → `org.gnome.FileRoller.desktop`
  - Text/Source → `st-nvim.desktop` (`st -e nvim %F`)
- **Root performance script (`~/bin/termux-steroids.sh`)**:
  - Optional root-only (`tsu`) script that trims Android caches, kills background apps, sets CPU governor to `performance`, I/O scheduler to `none`/`noop`, tunes VM (`swappiness=0`) and TCP (`bbr`), and disables Doze/thermal throttling.

### 10. Verification & Troubleshooting Workflow

After making any change to these dotfiles, run the built-in auditor:

```sh
~/bin/termux-doctor.sh             # Full 7-section + live X11 audit
~/bin/termux-doctor.sh --strict    # Treat warnings as failures (CI/verification mode)
~/bin/termux-doctor.sh --skip-live # Static/offline checks when X11 is stopped
~/bin/termux-dwm.sh --status       # Session, scaling, VirGL, clipboard, audio, GPU probe
~/bin/termux-dwm.sh --audit        # Live X11/Vulkan/GLX/EGL/VirGL verification
~/bin/termux-clip status --json    # Clipboard bridge diagnostics
```

`termux-doctor.sh` validates `PATH` order, `sh -n`/`dash -n` syntax on all POSIX scripts, package conflicts (`vulkan-loader-android`, obsolete manifest entries), GPU stack invariants, live `xdpyinfo`/`xrdb`/`glxinfo`/`eglinfo`/`vulkaninfo`, PulseAudio config & responsiveness, Termux:X11 preferences, dark theme files on disk, MIME resolution, archive (`zip`/`tar.gz`/`7z`) roundtrips, and a non-destructive `termux-clip` roundtrip.


