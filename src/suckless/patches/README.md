# Local Suckless Customizations Inventory

Every divergence from upstream suckless tarballs is listed below. Individual
upstream patch files are stored inside each tool's `patches/` directory per
[`../AGENTS.md`](../AGENTS.md).

1. **`dwm` (6.8)**
   - Theme & font: `BlexMono Nerd Font:size=10` (fallback `monospace:size=10`), dark `#1a1b26` bg, purple `#7b2cbf` `SchemeSel`/border.
   - Local changes: `SHCMD` uses `"sh"` (PATH-resolved); `filecmd` (`dmenu-files`) bound to `MOD+Shift+p`; widened `dmenumon[8]`.
   - Applied patches (`dwm/patches/`): `systray` (`6.8`), `vanitygaps` (`20200610-f09418b`), `pertag` (`20200914-61bb8b2`), `actualfullscreen` (`6.8`), `restartsig` (`20180523-6.2`), `autostart` (`20210120-cb3f58a`).
2. **`st` (0.9.3)**
   - Theme & font: `BlexMono Nerd Font:size=10:antialias=true:autohint=true`, dark `#1a1b26` bg, `#eeeeee` fg, purple `#7b2cbf` cursor.
   - Applied patches (`st/patches/`): `alpha` (`20240814-a0274bc`), `scrollback` (`0.9.2`), `scrollback-mouse` (`0.9.2`), `clipboard` (`0.8.3`), `anysize` (`20220718-baa9357`), `boxdraw` (`v2-0.8.5`).
3. **`dmenu` (5.4)**
   - Theme & font: `BlexMono Nerd Font:size=10` (fallback `monospace:size=10`), dark `#1a1b26` bg, purple `#7b2cbf` `SchemeSel`, `#5a189a` `SchemeOut`.
   - Applied patches (`dmenu/patches/`): `center` (`20250407-b1e217b`), `border` (`5.2`), `lineheight` (`5.2`).
4. **`slstatus` (1.1)**
   - `config.def.h`: 2s interval; `ram_used / ram_total | disk_free(NULL -> $HOME) | datetime`.
   - `components/disk.c`: `NULL` path resolves `$HOME` (fallback `/`), explicit `(uintmax_t)` casts, zero-block guard.
   - `util.c`: fixed off-by-one bounds check (`i + 1 < prefixlen`) in `fmt_human()`.
   - `components/volume.c`: `sndio` gated on `__OpenBSD__ || (__FreeBSD__ && USE_SNDIO)`; stubs for `__ANDROID__`, `__APPLE__`, `__NetBSD__`.
   - `components/load_avg.c`: silent fallback (`NULL`) on `__ANDROID__` when SELinux denies `/proc/loadavg`.
