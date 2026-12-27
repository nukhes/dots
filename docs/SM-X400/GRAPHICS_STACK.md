# Arquitetura Gráfica POSIX para Termux:X11 + dwm (Samsung SM-X400 / Mali-G68)

Documentação técnica auditável das decisões arquiteturais, diagnóstico empírico, benchmarks, workarounds validados e limites reais de hardware/OS da stack gráfica implementada em [`~/bin/gpu-stack`](../../bin/gpu-stack), [`~/bin/gpu`](../../bin/gpu) e [`~/bin/termux-dwm.sh`](../../.local/share/dotfiles/os/termux/bin/termux-dwm.sh).

---

## 1. Inventário de Hardware e Ambiente Base

Coletado diretamente no dispositivo (sem suposições):

| Camada | Especificação Real |
| --- | --- |
| **Dispositivo** | Samsung `SM-X400` (`erd8835`) |
| **SoC** | Samsung Exynos 1380 (`s5e8835`) — 4× Cortex-A78 @ 2.40 GHz + 4× Cortex-A55 @ 2.00 GHz |
| **RAM / Swap** | 5.6 GiB RAM / 4.0 GiB Swap |
| **OS / Kernel** | Android 16 (SDK 36) / Linux `5.15.189-android13-3-33470412` (`aarch64`, page size 4 KiB) |
| **GPU** | ARM **Mali-G68** (Valhall, `vendorID=0x13b5`, `deviceID=0x92041010`) |
| **Driver Proprietário Android** | `libGLES_mali.so` (`v1.r38p1-01eac0`), OpenGL ES 3.2, Vulkan `1.3.219` (`driverVersion 38.1.0`) — mantido como fallback (`virgl` / `wrapper_icd`) |
| **Driver Primário Termux (PanVK)** | **Mesa PanVK `panvk-kbase-v27.0.0`** (`Mesa 27.0.0-devel`, `git-521d5e60aa`), Vulkan **`1.3.370`** direto sobre `/dev/mali0` (`mali_kbase`, *rootless*) + **Mesa 26.3.3 Zink** (OpenGL `4.2 Core/Compat` + OpenGL ES `3.1`), instalado em staging isolado `~/.local/opt/panvk/` pelo `bootstrap.sh` |
| **Dispositivos Kernel** | `/dev/mali0` (`mali_kbase`, `crw-rw-rw-`, `u:object_r:gpu_device:s0`), `/dev/dri/{card0,renderD128}` (`exynos-drm`, display KMS apenas — **sem** 3D DRM) |
| **Display** | Painel 10.9" `2112×1320` (~229 PPI, `ro.sf.lcd_density=240`) @ **89.94 Hz (~90 Hz)** (`2112×1275` sem fullscreen), `BGRA_8888`, sRGB / Wide Color |
| **Servidor X11** | `termux-x11-nightly` (X.Org `21.1.99`) com `DRI3`, `Present`, `MIT-SHM`, `GLX`, `RENDER`, `Composite`, `DAMAGE`, `RANDR` |
| **Stack Userspace Termux** | `mesa 26.3.3`, `vulkan-loader-generic 1.4.372`, `panvk-kbase-v27.0.0` (`~/.local/opt/panvk/` + `wsi-shims/`), `pipetto-crypto-vulkan-icd-wrapper 0.0.2` (`mesa-vulkan-icd-swrast` removido), `virglrenderer-android 1.3.0-3`, `angle-android 2.1.24923-f09a19ce-2`, `chromium 159.0.8154.112`, `mpv-x 0.42.0`, `dwm 6.8` |

---

## 2. Análise Forense do Relatório Original (`about://gpu`)

O relatório inicial em [`~/docs/about-gpu-2026-12-25T15-36-58-143Z.txt`](./initial/about-gpu-2026-12-25T15-36-58-143Z.txt) e o log em [`~/.local/state/dwm/session.log`](./initial/session.log) apresentavam **todas** as features gráficas do Chromium desabilitadas (`Software only` / `Disabled`). A cadeia causal foi composta por 4 falhas acumuladas:

1. **Ausência de ICD Vulkan de hardware e de ponte VirGL instalada**:
   - Apenas `mesa-vulkan-icd-swrast` (`lvp_icd.aarch64.json`, Lavapipe em CPU) existia em `$PREFIX/share/vulkan/icd.d`.
   - `virgl_test_server_android` não estava instalado.
   - Consequentemente, o `termux-dwm.sh` anterior caiu diretamente em `GALLIUM_DRIVER=llvmpipe` + `LIBGL_ALWAYS_SOFTWARE=1`.
2. **Blocklist e crash-loop do Chromium sobre `llvmpipe`**:
   - O Chromium detectou `ANGLE (Mesa, llvmpipe (LLVM 21.1.8 128 bits), OpenGL 4.6)` e desabilitou `Canvas`, `Compositing`, `Rasterization`, `OpenGL`, `WebGL` e `WebGPU`.
3. **Loader Vulkan embutido do Chromium sem `XDG_DATA_DIRS` / `VK_DRIVER_FILES`**:
   - O binário `$PREFIX/lib/chromium/libvulkan.so.1` busca ICDs em `XDG_DATA_DIRS` (padrão Linux `/usr/share/vulkan/icd.d`, ignorando `$PREFIX/share/vulkan/icd.d` quando `XDG_DATA_DIRS` e `VK_DRIVER_FILES`/`VK_ICD_FILENAMES` não estão exportados), resultando em `Warning: vkCreateInstance: Found no drivers!`.
4. **Pacotes obsoletos/conflitantes no manifesto de bootstrap**:
   - [`~/.local/share/package-manager/termux`](../../.local/share/package-manager/termux) referenciava `virglrenderer-mesa-zink` (inexistente) e `vulkan-loader-android` (que entra em conflito com `vulkan-loader-generic` exigido pelo Mesa e não expõe WSI X11 `VK_KHR_xcb_surface`/`VK_KHR_xlib_surface`).

---

## 3. Arquitetura Escolhida: PanVK Nativo + Zink Isolado (com Fallback VirGL)

Em vez de forçar um único caminho frágil ou hardcodar "Mali-G68", a stack foi dividida em um motor POSIX desacoplado ([`~/bin/gpu-stack`](../../bin/gpu-stack)) que sonda capacidades reais em runtime (`VK_KHR_xcb/xlib_surface`, `VK_EXT/KHR_robustness2(nullDescriptor)`, `VK_EXT_extended_dynamic_state` e `glxinfo` vivo) e seleciona automaticamente a melhor combinação disponível para **qualquer** dispositivo.

No `SM-X400` (Mali-G68 MP5 / Valhall v9), com o artefato **PanVK `mali_kbase` v27.0.0** instalado em `~/.local/opt/panvk/` pelo [`~/bin/bootstrap.sh`](../../bin/bootstrap.sh), o probing automático converge para **`panvk-zink` com isolamento de sessão (`DWM_SESSION_ISOLATE=1`)** — dispensando completamente o daemon `virgl_test_server_android` (mantido como fallback instantâneo via `gpu --profile virgl` ou `DWM_GPU_MODE=virgl`):

```text
                       +-------------------------------------------+
                       |    Sessão X11 (dwm :0 — llvmpipe / SW)    |
                       |        Termux:X11 (MIT-SHM / XCB)         |
                       +---------------------+---------------------+
                                             |
              +------------------------------+------------------------------+
              |                                                             |
              v                                                             v
+--------------------------------------+     +------------------------------------------+
|  Caminho A: Vulkan Nativo (Direto)   |     |  Caminho B: Sob demanda via ~/bin/gpu    |
|  vkcube, mpv x11vk, apps Vulkan      |     |  (dmenu_run / xdg-open / gpu <app>)      |
+------------------+-------------------+     +--------------------+---------------------+
                   |                                              |
                   | VK_ICD_FILENAMES / VK_DRIVER_FILES           | unset LIBGL_ALWAYS_SOFTWARE
                   | LD_LIBRARY_PATH=~/.local/opt/panvk/wsi-shims | GALLIUM_DRIVER=zink
                   v                                              | MESA_LOADER_DRIVER_OVERRIDE=zink
                   |                                              | EGL_LOG_LEVEL=fatal
                   |                                              v
                   |                         +------------------------------------------+
                   |                         |  Mesa 26.3.3 Zink (zink_dri.so)          |
                   |                         |  GL 4.2 Core/Compat + GLES 3.1 (sem IPC) |
                   |                         +--------------------+---------------------+
                   |                                              |
                   +----------------------+-----------------------+
                                          |
                                          v
                   +----------------------------------------------+
                   |  vulkan-loader-generic (1.4.372)             |
                   |  -> ~/.local/opt/panvk/libvulkan_panfrost.so |
                   |     (Mesa 27.0.0-devel PanVK, Vk 1.3.370,    |
                   |      robustness2 + EDS + XCB WSI via shims)  |
                   +----------------------+-----------------------+
                                          | ioctl direto (rootless, u0_a324)
                                          v
                   +----------------------------------------------+
                   |            /dev/mali0 (mali_kbase)           |
                   |      ARM Mali-G68 MC5 (Valhall v9, JM)       |
                   +----------------------------------------------+
```

### Por que PanVK + Zink sob demanda com `dwm` isolado?
- **Isolamento de apresentação (`dwm`, `st`, `dmenu`, `slstatus`):** permanecem em software (`llvmpipe` / `LIBGL_ALWAYS_SOFTWARE=1`), pois são ferramentas Xlib/Xft/XRender 2D puras. Se qualquer app 3D falhar no driver experimental, a sessão `dwm` continua 100% íntegra.
- **Zero daemon IPC em execução normal:** diferente do VirGL (`virgl_test_server_android`), **PanVK fala diretamente com `/dev/mali0` (`mali_kbase`) sem root** (a política SELinux Android já permite `rw` + `ioctl` em `gpu_device` para `untrusted_app`).
- **OpenGL 4.2 Core/Compat + GLES 3.1 + Vulkan 1.3.370 nativos:** `panvk-kbase-v27.0.0` expõe `VK_EXT_robustness2` (`nullDescriptor = true`) e `VK_EXT_extended_dynamic_state{,2,3}`, destravando o **Mesa 26.3.3 Zink** com **2.2× o throughput 720p do VirGL** (**240.3 FPS** vs. **109.1 FPS** em `glxgears`) e **0 crashes WebGL2 AA** no Chromium 159.
- **Fallback modular instantâneo:** `virgl_test_server_android` (`native`) e `wrapper_icd.aarch64.json` continuam instalados; qualquer app pode usar `gpu --profile virgl <app>` ou `gpu --profile swrast <app>` sem reiniciar o `dwm`.

---

## 4. Problemas Encontrados, Causas Raiz e Workarounds Validados

Cada workaround abaixo foi isolado e comprovado empiricamente neste tablet — nenhum é "folclore" copiado de guias genéricos.

### Problema 1: Por que Panfrost / Panthor DRM upstream não funciona — e como PanVK `mali_kbase` resolve
- **Causa raiz**: O kernel Android 5.15 da Samsung usa o driver proprietário `mali_kbase` (`/dev/mali0`), **não** o driver DRM upstream `panfrost`/`panthor`. Os nós `/dev/dri/card0` e `/dev/dri/renderD128` pertencem ao controlador de display `exynos-drm` (KMS 2D apenas, sem renderizador 3D).
- **Solução adotada (PanVK `mali_kbase`):** O build [`zenithblue-oss/panvk-kbase-android`](https://github.com/zenithblue-oss/panvk-kbase-android) (`v27.0.0`, Mesa `27.0.0-devel`, baseado no backend `kbase` do PanVK) conversa diretamente com `/dev/mali0` via `ioctl` *rootless* em userspace Bionic, destravando Vulkan `1.3.370` + **Mesa 26.3.3 Zink** (`OpenGL 4.2 Core/Compat`).
- **Descoberta crítica de WSI X11 (`wsi-shims`):** O binário `libvulkan_panfrost-android-aarch64.so` implementa X11 WSI via `dlopen()` procurando SONAMEs versionados Linux (`libxcb.so.1`, `libxcb-shm.so.0`, `libxcb-dri3.so.0`, `libxcb-present.so.0`, `libxcb-randr.so.0`, `libxcb-sync.so.1`, `libxcb-xfixes.so.0`, `libX11-xcb.so.1`, `libxshmfence.so.1`), enquanto o Termux fornece bibliotecas sem sufixo de versão (`$PREFIX/lib/libxcb.so`, etc.). Sem esses shims, `vkcube` sofre `SIGSEGV` e Zink emite `zink: could not create swapchain`; exportar `LD_LIBRARY_PATH=$PREFIX/lib` também quebra o loader Android (`libz.so`/namespaces). A solução limpa e isolada consiste em materializar **apenas os 9 symlinks XCB/xshmfence** em `~/.local/opt/panvk/wsi-shims/` (gerenciados pelo `bootstrap.sh` e aplicados automaticamente por `gpu-stack` e `gpu`), sem jamais tocar em `$PREFIX/lib`.

### Problema 2: Por que Mesa 26.3.3 Zink falha sobre `Wrapper(Mali-G68)`?
- **Diagnóstico empírico**:
  1. `vulkaninfo` e `vkcube` funcionam perfeitamente em `Wrapper(Mali-G68)` (Vulkan `1.3.219`, 96 extensões de dispositivo, WSI XCB/Xlib presente).
  2. Com `WRAPPER_LOG_FILE=stdout WRAPPER_LOG_LEVEL=info`, o `pipetto-crypto-vulkan-icd-wrapper` registra explicitamente na Mali-G68 r38:
     ```text
     [info]: GPU Name: Mali-G68
     [info]: Driver Version: 38.1.0
     [info]: Disabling VK_EXT_calibrated_timestamps
     [info]: Disabling VK_EXT_extended_dynamic_state and VK_EXT_extended_dynamic_state2
     ```
  3. Ao forçar `WRAPPER_VK_VERSION=1.4` para contornar a checagem de `VK_EXT_extended_dynamic_state`, o Mesa 26.3.3 Zink revela o segundo bloqueio rígido:
     ```text
     MESA: error: Zink requires the nullDescriptor feature of KHR/EXT robustness2.
     ```
  4. O driver Mali `r38p1` não expõe `VK_EXT_robustness2`/`VK_KHR_robustness2` (`nullDescriptor`), e o wrapper só emula `robustness2` para perfis específicos (DXVK), não para `mesa zink`.
- **Decisão (sem hardcode)**: `gpu-stack` testa **capacidades reais** (`VK_EXT/KHR_robustness2` + `VK_EXT_extended_dynamic_state` ou teste vivo via `glxinfo` quando `DISPLAY` está ativo). Se um futuro driver Mali/PanVK/Turnip/Xclipse passar na sonda, Zink será selecionado automaticamente sem alterar uma linha de código.

### Problema 3: Conflito Mesa 26.3 entre GLX (`kopper`/`zink`) e EGL (`swrast`) no modo `virpipe`
- **Sintoma observado**:
  - Com apenas `GALLIUM_DRIVER=virpipe` (sem `LIBGL_KOPPER_DISABLE=1`): `eglinfo` (EGL X11) funcionava em hardware (`virgl`), mas `glxinfo` tentava carregar Kopper/Zink primeiro e falhava (`failed to load driver: zink`).
  - Com `MESA_LOADER_DRIVER_OVERRIDE=kms_swrast` (ou `swrast`): o loader X11 EGL (`dri2_x11.c`) emitia `mesa: swrast interface not found` a cada inicialização, além dos avisos benignos `MESA-EGL: warning: DRI3 error` / `failed to create dri2 screen` no Termux:X11 (que não expõe FD DRM via DRI3).
- **Solução validada**:
  ```sh
  unset LIBGL_ALWAYS_SOFTWARE MESA_LOADER_DRIVER_OVERRIDE
  export GALLIUM_DRIVER="virpipe"
  export LIBGL_KOPPER_DISABLE="1"
  export EGL_LOG_LEVEL="${EGL_LOG_LEVEL:-fatal}"
  export MESA_NO_ERROR="1"
  ```
  Esta combinação exata faz **GLX (`Accelerated: yes`), EGL 1.5 X11, GLES 3.1 (`es2_info`), Chromium e Vulkan nativo (`Wrapper(Mali-G68)`)** coexistirem simultaneamente com 100% de sucesso e **zero** avisos `MESA-EGL` / `mesa: swrast interface not found`.

### Problema 4: Crash SIGSEGV (`exit_code=11`) no Chromium 158 com `--use-angle=vulkan`
- **Diagnóstico empírico**: Testado com e sem `--enable-features=Vulkan`, com `LD_PRELOAD=$PREFIX/lib/libvulkan.so.1`, com `WRAPPER_SAFE_CREATE_DEVICE=1`, `WRAPPER_DISABLE_PLACED=1` e `WRAPPER_EXTENSION_BLACKLIST` removendo `VK_EXT_external_memory_dma_buf`, `VK_EXT_image_drm_format_modifier`, `VK_KHR_external_*_fd` e `VK_EXT_swapchain_maintenance1`.
- Com `WRAPPER_LOG_LEVEL=info`, o processo GPU do Chromium completa `vkCreateInstance`, seleciona `Mali-G68`, ativa as extensões em `vkCreateDevice` (incluindo `VK_ANDROID_external_memory_android_hardware_buffer` injetada pelo wrapper) e sofre `SIGSEGV` imediatamente após a criação do device.
- **Decisão**: O Chromium usa ANGLE sobre OpenGL ES / EGL (`--use-gl=angle --use-angle=gles-egl`) passando por `Mesa virpipe` → `virgl_test_server_android` (Mali-G68 GLES 3.2), onde inicializa sem erros de contexto e sem crashes.

### Problema 5: Crash do `virglrenderer` (`0x8d56`) em WebGL2 com `antialias: true`
- **Descoberta crítica via teste de pixel readback**:
  - Embora `chrome://gpu` ficasse todo verde com `--use-angle=gles-egl`, o teste real de renderização WebGL2 com `antialias: true` (o padrão da maioria dos sites!) derrubava o processo GPU (`exit_code=6`, `lost connection to rendering server on 8 read -1 104`).
  - O log do `virgl_test_server_android` revelou a causa exata:
    ```text
    Failed to complete framebuffer 0x8d56 chrome
    vrend_check_no_error: context error reported 1 "chrome" Unknown 1286
    context 1 failed to dispatch CLEAR: 22
    client: VTEST_CLIENT_ERROR_COMMAND_DISPATCH
    ```
    `0x8d56` é `GL_FRAMEBUFFER_INCOMPLETE_MULTISAMPLE`: ao usar `GL_EXT_multisampled_render_to_texture` sobre `virglrenderer`, há incompatibilidade na contagem de samples entre attachments de cor/profundidade no FBO do VirGL, fazendo `vrend` abortar a conexão do cliente.
- **Solução definitiva na camada Mesa + Chromium**:
  - No Mesa (protege **todas** as apps GLES/EGL, não apenas o Chromium):
    ```sh
    export MESA_EXTENSION_OVERRIDE="-GL_EXT_multisampled_render_to_texture"
    ```
  - No Chromium (`CHROMIUM_USER_FLAGS`):
    ```text
    --gpu-rasterization-msaa-sample-count=0
    ```
- **Verificação por readback de pixels e shader GLSL**:
  - Clear `(0.25, 0.5, 0.75, 1.0)` → pixel lido `[64, 128, 191, 255]`.
  - Triângulo GLSL `(0.0, 1.0, 0.0, 1.0)` em `webgl2` com `antialias: true` → pixel lido `[0, 255, 0, 255]`, `gl.getError() === 0`, `isContextLost() === false`, **0 crashes**.

### Problema 6: Seleção do backend interno do `virgl_test_server_android` (`native` vs `--angle-vulkan` vs `--angle-gl`)
- A versão `1.3.0-3` aceita `--angle-vulkan`, `--angle-null`, `--angle-gl`, `--venus`, ou nenhuma flag (`native`, GLES 3.2 direto na Mali-G68).
- Comparação empírica observada visualmente (captura X11 + Chromium 159), nos logs e nos benchmarks:
  - **`native` (padrão atual, sem flag):** comunica diretamente com `libGLES_mali.so` (GLES 3.2), entrega o maior throughput (**109.1 FPS** @ 1280×720 em `glxgears`), **0 erros `texImage2D 0x0502`** e renderização 100% íntegra de glifos, ícones UI, Canvas 2D, imagens e WebGL2 no Chromium.
  - **`--angle-vulkan`:** embora reporte `virgl (ANGLE (ARM, Vulkan 1.3.219 (Mali-G68)))` sem erros no log, corrompe texturas de canal único (`R8`/alpha swizzle) usadas pelo Skia do Chromium: **todos os glifos de texto ficam invisíveis e ícones monocromáticos da barra viram quadrados sólidos** (enquanto gradientes RGBA e triângulos WebGL2 renderizam).
  - **`--angle-gl`:** emite múltiplos erros `ERR: renderergl_utils.cpp:3065 texImage2D generated error 0x00000502` sob cargas do Chromium.
- **Decisão:** `DWM_VIRGL_BACKEND=auto` sobe `virgl_test_server_android` em modo **`native`** (com `angle-vulkan`, `angle-null` e `angle-gl` ainda selecionáveis via variável de ambiente para testes ou outros SoCs).

### Problema 7: `MESA_GL_VERSION_OVERRIDE=4.1COMPAT` no wrapper `gpu` vs. Chromium
- Aplicações OpenGL desktop sobre `virpipe` exigem `MESA_GL_VERSION_OVERRIDE=4.1COMPAT` e `MESA_GLSL_VERSION_OVERRIDE=410` (padrão da cadeia `virgl-angle`) para habilitar perfis modernos de OpenGL 4.1 Compatibility.
- No Chromium com `--use-angle=gl`, forçar desktop GL causava erros de shader no Skia; mantendo **`--use-angle=gles-egl`** (injetado pelo `~/bin/gpu`), o Chromium utiliza OpenGL ES 3.1 (que não sofre interferência de `MESA_GL_VERSION_OVERRIDE`) com **0 erros de shader**. Ambas as variáveis permanecem sobrescrevíveis no ambiente ao invocar `gpu`.

---

## 5. Display: Fullscreen Real e Escala HiDPI em Resolução Nativa (Nitidez Máxima)

No Samsung Galaxy Tab S10 Lite (`SM-X400`, painel 10.9" `2112×1320`, **~229 PPI**, `ro.sf.lcd_density=240`), elementos pequenos e barras do Android eram causados por **5 problemas combinados**, todos isolados e verificados empiricamente:

1. **`fullscreen:false` explícito em `termux-dwm.sh`**:
   - A função `configure_x11_preferences()` enviava `fullscreen:false` ao `termux-x11-preference` a cada boot, mantendo as barras de status/navegação do Android visíveis e reduzindo a área útil (`2112×1275` em vez dos `2112×1320` nativos).
   - **Correção**: Aplicados `fullscreen:true` (controlável via `DWM_FULLSCREEN`), `hideCutout:true`, `showAdditionalKbd:false`, `additionalKbdVisible:false`, `displayResolutionMode:native` e `displayStretch:false`.
2. **Por que manter `displayResolutionMode:native` em vez de `displayResolutionMode:scaled`?**
   - O modo `scaled` (ou `exact` em resolução menor) do Termux:X11 reduz o framebuffer X11 virtual (ex.: `1056×660`) e depois estica o bitmap via filtro bilinear/nearest no Android — deixando texto, PDFs (Zathura), páginas web (Chromium) e bordas **borrados ou serrilhados**.
   - Em **`displayResolutionMode:native`**, cada pixel X11 mapeia **1:1 para um pixel físico** do painel `2112×1320`. Todo glifo, curva vetorial e página é rasterizado na resolução máxima real do painel, entregando **nitidez máxima** (equivalente Retina `2×`, espaço lógico `1056×660`, ~115 PPI efetivos).
3. **Bug crítico de reset do X.Org apagando `xrdb` / `Xft.dpi` antes do `dwm`**:
   - Anteriormente, `termux-x11 "$DISPLAY" -br` subia **sem `-noreset` e sem `-dpi`**. Quando `xrdb -merge ~/.Xresources` conectava como único cliente X11 e desconectava antes do `dwm` abrir sua conexão, o servidor X.Org executava *Server Reset* e **apagava completamente `RESOURCE_MANAGER` (`Xft.dpi`)**, fazendo `dwm`, `dmenu` e apps Xft caírem silenciosamente em **96 DPI**!
   - **Correção**: `termux-x11` agora sobe com **`-br -noreset -dpi "$X11_DPI"`** (`192` DPI em `2×`), preservando `xrdb` intacto e reportando `192×193 dots per inch` nativamente via `xdpyinfo` (barra do `dwm` sobe de ~18 px para **34 px** nítidos).
4. **`st` (suckless terminal) ignorava `Xft.dpi` por usar `pixelsize=12`**:
   - O binário empacotado `/usr/bin/st` compila `Liberation Mono:pixelsize=12` (12 pixels físicos fixos = célula de `7.0×15.2 px` em 229 PPI).
   - **Correção**: Compilação nativa via [`~/bin/suckless`](../../bin/suckless) em `~/.local/bin/st` (com `monospace:size=10:antialias=true:autohint=false` em `config.def.h`, dispensando wrapper `~/bin/st`). Usando `size` em pontos (`pt`), o `st` obedece ao `Xft.dpi` (`192 DPI` → célula nítida de **`16.1×32.2 px`**, harmonizada 1:1 com `dwm` e `dmenu`).
5. **Prevenção de dupla escala em GTK3 / Qt e nitidez de fontes**:
   - **GTK3 (Zathura, etc.)**: Testado empiricamente em `libgtk-3.so`: com `Xft.dpi=192` e `GDK_SCALE=2`, o GTK3 escala widgets em `2×` e o texto em `GDK_SCALE × GDK_DPI_SCALE × (Xft.dpi / 96)`. Sem compensação, o texto ficaria **4×** (`screen_dpi=192.0` sobre buffer `2×`). Com **`GDK_SCALE=2` + `GDK_DPI_SCALE=0.5`** (`1 / GDK_SCALE`), `screen_dpi` converge para `96.0` sobre buffer `2×`, resultando em **exatamente `2.0×` nítido** em widgets, ícones, texto e renderização PDF MuPDF (e funciona também para escalas fracionárias como `1.5×` ou `1.75×`).
   - **Qt5/Qt6**: `QT_ENABLE_HIGHDPI_SCALING=1`, `QT_AUTO_SCREEN_SCALE_FACTOR=0`, `QT_SCALE_FACTOR=<escala>` e `QT_FONT_DPI=96` (mesma proteção contra dupla escala).
   - **Chromium**: `termux-dwm.sh` anexa automaticamente `--force-device-scale-factor=<escala>` em `CHROMIUM_USER_FLAGS` (quando não definido manualmente), renderizando UI e páginas em HiDPI nativo `2×` sem perda de aceleração GPU.
   - **Fontes e cursor**: `FREETYPE_PROPERTIES="truetype:interpreter-version=40"`, `XCURSOR_SIZE=48` (`24 × escala`), [`~/.Xresources`](../../.Xresources), [`~/.config/fontconfig/fonts.conf`](../../.config/fontconfig/fonts.conf) e [`~/.config/gtk-3.0/settings.ini`](../../.config/gtk-3.0/settings.ini) padronizados com `antialias=1`, `hintstyle=hintslight`, `autohint=0` e `rgba=none` (evita franjas coloridas de subpixel RGB em telas de tablet rotacionáveis).

| Camada / App | Antes (96 DPI efetivo / não-fullscreen) | Depois (`native` 2112×1320 + HiDPI `2×` / `192 DPI`) |
| --- | --- | --- |
| **Termux:X11** | `fullscreen=false` (`2112×1275`, barras Android visíveis), `96 DPI`, sem `-noreset` | `fullscreen=true`, `hideCutout=true`, `displayResolutionMode=native`, `-noreset -dpi 192` |
| **`xrdb` / `Xft.dpi`** | Apagado pelo reset do X.Org antes do `dwm` | Persistente (`Xft.dpi: 192`, `Xcursor.size: 48`, `Xft.rgba: none`) |
| **`dwm` / `dmenu`** | Barra ~18 px (96 DPI efetivo) | Barra **34 px** nítida (`monospace:size=10` @ 192 DPI) |
| **`st` (terminal)** | `pixelsize=12` fixo (`7.0×15.2 px`/célula) | `~/.local/bin/st` compilado com `monospace:size=10` (`16.1×32.2 px`/célula @ 192 DPI) |
| **Chromium** | Sem `--force-device-scale-factor` | `--force-device-scale-factor=2` (HiDPI nativo + VirGL HW) |
| **GTK3 (Zathura) / Qt** | Sem escala HiDPI (`1×`) | `GDK_SCALE=2`, `GDK_DPI_SCALE=0.5`, `QT_SCALE_FACTOR=2`, `QT_FONT_DPI=96` |

---

## 6. Benchmarks Empíricos e Antes vs. Depois

### 6.1 Throughput Gráfico (Medido neste SM-X400)

| Backend / Caminho | 300×300 (`glxgears`) | 1280×720 (`glxgears` / `vkcube`) | Multi-cliente (2× `glxgears` simultâneos) | Notas |
| --- | ---: | ---: | --- | --- |
| **PanVK v27.0.0 + Mesa Zink (`panvk-zink`, padrão atual)** | **388.8 FPS** | **240.3 FPS** (`glxgears`, **2.2× VirGL**) | Direto por processo (zero daemon) | **OpenGL 4.2 Core/Compat + GLES 3.1**; Chromium WebGL2 AA `[64,128,191,255]`, `ERR=0`, 0 crashes |
| **PanVK v27.0.0 Vulkan Nativo (`panvk`)** | — | **211.6 FPS** (`vkcube` MAILBOX, 300f em 1418 ms) | Direto por processo | `Mali-G68 MC5` Vulkan `1.3.370`, `mpv x11vk` `libplacebo` verificado |
| **Vulkan Wrapper (`Wrapper(Mali-G68)`)** | ~85.9 FPS (FIFO / VSync 90 Hz) | **551.5 FPS** (`vkcube` MAILBOX, 300 frames em 544 ms) | Direto por processo | Zero IPC; sem `robustness2`/`EDS` (inelegível para Zink) |
| **VirGL `native` (Mali-G68 GLES 3.2, fallback)** | 251.4 FPS | 109.1 FPS | Suportado | Fallback estável via `gpu --profile virgl`; zero `0x0502` |
| **VirGL `--angle-gl`** | 323.3 FPS | 95.5 FPS | 307.1 + 307.7 FPS | Emite erros `texImage2D 0x0502` no Chromium |
| **VirGL `--angle-vulkan`** | 188.5 FPS | 80.3 FPS | Suportado | Corrompe atlas de glifos/ícones `R8` no Chromium; uso apenas como override manual |
| **`llvmpipe` (CPU software baseline)** | 277.1 FPS | 71.4 FPS | Satura 8 cores CPU | Usado no isolamento do `dwm`; Chromium entra em blocklist |

### 6.2 Chromium 158/159 (`chrome://gpu` & WebGL2) — Antes vs. Depois

| Recurso | Antes (`llvmpipe`) | Fallback (`VirGL native`) | Padrão Atual (**`PanVK v27.0.0 + Zink`**) |
| --- | --- | --- | --- |
| **Renderer ANGLE** | `llvmpipe` (SW) | `ANGLE_OPENGLES_EGL` (Mali GLES 3.2) | **`ANGLE (Mesa, zink Vulkan 1.3(Mali-G68 MC5 (MESA_PANVK)), OpenGL 4.2)`** |
| **Canvas / Compositing / Rasterization** | Software only | Hardware accelerated | **Hardware accelerated** (`--use-gl=angle --use-angle=gl`) |
| **WebGL / WebGL2 (incl. `antialias: true`)** | Disabled / blocklisted | Hardware accelerated | **Hardware accelerated** (pixel readback `[64, 128, 191, 255]`, `ERR=0`, `LOST=false`) |
| **GPU Process Crashes** | Crash loop → bloqueado | **0** | **0** |
| **Daemon externo requerido** | Nenhum | `virgl_test_server_android` | **Nenhum** (acesso direto *rootless* a `/dev/mali0`) |
| **Video Decode / Encode & DRDC** | Software only / Disabled | Software only / Disabled | Software only / Disabled (limite arquitetural — ver §7) |

---

## 7. Limites Reais de Hardware e Fronteira Android/Termux

Para manter a stack honesta e previsível, estes são os limites estruturais **sem root/kernel customizado**:

1. **Decodificação/Codificação de Vídeo em Hardware (`Video Decode` / `Video Encode`)**:
   - No Android, o decodificador hardware do Exynos (`android-hardware-media-c2-hal-1-2` / Codec2 / MediaCodec) é exposto via Binder/NDK Android, **não** via VA-API, VDPAU ou V4L2 M2M Linux padrão que o Chromium Linux/X11 espera. Portanto, decodificação de vídeo dentro do Chromium X11 permanece em CPU (os 4× Cortex-A78 @ 2.4 GHz lidam confortavelmente com 1080p/60 H.264/VP9 em software).
2. **Direct Rendering Display Compositor (DRDC) / Zero-Copy DMA-BUF X11**:
   - `Termux:X11` apresenta frames via memória compartilhada (`MIT-SHM` / `libandroid-shmem`) para uma `Surface` Android; não há DRM render-node compartilhado entre `mali_kbase` e o compositor X11 para buffer-sharing zero-copy via DMA-BUF.
3. **Desktop OpenGL 4.3+ / Compute avançado no Valhall v9 (`JM`):**
   - Com **PanVK v27.0.0 + Zink**, o Mali-G68 MC5 expõe **OpenGL 4.2 Core/Compat + GLES 3.1 + Vulkan 1.3.370** diretamente sem VirGL. Recursos de OpenGL 4.3–4.6 ainda dependem de extensões Vulkan adicionais no PanVK Valhall v9 (Job Manager), e `virglrenderer-android` continua disponível como fallback GLES 3.2 (`gpu --profile virgl <app>`).

---

## 8. Design POSIX, Modularidade e Portabilidade Multi-Dispositivo

A refatoração eliminou todos os bashismos (`[[ ]]`, `local`, `${BASH_SOURCE}`, `wait -n -p`) e separou responsabilidades em peças independentes testadas com `sh -n` e `dash -n`:

### 8.1 [`~/bin/gpu-stack`](../../bin/gpu-stack), [`~/bin/gpu`](../../bin/gpu) e [`~/bin/dmenu_run`](../../bin/dmenu_run)
Utilitários POSIX autônomos e desacoplados reutilizáveis em Termux:X11, `.xinitrc` e Linux/BSD:

- `gpu-stack probe` — Inspeciona hardware, ICDs Vulkan, elegibilidade real do Zink e servidor VirGL, explicando a decisão.
- `gpu-stack env` — Emite `unset` + `export` POSIX prontos para `eval`. No Termux com VirGL, isola a sessão base do `dwm` em software (`llvmpipe` / `LIBGL_ALWAYS_SOFTWARE=1`) preservando Vulkan hardware; em Linux/BSD é no-op (`native`).
- `gpu-stack virgl-cmd` — Fonte única de verdade para resolver o binário e flags válidas do servidor VirGL (padrão `native`), consumida tanto por `termux-dwm.sh` quanto por `~/bin/gpu`.
- `gpu-stack audit` — Executa auditoria viva sobre o `DISPLAY` ativo (X11, Vulkan hardware, isolamento software da sessão base, aceleração via `gpu glxinfo`/`gpu eglinfo` e socket VirGL) com código de saída auditável (`0` = aprovado).
- `gpu <app> [args...]` — Wrapper POSIX + motor declarativo de política na Camada 1 (`~/bin/gpu`, `PATH` prioritário):
  - **Agnóstico de plataforma e backend:** em Linux/BSD executa `exec "$@"` (ou delega a `GPU_OFFLOAD_CMD`, como `prime-run`, se configurado); no Termux hidrata `$XDG_RUNTIME_DIR/dwm-gpu-<N>.env` quando chamado de shells externos, respeita `turnip`/`zink`/`swrast`, e em `virgl` remove `LIBGL_ALWAYS_SOFTWARE` e `MESA_LOADER_DRIVER_OVERRIDE`, exporta `GALLIUM_DRIVER=virpipe`, `MESA_GL_VERSION_OVERRIDE=4.1COMPAT`, `MESA_GLSL_VERSION_OVERRIDE=410`, guards Mesa 26.3 (`LIBGL_KOPPER_DISABLE=1`, `EGL_LOG_LEVEL=fatal`, `MESA_NO_ERROR=1` sobrescrevível, `MESA_EXTENSION_OVERRIDE=-GL_EXT_multisampled_render_to_texture`), `VTEST_SOCKET_NAME` (quando `GPU_VIRGL_SOCKET` está definido), ICD Vulkan e flags otimizadas e deduplicadas do Chromium (`--no-sandbox --ozone-platform=x11 --use-gl=angle --use-angle=gles-egl --ignore-gpu-blocklist --enable-gpu-rasterization --gpu-rasterization-msaa-sample-count=0 --enable-smooth-scrolling`, preservando `--force-device-scale-factor` e `--force-dark-mode` e respeitando `GPU_CHROMIUM_FLAGS_OVERRIDE`).
  - **Registro padronizado de apps (suckless plain-text):** lê [`~/.config/gpu/apps.conf`](../../.config/gpu/apps.conf) (Camada 1) seguido por `~/.config/gpu/apps.local.conf` (Camada 3 untracked, com suporte a `!padrao` para opt-out). Subcomandos: `gpu --match <cmd>`, `gpu --list`, `gpu --auto <cmd> [args...]`, `gpu --dry-run <cmd> [args...]`, além de `--detached` (para disparar daemons/apps desacoplados como `xdg-open` sem matar um servidor VirGL recém-iniciado). Para vídeo em X11 no Termux, utilize o pacote `mpv-x` (o `mpv` padrão é headless sem `--gpu-context=x11*`).
- `dmenu_run` (`~/bin/dmenu_run`, precede `~/.local/bin/dmenu_run` via `$HOME/bin` mantendo `src/suckless/dmenu/dmenu_run` upstream intocado):
  - Encaminha todos os argumentos CLI diretamente ao `dmenu` e consulta `gpu --match <base>` sobre o comando selecionado.
  - Comandos listados (como `chromium-browser`, `mpv`, `glxgears`, etc.) são disparados já acelerados via `~/bin/gpu` (diretamente sem fork de shell extra quando sem argumentos/metacaracteres, ou via `sh -c "exec gpu ..."` preservando aspas/argumentos); pipelines compostos e comandos fora da lista seguem o fluxo padrão do `dmenu_run`.
- `xdg-open` (`~/bin/xdg-open`): consulta o mesmo `gpu --match` sobre o executável do `.desktop` resolvido (ex.: `chromium.desktop`, `mpv.desktop`), garantindo que URLs abertas por terminal/Neovim/Zathura/Thunar também recebam aceleração GPU.

### 8.2 [`~/bin/termux-dwm.sh`](../../.local/share/dotfiles/os/termux/bin/termux-dwm.sh)
Supervisor POSIX (`#!/bin/sh`) da sessão completa:
- **Supervisão sem polling (POSIX FIFO)**: Utiliza um named pipe (`$XDG_RUNTIME_DIR/dwm-events-<N>.fifo`) aberto em FD 3 para aguardar bloqueado no kernel a saída do `Termux:X11` ou da sessão `dwm` — zero uso de CPU em idle e zero dependência de `bash 5.1+`.
- **Snapshot auditável de runtime**: Grava `$XDG_RUNTIME_DIR/dwm-gpu-<N>.env` (`0600`), permitindo que qualquer shell externo (SSH, outra aba do Termux) faça `. "$XDG_RUNTIME_DIR/dwm-gpu-0.env"` ou rode `termux-dwm.sh --audit`.
- **Fallback automático em falha de boot**: Se o daemon VirGL falhar ao subir ou não criar o socket dentro do timeout, o supervisor degrada automaticamente para `swrast` e registra o motivo em `~/.local/state/dwm/session.log`.
- **Teardown determinístico**: Encerra na ordem correta: sessão `dwm` (process group inteiro via `setsid`) → ponte VirGL → `Termux:X11` (broadcast `ACTION_STOP` + processo) → PulseAudio (se iniciado pelo supervisor) → sockets, PIDs, FIFO e snapshot.

### 8.3 Matriz de Comportamento em Outros Dispositivos / Setups

| Dispositivo / Ambiente | Detecção Automática (`gpu-stack` em `mode=auto`) | Stack Resultante |
| --- | --- | --- |
| **Samsung SM-X400 / Exynos Mali-G68 com PanVK (`~/.local/opt/panvk/`)** | `panfrost_icd` OK (Vulkan `1.3.370`, X11 WSI + `robustness2` + `EDS`) | **`panvk-zink` isolado**: `dwm` em `llvmpipe` + Vulkan direto (`Mali-G68 MC5`) + `gpu <app>`/`dmenu_run` via Mesa Zink (OpenGL 4.2, zero VirGL) |
| **Android Mali sem PanVK instalado** | `wrapper_icd` OK (Vulkan 1.3), Zink inelegível, `virgl_test_server_android` presente | **Híbrido VirGL isolado**: `dwm` em `llvmpipe` + Vulkan direto (`Wrapper(Mali-G68)`) + `gpu <app>` via VirGL `native` |
| **Android Qualcomm Adreno + Turnip** | `freedreno_icd` OK com X11 WSI + `robustness2` + `EDS` | **`turnip` / Zink** (OpenGL 4.6 + Vulkan nativo, sem VirGL, `TU_DEBUG=noconform`) |
| **Android sem Vulkan wrapper (apenas VirGL)** | Sem ICD hardware válido, `virgl_test_server_android` presente | **`virgl`** (OpenGL/GLES em hardware) |
| **Linux Nativo (Alpine, Arch, Debian, etc.) com `/dev/dri/renderD*`** | `platform=posix-linux` + DRM render node acessível | **`native`** (Mesa DRM/DRI3 limpo, sem overrides Termux) |
| **Qualquer ambiente sem GPU disponível** | Sem DRM, sem Zink, sem VirGL | **`swrast`** (`llvmpipe` estável, Chromium sem `--ignore-gpu-blocklist`) |

---

## 9. Runbook Operacional e Overrides

### Comandos do Dia a Dia
```sh
# Iniciar sessão dwm em primeiro plano ou background
termux-dwm.sh
termux-dwm.sh --bg

# Ver status da sessão, VirGL, áudio e sonda da stack gráfica
termux-dwm.sh --status

# Executar qualquer aplicação com aceleração PanVK + Zink (padrão no SM-X400; automático via dmenu/apps.conf)
gpu chromium-browser
gpu glxgears -geometry 1280x720
gpu mpv video.mp4

# Alternar perfil por aplicação sob demanda (sem reiniciar o dwm)
gpu --profile panvk vkcube --present_mode 1          # Vulkan puro PanVK (GL isolado em llvmpipe)
gpu --profile panvk-zink glxinfo -B                  # OpenGL 4.2 via Mesa Zink sobre PanVK
gpu --profile virgl chromium-browser                 # Fallback instantâneo para VirGL native
gpu --profile swrast glxgears                        # Fallback CPU llvmpipe

# Reinstalar/atualizar o artefato PanVK isolado (~/.local/opt/panvk) via bootstrap
~/bin/bootstrap.sh --with-panvk

# Forçar sessão inteira em fallback VirGL ou desativar preferência PanVK
DWM_GPU_MODE=virgl termux-dwm.sh --bg
DWM_PREFER_PANVK=0 termux-dwm.sh --bg

# Inspecionar a lista padronizada de apps acelerados e simular o dispatch sem abrir a app
gpu --list
gpu --match chromium-browser && echo "bound"
gpu --dry-run chromium-browser
printf 'chromium-browser\n' | DMENU_RUN_DRY_RUN=1 DMENU_PATH_BIN=cat DMENU_BIN=cat dmenu_run

# Auditoria comportamental completa do sistema (zero mutação por padrão; --active-probes para testes ativos)
dots-doctor --skip-live
dots-doctor --skip-live --active-probes

# Sobrescrever perfil OpenGL, MESA_NO_ERROR ou nível de log EGL no wrapper gpu quando necessário
MESA_GL_VERSION_OVERRIDE=4.3COMPAT MESA_GLSL_VERSION_OVERRIDE=430 gpu <app>
MESA_NO_ERROR=0 EGL_LOG_LEVEL=debug gpu eglinfo -B -p x11

# Auditar a stack gráfica viva (isolamento da sessão + gpu GLX/EGL + Vulkan + VirGL socket)
termux-dwm.sh --audit

# Encerrar tudo de forma limpa
termux-dwm.sh --stop

# Inspecionar exatamente o que será exportado antes de subir
gpu-stack probe
gpu-stack env
```

### Variáveis de Override (Testes, Debug ou Outros Dispositivos)
```sh
# Ajustar escala HiDPI dinamicamente em resolução nativa (padrão auto -> 2x / 192 DPI no SM-X400)
DWM_SCALE=1.75 termux-dwm.sh --bg      # 168 DPI (mais espaço útil, ainda nítido)
DWM_SCALE=1.5 termux-dwm.sh --bg       # 144 DPI
DWM_DPI=216 termux-dwm.sh --bg         # Override explícito por DPI (2.25x)

# Usar socket VirGL dedicado em paralelo à sessão ativa
GPU_VIRGL_SOCKET="$TMPDIR/.virgl_custom" gpu <app>

# Desabilitar fullscreen imersivo temporariamente se precisar das barras Android
DWM_FULLSCREEN=false termux-dwm.sh --bg

# Forçar backend VirGL específico (padrão auto -> native; alternativas: angle-vulkan, angle-null, angle-gl)
DWM_VIRGL_BACKEND=angle-vulkan termux-dwm.sh --bg

# Forçar fallback software para isolar bugs de driver
DWM_GPU_MODE=swrast termux-dwm.sh --bg

# Testar um ICD Vulkan customizado (ex.: driver AdrenoTools / PanVK)
DWM_VK_ICD=/caminho/para/icd.json DWM_GPU_MODE=zink termux-dwm.sh --bg

# Iniciar sem abrir automaticamente a Activity Android do Termux:X11 (útil via SSH)
DWM_NO_ACTIVITY_LAUNCH=1 termux-dwm.sh --bg

# Sobrescrever flags do Chromium manualmente
CHROMIUM_USER_FLAGS="--no-sandbox --ozone-platform=x11 ..." termux-dwm.sh --bg
```

### Integração Opcional com `.xinitrc` (Linux Tradicional / Proot)
Em sistemas Linux tradicionais usando [`~/.xinitrc`](../../.xinitrc), basta adicionar antes do `exec dwm`:
```sh
if [ -x "$HOME/bin/gpu-stack" ]; then
    eval "$("$HOME/bin/gpu-stack" env)"
fi
```
Em Linux com `/dev/dri/renderD*`, `gpu-stack` detecta `native` automaticamente e não interfere nos drivers DRM do sistema.
