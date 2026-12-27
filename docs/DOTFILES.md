# Estratégia de Gerenciamento Seletivo de Dotfiles

Documentação arquitetural e operacional do modelo de dotfiles multiplataforma adotado neste repositório — projetado para operar de forma idempotente em **Termux/Android**, **Linux desktop** (glibc e Alpine/musl), **NixOS** e **BSDs** (FreeBSD, OpenBSD, NetBSD) usando apenas ferramentas POSIX padrão (`git`, `/bin/sh`, `find`, `ln`).

---

## 1. Problema Arquitetural e Motivação

O gerenciamento tradicional via *bare git repository* (`--work-tree=$HOME`) é simples e sem dependências externas, mas sofre de um defeito estrutural em ambientes heterogêneos: **todo arquivo rastreado é materializado em `$HOME` em qualquer sistema operacional**.

Sem isolamento de camadas, um checkout em Linux desktop, NixOS ou OpenBSD herda artefatos que quebram ou degradam o sistema:
- `~/.config/pulse/default.pa` de Android (`module-sles-sink` + TCP loopback) sobrescreve o `/etc/pulse/default.pa` do sistema e quebra Bluetooth/PipeWire/RT.
- Constantes HiDPI de tablet (`Xft.dpi: 192`, `cursor-size=48`, `rgba=none`) duplicam o tamanho de fontes e cursores em monitores 1× (96 DPI).
- Scripts Android-only (`termux-dwm.sh`, `termux-x11-prefs`, `termux-steroids.sh`) poluem `$PATH`.
- Identidades pessoais (`.gitconfig`) e segredos de host vazam entre máquinas.

A estratégia adotada resolve isso preservando a simplicidade do bare Git (`~/.cfg`) e introduzindo **três camadas ortogonais com deploy seletivo por plataforma**.

---

## 2. Arquitetura em 3 Camadas

```text
      +-----------------------------------------------+
      |            Bare Git Repo (~/.cfg)             |
      |  work-tree = $HOME | showUntrackedFiles = no  |
      +-----------------------+-----------------------+
                              |
             +----------------+----------------+
             |                                 |
             v                                 v
+-------------------------+   +---------------------------------+   +----------------------------+
| Camada 1: Common        |   | Camada 2: Platform Overlays     |   | Camada 3: Host / Local     |
| (OS-Agnóstica)          |   | ~/.local/share/dotfiles/os/     |   | (Untracked)                |
| Checkout direto ($HOME) |   |   {termux,linux,bsd}/           |   | Nunca versionada no ~/.cfg |
+------------+------------+   +----------------+----------------+   +-------------+--------------+
             |                                 |                                  |
             |                                 | ~/bin/dots-apply                 |
             |                                 | (detecta OS via env.sh)          |
             |                                 v                                  |
             |                +---------------------------------+                 |
             |                | Symlinks seletivos em $HOME     |                 | include /
             |                | (invisíveis no config status)   |                 | source / merge
             |                +----------------+----------------+                 |
             |                                 |                                  |
             +---------------------------------+----------------------------------+
                                               |
                                               v
                              +---------------------------------+
                              |    Ambiente Final em Runtime    |
                              +---------------------------------+
```

### Camada 1 — Common (OS-Agnóstica, rastreada na raiz de `$HOME`)
Arquivos materializados diretamente por `config checkout -f` em **qualquer** Unix:
- **Biblioteca POSIX compartilhada:** [`.local/lib/sh/env.sh`](../.local/lib/sh/env.sh) — fonte única de verdade para detecção de OS (`dots_detect_os`, `dots_os_family`), `SYS_PREFIX`, `TMPDIR`, `XDG_RUNTIME_DIR` privado (`0700`), precedência de `PATH`, `mktemp`, `timeout` e `sleep` portáveis.
- **Deployer e bootstrap:** [`bin/dots-apply`](../bin/dots-apply), [`bin/bootstrap.sh`](../bin/bootstrap.sh).
- **Shells & CLI modernos:** [`.profile`](../.profile), [`.zprofile`](../.zprofile), [`.bashrc`](../.bashrc), [`.zshrc`](../.zshrc), [`.aliases`](../.aliases), [`.local/lib/sh/interactive.sh`](../.local/lib/sh/interactive.sh), [`.config/fish/config.fish`](../.config/fish/config.fish), [`.config/starship.toml`](../.config/starship.toml), [`.config/bat/config`](../.config/bat/config) — ambiente via `env.sh`, aliases modernos com fallback (`eza`, `bat`, `fd`, `fzf`, `zoxide` drop-in para `cd`) e prompt Starship agnóstico de shell.
- **Adapters multiplataforma:** [`bin/clip`](../bin/clip), [`bin/dots-doctor`](../bin/dots-doctor), [`bin/dwm-session`](../bin/dwm-session), [`bin/gpu-stack`](../bin/gpu-stack), [`bin/gpu`](../bin/gpu), [`bin/dmenu_run`](../bin/dmenu_run), [`bin/xdg-open`](../bin/xdg-open), [`bin/suckless`](../bin/suckless), [`bin/dmenu-files`](../bin/dmenu-files), [`bin/termux-clip`](../bin/termux-clip).
- **Configs portáveis 1× (sem constantes de dispositivo):** [`.Xresources`](../.Xresources), [`.config/gpu/apps.conf`](../.config/gpu/apps.conf), [`.config/fontconfig/fonts.conf`](../.config/fontconfig/fonts.conf), [`.gitconfig`](../.gitconfig), [`.tmux.conf`](../.tmux.conf), [`.config/zellij/config.kdl`](../.config/zellij/config.kdl), [`.xinitrc`](../.xinitrc), [`.gtkrc-2.0`](../.gtkrc-2.0), GTK3/4, Neovim, Zathura, Thunar (+ Xarchiver, Tumbler e GVFS), XFCE, `mpv`, `mimeapps.list`, `.desktop` entries e fontes vendorizadas em `src/suckless/`.

### Camada 2 — Platform Overlays (rastreada em `~/.local/share/dotfiles/os/<família>/`)
Arquivos específicos de plataforma ficam **armazenados fora dos seus destinos finais** dentro de `~/.local/share/dotfiles/os/` e só são ligados em `$HOME` via symlinks quando [`~/bin/dots-apply`](../bin/dots-apply) detecta a família de SO correspondente:

| Overlay | Família Alvo | Conteúdo Isolado |
| :--- | :--- | :--- |
| `os/termux/` | Termux / Android | `.config/pulse/{client.conf,daemon.conf,default.pa}`, `.config/termux-x11/{base.conf,profiles/*.conf}`, `.termux/{termux.properties,boot/start-sshd}`, `.Xresources.platform` (`rgba=none`), `.config/fontconfig/conf.d/90-tablet-no-subpixel.conf`, `bin/{termux-dwm.sh,termux-x11-prefs,termux-doctor.sh,termux-steroids.sh}` |
| `os/linux/` | Linux desktop / Alpine / NixOS | `.Xresources.platform` (baseline 1×: `Xft.dpi: 96`, `Xcursor.size: 24`), `.config/keyd/default.conf` (CapsLock `overload(control, esc)` + camada Vim ao segurar Espaço), `bin/keyd-apply` |
| `os/bsd/` | FreeBSD / OpenBSD / NetBSD / DragonFly | `.Xresources.platform` (baseline 1×: `Xft.dpi: 96`, `Xcursor.size: 24`) |

**Por que isso funciona perfeitamente com bare Git?**
Porque `status.showUntrackedFiles = no` está ativo em `~/.cfg/config`. Os arquivos reais são rastreados dentro de `.local/share/dotfiles/os/<família>/`, enquanto os symlinks criados por `dots-apply` em `~/bin/termux-*`, `~/.config/pulse/*`, `~/.termux/*` e `~/.Xresources.platform` são **untracked** — mantendo `config status` 100% limpo e garantindo que um `config checkout` em Linux/BSD nunca materializa arquivos do Termux nos caminhos ativos.

### Camada 3 — Host / Local Overrides (nunca rastreada)
Configurações privadas, credenciais ou ajustes finos de um monitor/máquina específica vivem em arquivos *untracked* consumidos automaticamente por `include`/`.`:

| Arquivo Local (Untracked) | Consumido por | Finalidade |
| :--- | :--- | :--- |
| `~/.gitconfig.local` | `~/.gitconfig` (`[include]`) | `user.name`, `user.email`, chaves GPG/SSH de assinatura |
| `~/.config/shell/local.sh` | `.profile`, `.bashrc`, `.zshrc` | Variáveis de ambiente locais, tokens, aliases privados (ex.: `GPU_OFFLOAD_CMD=prime-run`) |
| `~/.config/gpu/apps.local.conf` | `bin/gpu` (`--match`/`--auto`) | Overrides locais de apps GPU (suporta `!padrao` para opt-out) |
| `~/.Xresources.local` | `bin/dwm-session` (`xrdb -merge`) | Override de `Xft.dpi` / `Xcursor.size` para monitores específicos |
| `~/.xprofile` | `bin/dwm-session` | Comandos X11 específicos do host (ex.: `xrandr`) |
| `~/.config/dwm/autostart.sh` | `bin/dwm-session` | Apps de autostart específicos da máquina |
| `~/.config/termux-x11/local.conf` | `termux-x11-prefs` | Overrides de chave Termux:X11 por dispositivo |
| `~/.config/termux-x11/default-profile` | `termux-x11-prefs` | Perfil de entrada padrão persistente do dispositivo |

---

## 3. Resolução em Runtime e Composição de Camadas

Além do deploy estático de arquivos, a portabilidade depende de **desacoplamento em runtime** via três mecanismos:

### 3.1 Detecção de Plataforma (`env.sh` + `dots-apply`)
1. `dots_detect_os()` identifica o SO granular:
   - `TERMUX_VERSION` ou `/data/data/com.termux/files/usr` → `termux`
   - `uname -s = Linux` + `/etc/NIXOS` → `nixos` (senão `linux`)
   - Demais: `uname -s` em minúsculas (`freebsd`, `openbsd`, `netbsd`, `dragonfly`, `darwin`)
2. `dots_os_family()` mapeia para a família de overlay: `termux`, `linux` (inclui `nixos`), `bsd` ou `darwin`.
3. `dots-apply` percorre `~/.local/share/dotfiles/os/<família>/` ordenadamente e cria symlinks idempotentes em `$HOME/<caminho-relativo>`:
   - Se o destino já é um symlink apontando para a origem correta → **no-op**.
   - Se o destino é um arquivo regular, diretório ou symlink estrangeiro (ex.: `/nix/store/*`) → avisa e preserva por padrão; com `--force`, diretórios existentes recebem backup antes de serem substituídos.
   - Suporta `--dry-run` e `--os <família>` para auditoria/simulação sem alterar `$HOME`.

### 3.2 Precedência de Recursos X11 e Escala HiDPI
`bin/dwm-session` mescla recursos X11 em ordem determinística (o último vence):
1. `~/.Xresources` (Common: antialias, hinting, `hintslight`, `autohint=0`)
2. `~/.Xresources.platform` (Overlay: `96 DPI / 24px` em Linux/BSD; `Xft.rgba: none` no Termux)
3. `~/.Xresources.local` (Host: ex.: `Xft.dpi: 144` em laptop HiDPI)
4. Override dinâmico de sessão (`DWM_EFFECTIVE_DPI` / `XCURSOR_SIZE` calculados por `dots_resolve_display_scaling()` no Termux ou via `DWM_SCALE`/`DWM_DPI`)

### 3.3 Adapters Agnósticos de Subsistema
Nenhum arquivo da Camada 1 chama utilitários proprietários de um único SO diretamente:

| Subsistema | Ponto de Entrada Comum | Dispatch por Ambiente |
| :--- | :--- | :--- |
| **Clipboard** | [`bin/clip`](../bin/clip) (usado por `tmux`, `nvim`, `Thunar`) | `wl-copy`/`wl-paste` (Wayland) → `termux-clip` IPC (se ativo) → `xclip`/`xsel` (X11) → `pbcopy`/`pbpaste` (macOS) → `termux-clip` (Termux) → OSC 52 + cache `0600` |
| **Sessão X11** | [`bin/dwm-session`](../bin/dwm-session) | Chamado por `.xinitrc` (Xorg + PipeWire com detecção de daemon ativo + `udiskie`) e por `termux-dwm.sh` (Termux:X11 + PulseAudio + VirGL) |
| **GPU Stack & App Binding** | [`bin/gpu-stack`](../bin/gpu-stack) + [`bin/gpu`](../bin/gpu) + [`bin/dmenu_run`](../bin/dmenu_run) + [`.config/gpu/apps.conf`](../.config/gpu/apps.conf) | Em Linux/NixOS/BSD retorna `native` e `gpu` age como `exec "$@"` (ou delega a `GPU_OFFLOAD_CMD` se configurado); no Termux/Android isola `dwm` em software (`llvmpipe`) e `gpu` ativa aceleração backend-aware (`panvk-zink` padrão em Mali com `~/.local/opt/panvk/`, `panvk`, `virgl`, `turnip`, `zink`, `swrast` via `--profile`), vinculando apps como `chromium-browser` e `mpv` automaticamente via `dmenu_run` e `xdg-open` |
| **Abertura de URLs/Arquivos** | [`bin/xdg-open`](../bin/xdg-open) | Dentro de X11 ativo → GIO/XDG MIME (com múltiplos args); fora de X11 no Termux → `termux-open`; demais Unix → `xdg-open` do sistema / `open` |
| **Build Suckless** | [`bin/suckless`](../bin/suckless) | Proba `cc`/`clang`/`gcc`, `pkg-config`, X11/Xft/Xinerama, flags BSD (`_BSD_SOURCE` vs `__BSD_VISIBLE`), `sndio` opcional no FreeBSD e `TERMINFO` gravável (NixOS → `~/.terminfo`) |

---

## 4. Fluxos Operacionais (Dia a Dia)

### 4.1 Provisionar uma Máquina Nova
```sh
git clone --bare git@github.com:nukhes/dots.git "$HOME/.cfg"
alias config='git --git-dir=$HOME/.cfg/ --work-tree=$HOME'
config config --local status.showUntrackedFiles no
config checkout -f

# Identidade Git local (untracked)
printf '[user]\n\tname = Seu Nome\n\temail = voce@exemplo.com\n' > "$HOME/.gitconfig.local"

# Deploy do overlay da plataforma atual + pacotes + compilação suckless
~/bin/dots-apply --force
~/bin/bootstrap.sh
```
Notas por plataforma:
- **NixOS:** `bootstrap.sh` detecta `/etc/NIXOS`, pula instalação imperativa de pacotes e executa apenas `dots-apply --force` + `suckless install`.
- **Flags do bootstrap:** `--with-panvk` / `--without-panvk` (staging SHA-256 do PanVK `mali_kbase` em `~/.local/opt/panvk/`, automático em Termux Mali e no-op fora de Mali), `--gen-ssh-key` (gera `~/.ssh/id_ed25519` interativamente com passphrase) e `--with-agy` (instala Antigravity CLI em glibc Linux/Termux).

### 4.2 Adicionar ou Editar Arquivos (Regra de Ouro)

> **Regra de Ouro:** Nunca execute `config add` sobre um symlink implantado pelo `dots-apply` em `$HOME` (ex.: `~/bin/termux-dwm.sh` ou `~/.config/pulse/default.pa`). Sempre adicione e versione o arquivo real dentro de `~/.local/share/dotfiles/os/<família>/`.

- **Configuração comum (todos os SOs):**
  ```sh
  # Edite diretamente em $HOME (ex.: ~/.config/zathura/zathurarc)
  config add ~/.config/zathura/zathurarc
  config commit -m "zathura: ajustar configuracao"
  ```
- **Configuração específica de plataforma (ex.: só Termux ou só Linux):**
  ```sh
  # 1. Crie ou edite dentro do overlay correspondente
  mkdir -p ~/.local/share/dotfiles/os/linux/.config/foo
  $EDITOR ~/.local/share/dotfiles/os/linux/.config/foo/bar.conf

  # 2. Aplique o overlay para criar/atualizar o symlink em $HOME
  ~/bin/dots-apply --force

  # 3. Versione o arquivo dentro do diretório os/<família>/
  config add ~/.local/share/dotfiles/os/linux/.config/foo/bar.conf
  config commit -m "linux: adicionar config foo"
  ```
- **Configuração privada ou específica de um único host:**
  ```sh
  # Edite ~/.gitconfig.local, ~/.config/shell/local.sh ou ~/.Xresources.local
  # NÃO execute config add (permanece untracked)
  ```

### 4.3 Simular e Auditar Overlays
```sh
~/bin/dots-apply --dry-run                # Verifica o que seria alterado na plataforma atual
~/bin/dots-apply --dry-run --os linux     # Simula deploy em Linux desktop
~/bin/dots-apply --dry-run --os bsd       # Simula deploy em BSD
~/bin/dots-apply --dry-run --os termux    # Simula deploy em Termux
```

### 4.4 Remover um Arquivo de Overlay
Ao remover um arquivo de `~/.local/share/dotfiles/os/<família>/`:
```sh
config rm ~/.local/share/dotfiles/os/termux/.config/exemplo.conf
rm -f ~/.config/exemplo.conf   # Remova o symlink órfão correspondente em $HOME
```

### 4.5 Customizar Ferramentas Suckless (`dwm`, `dmenu`, `st`, `slstatus`)
1. Edite o `config.def.h` (ou fonte C) em `~/src/suckless/<tool>/`.
2. Registre a divergência em [`src/suckless/patches/README.md`](../src/suckless/patches/README.md).
3. Execute `~/bin/suckless install <tool>` (`config.def.h` mais recente é sincronizado automaticamente para `config.h` untracked e os objetos `.o` são limpos após a instalação em `~/.local/bin/`).
4. Versione apenas fontes/configs (`config.def.h`, `*.c`, `patches/README.md`), nunca `config.h`, `*.o` ou binários.

---

## 5. Invariantes de Segurança e Higiene

- **`XDG_RUNTIME_DIR` privado:** `env.sh` recusa `/tmp` e `/var/tmp` compartilhados e garante um diretório `runtime-<uid>` com permissão `0700`.
- **Zero arquivos temporários previsíveis:** scripts usam `dots_mktemp_dir` (`mktemp -d`) + `trap` em `EXIT INT TERM HUP`.
- **Zero `umask` vazado:** operações que exigem `0600` executam `umask 077` em subshell isolada.
- **Zero bytecode em `$PATH`:** `PYTHONDONTWRITEBYTECODE=1` exportado por `env.sh` impede criação de `~/bin/__pycache__`.
- **Privilégio mínimo:** TCP anônimo do PulseAudio desabilitado por padrão; `termux-steroids.sh` recusa execução fora de Android/Termux; `bootstrap.sh` eleva comandos compostos via `doas/sudo sh -ec` e mantém `agy` e geração de chave SSH como opt-in.

---

## 6. Limitações Conhecidas e Evolução Futura

1. **Limpeza automática de symlinks órfãos:** `dots-apply` atualmente cria e atualiza symlinks declarados em `os/<família>/`, mas não mantém um manifesto de links antigos para remover automaticamente um symlink caso o arquivo seja deletado do overlay. Caso o número de arquivos em `os/` cresça, evoluir `dots-apply` para gravar um índice em `$XDG_STATE_HOME/dotfiles/links.manifest` e fazer *prune* automático de symlinks obsoletos.
2. **Coexistência com NixOS Home Manager:** em NixOS, caso parte do `$HOME` passe a ser gerenciada declarativamente pelo Home Manager, basta rodar `dots-apply` sem `--force` (ele preserva arquivos/symlinks já gerenciados pelo `/nix/store` e avisa no stderr).
3. **Sub-overlays por host (`hosts/<hostname>/`):** se no futuro múltiplos dispositivos da mesma família precisarem de configs versionadas distintas (ex.: dois tablets Android diferentes), o mesmo padrão de `dots-apply` pode ser estendido para aplicar `os/<família>/` seguido por `hosts/$(hostname)/`.
