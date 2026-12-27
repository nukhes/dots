# Package Manager Manifests Skills (`~/.local/share/package-manager/`)

Operational guide for coding agents maintaining distro package manifests consumed by `~/bin/bootstrap.sh`.

---

## 1. File Naming & Discovery

`~/bin/bootstrap.sh` resolves the manifest path as:
```text
${XDG_DATA_HOME:-$HOME/.local/share}/package-manager/<DISTRO>
```
where `<DISTRO>` comes from:
1. Explicit CLI argument (`~/bin/bootstrap.sh alpine`), or
2. `/etc/NIXOS` -> `nixos` (**imperative package installation is intentionally skipped**; manage NixOS packages declaratively), or
3. `ID=` from `/etc/os-release` (lowercased/unquoted), or
4. `TERMUX_VERSION` / `/data/data/com.termux/files/usr` -> `termux`, or
5. `uname -s` lowercased (`freebsd`, `openbsd`, `darwin`, etc.).

Current manifests: `termux`, `alpine`.

---

## 2. Strict Manifest Syntax

Every manifest file **must** follow this exact structure (parsed by `bootstrap.sh`):

1. **Line 1**: Package index update command (e.g., `apk update`)
2. **Line 2**: System upgrade command (e.g., `apk upgrade`)
3. **Line 3**: Package install command template using `<PACKAGES>` placeholder (e.g., `apk add <PACKAGES>` or `pkg install <PACKAGES> -y`)
4. **Line 4+**: One package name per line
   - Blank lines and `#` comments (full-line or inline) are stripped.
   - **Token safety check**: Every package token must match `^[A-Za-z0-9.+:@/_-]+$` (any other character causes `bootstrap.sh` to abort with `unsafe package token`).
   - Do not put `sudo`/`doas` inside lines 1-3: `bootstrap.sh` automatically elevates recognized package manager commands (`apk`, `apt-get`, `apt`, `pacman`, `dnf`, `zypper`, `xbps-install`, `pkg`, `pkg_add`) via `doas sh -ec` or `sudo sh -ec` on non-Termux non-root hosts.

---

## 3. Critical Termux Package Invariants (`termux`)

Do **NOT** violate these validated Termux/Android hardware constraints:

- **NEVER add `vulkan-loader-android`** — it conflicts with `vulkan-loader-generic` required by Mesa and lacks X11 WSI (`VK_KHR_xcb_surface` / `VK_KHR_xlib_surface`).
- **Keep `mesa-vulkan-icd-swrast` removed** — prevents Lavapipe CPU Vulkan from masking hardware ICDs.
- **Keep `virglrenderer-mesa-zink` out** — obsolete/non-existent package name.
- **Keep core X11/WSI/GPU packages present**:
  - `vulkan-loader-generic`, `libxcb`, `libxshmfence`, `libandroid-shmem`, `mesa`, `pipetto-crypto-vulkan-icd-wrapper`, `virglrenderer-android`, `angle-android`, `vulkan-tools`, `mesa-demos`.
  - `libxcb` and `libxshmfence` are required for the 9 versioned symlinks staged by `bootstrap.sh` in `~/.local/opt/panvk/wsi-shims/` for PanVK X11 WSI.
- **Media playback**: Use **`mpv-x`** (not headless `mpv`) whenever adding/requiring `mpv` on Termux so X11 GPU contexts (`x11vk`, `x11egl`, `x11`) are compiled in.
- **Suckless build deps**: Keep `clang`, `make`, `binutils`, `pkg-config`, `libx11`, `libxft`, `libxinerama`, `libxfixes`, `fontconfig`, `freetype`, `ncurses-utils` (`tic` for `st.info`).

---

## 4. Verification

Validate manifest token hygiene and run the doctor audit after any edit:

```sh
# Dry-parse token validation matching bootstrap.sh rules
for mf in "$HOME"/.local/share/package-manager/*; do
    [ -f "$mf" ] || continue
    case "$mf" in *.md) continue ;; esac
    tail -n +4 "$mf" | sed 's/#.*//; s/^[[:space:]]*//; s/[[:space:]]*$//' | grep -v '^$' | \
        grep -En '[^A-Za-z0-9.+:@/_-]' && echo "INVALID TOKEN in $mf" || echo "OK: $mf"
done

~/bin/dots-doctor --skip-live
```
