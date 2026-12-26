# Local Suckless Customizations Inventory

Every divergence from upstream suckless tarballs is listed below so future
upstream upgrades can be re-applied cleanly:

1. **`dwm` (6.8)**
   - `config.def.h`: `SHCMD` uses `"sh"` (PATH-resolved) instead of hardcoded `"/bin/sh"`; added `filecmd` (`dmenu-files`) bound to `MOD+Shift+p`; widened `dmenumon[8]`.
   - `dwm.c`: `spawn()` populates `dmenumon` for both `dmenucmd` and `filecmd`.
2. **`st` (0.9.3)**
   - `config.def.h`: `font` changed from `Liberation Mono:pixelsize=12` to `monospace:size=10:antialias=true:autohint=false` so `st` scales natively with `Xft.dpi` without requiring a `~/bin/st` PATH wrapper.
3. **`dmenu` (5.4)**
   - Stock upstream (no source changes).
4. **`slstatus` (1.1)**
   - `config.def.h`: 2s interval; `ram_used / ram_total | disk_free(NULL -> $HOME) | datetime`.
   - `components/disk.c`: `NULL` path resolves `$HOME` (fallback `/`) eliminating `cwd` coupling; explicit `(uintmax_t)` casts prevent 32-bit overflow; zero-block guard in `disk_perc`.
   - `util.c`: fixed off-by-one bounds check (`i + 1 < prefixlen`) in `fmt_human()`.
   - `components/volume.c`: `sndio` gated on `__OpenBSD__ || (__FreeBSD__ && USE_SNDIO)` so stock FreeBSD builds via native OSS `<sys/soundcard.h>`; added stub guards for `__ANDROID__`, `__APPLE__`, and `__NetBSD__`.
   - `components/load_avg.c`: silent fallback (`NULL`) on `__ANDROID__` when SELinux denies `/proc/loadavg`.
