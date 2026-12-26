# Suckless Build Guidelines (Dotfiles Monorepo Hardfork)

## 1. Repository Context & Architecture
- **Target Directories:** `~/src/suckless/` containing `dwm`, `st`, `dmenu`, and `slstatus`.
- **Version Control:** These directories live inside a larger dotfiles monorepo. **DO NOT** run `git init` inside any suckless subdirectory. Use the parent repository's Git to create atomic commits scoped strictly to `~/src/suckless/<tool>`.
- **Upstream Immutability:** This is a frozen hardfork. Never attempt to pull upstream updates, add `suckless.org` remotes, or upgrade base versions.

## 2. Patch Management & Downloading
- Create a `patches/` directory inside each tool's folder (`~/src/suckless/<tool>/patches/`).
- When asked to apply a patch, search the official suckless domain (e.g., `dwm.suckless.org/patches/`) for the latest `.diff` file compatible with the local codebase.
- Download the raw `.diff` using `curl -sL <url> -o patches/<patch-name>.diff`.
- Always inspect the downloaded file first to ensure it is a valid diff and not an HTML 404/error page before applying.

## 3. Strict Patching Workflow (One at a time)
For each requested patch, execute this exact sequence inside the tool's directory:
1. **Dry-run:** Run `patch --dry-run -p1 < patches/<file>.diff`.
2. **Apply:** If clean, run `patch -p1 < patches/<file>.diff`.
3. **Manual Conflict Resolution (`.rej`):** If `.rej` files are generated:
   - Read the `.rej` file and the target `.c` / `.def.h` source files.
   - Manually integrate the changes adhering strictly to suckless C style (**tabs** for indentation, C99 compliance).
   - Delete all `.rej` and `.orig` files once resolved.
4. **Configuration Sync (`config.def.h` -> `config.h`):**
   - Patches modify `config.def.h`.
   - Always port newly added variables, structs, and keybindings from `config.def.h` into the active `config.h`, preserving existing theme and font customizations.
5. **Compile Check:** Run `make clean && make` to verify a clean build with zero errors. (**NEVER** run `sudo make install` without explicit user permission).
6. **Atomic Commit:** On a successful build, stage and commit only that tool's directory:
   `git add ~/src/suckless/<tool> && git commit -m "suckless(<tool>): apply <patch-name> patch"`
7. **Rollback on Failure:** If compilation fails and cannot be fixed within 2 attempts, revert only the affected directory using `git checkout -- ~/src/suckless/<tool>` and clean untracked files with `git clean -fd ~/src/suckless/<tool>`.

## 4. Visual Standardization (Font & Purple Theme)
Apply and maintain this visual identity across `dwm`, `st`, and `dmenu` (updating both `config.def.h` and `config.h`):
- **Font:** Set **IBM Plex Mono Nerd Font** as the primary font. Before editing, run `fc-list` to verify the exact installed font family name (typically `"BlexMono Nerd Font:size=10:antialias=true:autohint=true"`).
- **Color Palette (Replace Blue with Purple):**
  - Locate default suckless blue hex codes (such as `#005577` or `#0077bb` in `colors[]` or `schemes[]`).
  - Replace active/selected blue accents with a consistent, high-contrast purple (e.g., `#6c5ce7` or `#7b2cbf`) for selected backgrounds and active window borders (`SchemeSel`), keeping normal backgrounds dark (e.g., `#1a1b26` or `#222222`).

## 5. Cross-OS Compatibility (Linux / BSD)
Because these dotfiles are shared across multiple operating systems:
- **DO NOT** hardcode OS- or distro-specific paths (e.g., `/usr/include/freetype2` or `/usr/X11R6`) directly into `config.mk` in a way that breaks other systems.
- If local compilation requires path overrides, pass them as CLI flags to `make` (e.g., `make X11INC=... X11LIB=...`) rather than modifying `config.mk`.
