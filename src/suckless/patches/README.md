# Local Suckless Customizations Inventory

Every divergence from upstream suckless tarballs is listed below. Individual
upstream patch files are stored inside each tool's `patches/` directory per
[`../AGENTS.md`](../AGENTS.md).

1. **`dwm` (6.8)**
   - Theme & font: `BlexMono Nerd Font:size=10:antialias=true:autohint=false` (fallback `monospace:size=10`), `borderpx = 2`, dark `#1a1b26` bg, purple `#7b2cbf` `SchemeSel`/border.
   - Local changes: `SHCMD` uses `"sh"` (PATH-resolved); `filecmd` (`dmenu-files`) bound to `MOD+Shift+p`; widened `dmenumon[8]`; `ClkLtSymbol` restored on `Button1`/`Button3` (duplicate `Mod+Button3` removed); single-source-of-truth autostart delegated exclusively to `~/bin/dwm-session` (dead `runautostart()` removed).
   - Applied patches (`dwm/patches/`) & hardening: `systray` (`6.8`, fixed `netatom[Xembed]` -> `xatom[Xembed]` at 5 sites, `showsystray && systray` NULL guards, `h <= 0` guard, icon list teardown, `getsystraywidth(void)`), `vanitygaps` (`20200610-f09418b`, signed `int` + `MAX(1, ...)` clamping in `tile()`), `pertag` (`20200914-61bb8b2`, `TAGMASK` + `curtag == 0` shift UB guard + `free(mon->pertag)`), `actualfullscreen` (`6.8`, `c->bw = borderpx` initialized before `applyrules()`), `restartsig` (`20180523-6.2`).
2. **`st` (0.9.3)**
   - Theme & font: `BlexMono Nerd Font:size=10:antialias=true:autohint=false`, dark `#1a1b26` bg, `#eeeeee` fg, purple `#7b2cbf` cursor, `alpha = 1.0` opaque default (premultiplied XRender RGB + opaque reverse/cursor fg).
   - Applied patches (`st/patches/`) & hardening: `alpha` (`20240814-a0274bc`), `scrollback` (`0.9.2`, alt-screen guards, `kscrollup` clamping, `tresize` `term.scr = 0`), `scrollback-mouse` (`0.9.2`, cleaned `mshortcuts[]`), `scrollback-mouse-altscreen` (`20220127-2c5edf2`, wheel scrolls history on normal screen without Shift and passes wheel events on alt-screen), `clipboard` (`0.8.3`), `anysize` (`20220718-baa9357`, `xximspot` border offsets), `boxdraw` (`v2-0.8.5`, enabled `boxdraw`/`boxdraw_bold`/`boxdraw_braille`), plus `CSI 3 J` scrollback clear and clean ignore for modern OSC 8 / DECST8C / modifyOtherKeys / Kitty keyboard / XTWINOPS / DECRQM sequences.
3. **`dmenu` (5.4)**
   - Theme & font: `BlexMono Nerd Font:size=10:antialias=true:autohint=false` (fallback `monospace:size=10`), `border_width = 2`, `min_width = 700`, dark `#1a1b26` bg, purple `#7b2cbf` `SchemeSel`, `#5a189a` `SchemeOut`.
   - Applied patches (`dmenu/patches/`) & hardening: `center` (`20250407-b1e217b`, consistent `menu_height_ratio` on non-Xinerama, `-c` toggles `centered`), `border` (`5.2`), `lineheight` (`5.2`), updated `usage()`.
4. **`slstatus` (1.1)**
   - `config.def.h`: 2s interval; `ram_used / ram_total | disk_free(NULL -> $HOME) | datetime`.
   - `components/disk.c`: `NULL` path resolves `$HOME` (fallback `/`), explicit `(uintmax_t)` casts, zero-block guard.
   - `components/wifi.c`: explicit `(int8_t)*p` cast for unsigned-`char` ARM64 RSSI.
   - `slstatus.c`: `long` (`L`) nanosecond constants (`1000000000L` / `1000000L`).
   - `util.c`: fixed off-by-one bounds check (`i + 1 < prefixlen`) in `fmt_human()`.
   - `components/volume.c`: `sndio` gated on `__OpenBSD__ || (__FreeBSD__ && USE_SNDIO)`; stubs for `__ANDROID__`, `__APPLE__`, `__NetBSD__`.
   - `components/load_avg.c`: silent fallback (`NULL`) on `__ANDROID__` when SELinux denies `/proc/loadavg`.
