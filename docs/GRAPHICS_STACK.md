# Arquitetura Gráfica POSIX para Termux:X11 + dwm (Samsung SM-X400 / Mali-G68)

Documentação técnica auditável das decisões arquiteturais, diagnóstico empírico, benchmarks, workarounds validados e limites reais de hardware/OS da stack gráfica implementada em [`~/bin/gpu-stack`](../bin/gpu-stack) e [`~/bin/termux-dwm.sh`](../bin/termux-dwm.sh).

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
| **Driver Proprietário Android** | `libGLES_mali.so` (`v1.r38p1-01eac0`), OpenGL ES 3.2, Vulkan `1.3.219` (`driverVersion 38.1.0`) |
| **Dispositivos Kernel** | `/dev/mali0` (`mali_kbase`, `crw-rw-rw-`), `/dev/dri/{card0,renderD128}` (`exynos-drm`, display KMS apenas — **sem** 3D DRM) |
| **Display** | Painel 10.9" `2112×1320` (~229 PPI, `ro.sf.lcd_density=240`) @ **89.94 Hz (~90 Hz)** (`2112×1275` sem fullscreen), `BGRA_8888`, sRGB / Wide Color |
| **Servidor X11** | `termux-x11-nightly` (X.Org `21.1.99`) com `DRI3`, `Present`, `MIT-SHM`, `GLX`, `RENDER`, `Composite`, `DAMAGE`, `RANDR` |
| **Stack Userspace Termux** | `mesa 26.3.3`, `vulkan-loader-generic 1.4.372`, `pipetto-crypto-vulkan-icd-wrapper 0.0.2`, `virglrenderer-android 1.3.0-3`, `chromium 158.0.8127.88`, `dwm 6.8` |

---

## 2. Análise Forense do Relatório Original (`about://gpu`)

O relatório inicial em [`~/Downloads/about-gpu-2026-12-25T15-36-58-143Z.txt`](Downloads/about-gpu-2026-12-25T15-36-58-143Z.txt) e o log em [`~/.local/state/dwm/session.log`](.local/state/dwm/session.log) apresentavam **todas** as features gráficas do Chromium desabilitadas (`Software only` / `Disabled`). A cadeia causal foi composta por 4 falhas acumuladas:

1. **Ausência de ICD Vulkan de hardware e de ponte VirGL instalada**:
   - Apenas `mesa-vulkan-icd-swrast` (`lvp_icd.aarch64.json`, Lavapipe em CPU) existia em `$PREFIX/share/vulkan/icd.d`.
   - `virgl_test_server_android` não estava instalado.
   - Consequentemente, o `termux-dwm.sh` anterior caiu diretamente em `GALLIUM_DRIVER=llvmpipe` + `LIBGL_ALWAYS_SOFTWARE=1`.
2. **Blocklist e crash-loop do Chromium sobre `llvmpipe`**:
   - O Chromium detectou `ANGLE (Mesa, llvmpipe (LLVM 21.1.8 128 bits), OpenGL 4.6)` e desabilitou `Canvas`, `Compositing`, `Rasterization`, `OpenGL`, `WebGL` e `WebGPU`.
3. **Loader Vulkan embutido do Chromium sem `XDG_DATA_DIRS` / `VK_DRIVER_FILES`**:
   - O binário `$PREFIX/lib/chromium/libvulkan.so.1` busca ICDs em `XDG_DATA_DIRS` (padrão Linux `/usr/share/vulkan/icd.d`, ignorando `$PREFIX/share/vulkan/icd.d` quando `XDG_DATA_DIRS` e `VK_DRIVER_FILES`/`VK_ICD_FILENAMES` não estão exportados), resultando em `Warning: vkCreateInstance: Found no drivers!`.
4. **Pacotes obsoletos/conflitantes no manifesto de bootstrap**:
   - [`~/.local/share/package-manager/termux`](.local/share/package-manager/termux) referenciava `virglrenderer-mesa-zink` (inexistente) e `vulkan-loader-android` (que entra em conflito com `vulkan-loader-generic` exigido pelo Mesa e não expõe WSI X11 `VK_KHR_xcb_surface`/`VK_KHR_xlib_surface`).

---

## 3. Arquitetura Escolhida: Stack Híbrida Dual-Path (Capability-Driven)

Em vez de forçar um único caminho quebrado ou hardcodar "Mali-G68", a stack foi dividida em um motor POSIX desacoplado ([`~/bin/gpu-stack`](bin/gpu-stack)) que sonda capacidades reais em runtime e seleciona a melhor combinação disponível para **qualquer** dispositivo.

No `SM-X400` (Mali-G68 r38p1), o probing automático converge para a **Arquitetura Híbrida Dual-Path**:

```text
                       +-------------------------------------------+
                       |           Sessão X11 (dwm :0)             |
                       |        Termux:X11 (MIT-SHM / XCB)         |
                       +---------------------+---------------------+
                                             |
              +------------------------------+------------------------------+
              |                                                             |
              v                                                             v
+--------------------------------------+     +------------------------------------------+
|  Caminho A: Vulkan Nativo (Direto)   |     |  Caminho B: OpenGL / GLES / Chromium     |
|  vkcube, vkmark, mpv vulkan, etc.    |     |  GLX, EGL, GLES 3.1, GTK/Qt/SDL, Chrome  |
+------------------+-------------------+     +--------------------+---------------------+
                   |                                              |
                   | VK_ICD_FILENAMES /                           | GALLIUM_DRIVER=virpipe
                   | VK_DRIVER_FILES                              | MESA_LOADER_DRIVER_OVERRIDE=kms_swrast
                   v                                              | LIBGL_KOPPER_DISABLE=1
+--------------------------------------+                          | MESA_EXTENSION_OVERRIDE=-GL_EXT_multisampled_render_to_texture
|  vulkan-loader-generic (1.4.372)     |                          v
|  -> libvulkan_wrapper.so (WSI X11)   |     +------------------------------------------+
+------------------+-------------------+     |  Mesa 26.3.3 (libgallium virpipe)        |
                   |                         +--------------------+---------------------+
                   | dlopen                                       | Unix Socket ($TMPDIR/.virgl_test)
                   v                                              v
+--------------------------------------+     +------------------------------------------+
|  /system/lib64/libvulkan.so          |     |  virgl_test_server_android (native GLES) |
|  -> /vendor/lib64/hw/vulkan.mali.so  |     |  -> /system/lib64/libEGL.so + GLESv2     |
+------------------+-------------------+     +--------------------+---------------------+
                   |                                              |
                   +----------------------+-----------------------+
                                          |
                                          v
                   +----------------------------------------------+
                   |   /vendor/lib64/egl/libGLES_mali.so (r38p1)  |
                   |            -> /dev/mali0 (mali_kbase)        |
                   |         ARM Mali-G68 Hardware GPU            |
                   +----------------------------------------------+
```

### Por que dois caminhos simultâneos?
- **Aplicações Vulkan nativas** executam diretamente na Mali-G68 via `libvulkan_wrapper.so` (WSI XCB/Xlib), **sem** IPC de socket e atingindo **551 FPS @ 1280×720** (`vkcube`, `PRESENT_MODE_MAILBOX_KHR`).
- **Aplicações OpenGL / GLES / Chromium** executam na Mali-G68 via `Mesa virpipe` → `virgl_test_server_android` (GLES 3.2 nativo do Android, **sem** camada ANGLE extra no host), atingindo **109 FPS @ 1280×720** e aceleração de hardware completa no Chromium (`Canvas`, `Compositing`, `Rasterization`, `OpenGL`, `WebGL 1/2`, `WebGPU`) com **0 crashes**.

---

## 4. Problemas Encontrados, Causas Raiz e Workarounds Validados

Cada workaround abaixo foi isolado e comprovado empiricamente neste tablet — nenhum é "folclore" copiado de guias genéricos.

### Problema 1: Por que Panfrost / Panthor (Mesa DRM nativo) não funciona aqui?
- **Causa raiz**: O kernel Android 5.15 da Samsung usa o driver proprietário `mali_kbase` (`/dev/mali0`), **não** o driver DRM upstream `panfrost`/`panthor`. Os nós `/dev/dri/card0` e `/dev/dri/renderD128` pertencem ao controlador de display `exynos-drm` (KMS 2D apenas, sem renderizador 3D).
- **Decisão**: Acesso à GPU em userspace sem root/kernel customizado deve passar pelo driver proprietário Android (`libGLES_mali.so` / `vulkan.mali.so`) via Vulkan Wrapper ICD e/ou VirGL Android.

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
  - Com apenas `GALLIUM_DRIVER=virpipe`: `eglinfo` (EGL X11) funcionava em hardware (`virgl`), mas `glxinfo` tentava carregar Kopper/Zink primeiro e falhava (`failed to load driver: zink`).
  - Com `MESA_LOADER_DRIVER_OVERRIDE=swrast`: `glxinfo` funcionava (`virgl`), mas `eglinfo`/`es2_info` falhava com `mesa: swrast interface not found`.
  - Com `LIBGL_ALWAYS_SOFTWARE=1` (sem `kms_swrast`): o Mesa 26.3 redirecionava GLX para `zink Vulkan 1.4(llvmpipe)` (CPU!) mesmo com `GALLIUM_DRIVER=virpipe`.
- **Solução validada**:
  ```sh
  export GALLIUM_DRIVER="virpipe"
  export MESA_LOADER_DRIVER_OVERRIDE="kms_swrast"
  export LIBGL_KOPPER_DISABLE="1"
  export MESA_NO_ERROR="1"
  ```
  Esta combinação exata faz **GLX (`Accelerated: yes`), EGL 1.5 X11, GLES 3.1 (`es2_info`) e Vulkan nativo (`Wrapper(Mali-G68)`)** coexistirem simultaneamente com 100% de sucesso.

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

### Problema 6: Seleção do backend interno do `virgl_test_server_android` (`native` vs `--angle-gl` vs `--angle-vulkan`)
- O `termux-dwm.sh` antigo testava uma flag inexistente (`--use-angle`); a versão `1.3.0-3` aceita `--angle-gl`, `--angle-vulkan`, `--angle-null`, `--venus`, ou **nenhuma flag** (GLES nativo direto no Android `libEGL.so`/`libGLES_mali.so`).
- Comparação empírica observada nos logs e benchmarks:
  - **`native` (sem flag)**: Mais rápido em 1280×720 (**109.1 FPS**), elimina uma camada inteira de tradução ANGLE no servidor e gera **0 erros `texImage2D 0x0502`**.
  - **`--angle-gl`**: Mais rápido em janela minúscula (300×300), mas mais lento em 1280×720 (**95.5 FPS**) e emite múltiplos erros `ERR: renderergl_utils.cpp:3065 texImage2D generated error 0x00000502` sob cargas do Chromium.
  - **`--angle-vulkan`**: Limpo de erros `texImage2D`, porém mais lento (**80.3 FPS** @ 1280×720) pelo overhead extra de tradução GLES→Vulkan no ANGLE do servidor.
- **Decisão**: `DWM_VIRGL_BACKEND=auto` escolhe `native`, mantendo `angle-vulkan` e `angle-gl` selecionáveis via variável de ambiente para outros dispositivos (ex.: GPUs com driver GLES proprietário bugado onde `--angle-vulkan` seja preferível).

### Problema 7: Por que não forçar `MESA_GL_VERSION_OVERRIDE=4.0` no VirGL?
- Ao testar o Chromium com `--use-angle=gl` + `MESA_GL_VERSION_OVERRIDE=4.0`, o Skia tentou compilar shaders desktop OpenGL 4.0 não suportados pelo backend GLES 3.1 do VirGL, gerando cascata de `Skia shader compilation error`.
- Com `--use-angle=gles-egl` e **sem** `MESA_GL_VERSION_OVERRIDE`, o Chromium usa OpenGL ES 3.1 real do VirGL com **0 erros de compilação de shader**.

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
   - **Correção**: Wrapper POSIX [`~/bin/st`](bin/st) (prioritário no `PATH`) injeta `-f "${DWM_ST_FONT:-monospace:size=10:antialias=true:autohint=false}"` quando o usuário não passa `-f`. Usando `size` em pontos (`pt`), o `st` obedece ao `Xft.dpi` (`192 DPI` → célula nítida de **`16.1×32.2 px`**, harmonizada 1:1 com `dwm` e `dmenu`).
5. **Prevenção de dupla escala em GTK3 / Qt e nitidez de fontes**:
   - **GTK3 (Zathura, etc.)**: Testado empiricamente em `libgtk-3.so`: com `Xft.dpi=192` e `GDK_SCALE=2`, o GTK3 escala widgets em `2×` e o texto em `GDK_SCALE × GDK_DPI_SCALE × (Xft.dpi / 96)`. Sem compensação, o texto ficaria **4×** (`screen_dpi=192.0` sobre buffer `2×`). Com **`GDK_SCALE=2` + `GDK_DPI_SCALE=0.5`** (`1 / GDK_SCALE`), `screen_dpi` converge para `96.0` sobre buffer `2×`, resultando em **exatamente `2.0×` nítido** em widgets, ícones, texto e renderização PDF MuPDF (e funciona também para escalas fracionárias como `1.5×` ou `1.75×`).
   - **Qt5/Qt6**: `QT_ENABLE_HIGHDPI_SCALING=1`, `QT_AUTO_SCREEN_SCALE_FACTOR=0`, `QT_SCALE_FACTOR=<escala>` e `QT_FONT_DPI=96` (mesma proteção contra dupla escala).
   - **Chromium**: `termux-dwm.sh` anexa automaticamente `--force-device-scale-factor=<escala>` em `CHROMIUM_USER_FLAGS` (quando não definido manualmente), renderizando UI e páginas em HiDPI nativo `2×` sem perda de aceleração GPU.
   - **Fontes e cursor**: `FREETYPE_PROPERTIES="truetype:interpreter-version=40"`, `XCURSOR_SIZE=48` (`24 × escala`), [`~/.Xresources`](.Xresources), [`~/.config/fontconfig/fonts.conf`](.config/fontconfig/fonts.conf) e [`~/.config/gtk-3.0/settings.ini`](.config/gtk-3.0/settings.ini) padronizados com `antialias=1`, `hintstyle=hintslight`, `autohint=0` e `rgba=none` (evita franjas coloridas de subpixel RGB em telas de tablet rotacionáveis).

| Camada / App | Antes (96 DPI efetivo / não-fullscreen) | Depois (`native` 2112×1320 + HiDPI `2×` / `192 DPI`) |
| --- | --- | --- |
| **Termux:X11** | `fullscreen=false` (`2112×1275`, barras Android visíveis), `96 DPI`, sem `-noreset` | `fullscreen=true`, `hideCutout=true`, `displayResolutionMode=native`, `-noreset -dpi 192` |
| **`xrdb` / `Xft.dpi`** | Apagado pelo reset do X.Org antes do `dwm` | Persistente (`Xft.dpi: 192`, `Xcursor.size: 48`, `Xft.rgba: none`) |
| **`dwm` / `dmenu`** | Barra ~18 px (96 DPI efetivo) | Barra **34 px** nítida (`monospace:size=10` @ 192 DPI) |
| **`st` (terminal)** | `pixelsize=12` fixo (`7.0×15.2 px`/célula) | [`~/bin/st`](bin/st) com `monospace:size=10` (`16.1×32.2 px`/célula @ 192 DPI) |
| **Chromium** | Sem `--force-device-scale-factor` | `--force-device-scale-factor=2` (HiDPI nativo + VirGL HW) |
| **GTK3 (Zathura) / Qt** | Sem escala HiDPI (`1×`) | `GDK_SCALE=2`, `GDK_DPI_SCALE=0.5`, `QT_SCALE_FACTOR=2`, `QT_FONT_DPI=96` |

---

## 6. Benchmarks Empíricos e Antes vs. Depois

### 6.1 Throughput Gráfico (Medido neste SM-X400)

| Backend / Caminho | 300×300 (`glxgears`) | 1280×720 (`glxgears` / `vkcube`) | Multi-cliente (2× `glxgears` simultâneos) | Notas |
| --- | ---: | ---: | --- | --- |
| **Vulkan Nativo (`Wrapper(Mali-G68)`)** | ~85.9 FPS (FIFO / VSync 90 Hz) | **551.5 FPS** (`vkcube` MAILBOX, 300 frames em 544 ms) | Direto por processo | Zero IPC, menor latência |
| **VirGL `native` (Mali-G68 GLES 3.2)** | 251.4 FPS | **109.1 FPS** | Suportado | Melhor equilíbrio GLX/EGL/Chromium; zero `0x0502` |
| **VirGL `--angle-gl`** | 323.3 FPS | 95.5 FPS | 307.1 + 307.7 FPS | Emite erros `texImage2D 0x0502` no Chromium |
| **VirGL `--angle-vulkan`** | 188.5 FPS | 80.3 FPS | Suportado | Boa alternativa se GLES nativo falhar em outro SoC |
| **`llvmpipe` (CPU software baseline)** | 277.1 FPS | 71.4 FPS | Satura 8 cores CPU | Consumo alto de CPU/bateria; Chromium entra em blocklist |

### 6.2 Chromium 158 (`chrome://gpu`) — Antes vs. Depois

| Recurso | Antes (`llvmpipe`) | Depois (`Hybrid Vulkan + VirGL native`) |
| --- | --- | --- |
| **Canvas** | Software only (disabled) | **Hardware accelerated** |
| **Compositing** | Software only (disabled) | **Hardware accelerated** |
| **Multiple Raster Threads** | Disabled | **Enabled** |
| **OpenGL** | Disabled | **Enabled** (`ANGLE_OPENGLES_EGL` / Mali-G68) |
| **Rasterization** | Software only (disabled) | **Hardware accelerated on all pages** |
| **WebGL / WebGL2 (incl. AA)** | Disabled / blocklisted | **Hardware accelerated** (pixel + shader verificado) |
| **WebGPU & WebGPU interop** | Disabled | **Hardware accelerated** |
| **GPU Process Crashes** | Crash loop → bloqueado | **0** |
| **Video Decode / Encode** | Software only | Software only (limite arquitetural — ver §7) |
| **DRDC / Zero-Copy** | Disabled | Disabled (limite arquitetural — ver §7) |

---

## 7. Limites Reais de Hardware e Fronteira Android/Termux

Para manter a stack honesta e previsível, estes são os limites estruturais **sem root/kernel customizado**:

1. **Decodificação/Codificação de Vídeo em Hardware (`Video Decode` / `Video Encode`)**:
   - No Android, o decodificador hardware do Exynos (`android-hardware-media-c2-hal-1-2` / Codec2 / MediaCodec) é exposto via Binder/NDK Android, **não** via VA-API, VDPAU ou V4L2 M2M Linux padrão que o Chromium Linux/X11 espera. Portanto, decodificação de vídeo dentro do Chromium X11 permanece em CPU (os 4× Cortex-A78 @ 2.4 GHz lidam confortavelmente com 1080p/60 H.264/VP9 em software).
2. **Direct Rendering Display Compositor (DRDC) / Zero-Copy DMA-BUF X11**:
   - `Termux:X11` apresenta frames via memória compartilhada (`MIT-SHM` / `libandroid-shmem`) para uma `Surface` Android; não há DRM render-node compartilhado entre `mali_kbase` e o compositor X11 para buffer-sharing zero-copy via DMA-BUF.
3. **Desktop OpenGL 4.x Core em VirGL**:
   - `virglrenderer-android` sobre GLES 3.2 expõe OpenGL Compat 2.1 e **OpenGL ES 3.1**. Aplicações modernas devem preferir **Vulkan** (caminho direto na Mali-G68, 1.3.219) ou **OpenGL ES 3.x / EGL**. Para jogos/apps que exigem OpenGL 4.6 via Zink, a limitação é do driver Mali `r38p1` (falta `nullDescriptor`); se o dispositivo receber driver compatível ou for migrado para hardware Adreno/Turnip, `gpu-stack` ativa Zink automaticamente.

---

## 8. Design POSIX, Modularidade e Portabilidade Multi-Dispositivo

A refatoração eliminou todos os bashismos (`[[ ]]`, `local`, `${BASH_SOURCE}`, `wait -n -p`) e separou responsabilidades em peças independentes testadas com `sh -n` e `dash -n`:

### 8.1 [`~/bin/gpu-stack`](bin/gpu-stack)
Utilitário POSIX autônomo (padrão `ssh-agent` / `dbus-launch --sh-syntax`) reutilizável por `termux-dwm.sh`, `.xinitrc`, containers `proot` ou sessões Linux desktop:

- `gpu-stack probe` — Inspeciona hardware, ICDs Vulkan, elegibilidade real do Zink e servidor VirGL, explicando a decisão.
- `gpu-stack env` — Emite `unset` + `export` POSIX prontos para `eval`, garantindo ambiente limpo sem herança suja de variáveis antigas.
- `gpu-stack virgl-cmd` — Resolve dinamicamente o binário e flags válidas do servidor VirGL.
- `gpu-stack audit` — Executa auditoria viva sobre o `DISPLAY` ativo (X11, Vulkan hardware, GLX `Accelerated: yes`, EGL/GLES X11 e socket VirGL) com código de saída auditável (`0` = aprovado).

### 8.2 [`~/bin/termux-dwm.sh`](bin/termux-dwm.sh) e [`~/bin/st`](bin/st)
Supervisor POSIX (`#!/bin/sh`) da sessão completa:
- **Supervisão sem polling (POSIX FIFO)**: Utiliza um named pipe (`$XDG_RUNTIME_DIR/dwm-events-<N>.fifo`) aberto em FD 3 para aguardar bloqueado no kernel a saída do `Termux:X11` ou da sessão `dwm` — zero uso de CPU em idle e zero dependência de `bash 5.1+`.
- **Snapshot auditável de runtime**: Grava `$XDG_RUNTIME_DIR/dwm-gpu-<N>.env` (`0600`), permitindo que qualquer shell externo (SSH, outra aba do Termux) faça `. "$XDG_RUNTIME_DIR/dwm-gpu-0.env"` ou rode `termux-dwm.sh --audit`.
- **Fallback automático em falha de boot**: Se o daemon VirGL falhar ao subir ou não criar o socket dentro do timeout, o supervisor degrada automaticamente para `swrast` e registra o motivo em [`~/.local/state/dwm/session.log`](.local/state/dwm/session.log).
- **Teardown determinístico**: Encerra na ordem correta: sessão `dwm` (process group inteiro via `setsid`) → ponte VirGL → `Termux:X11` (broadcast `ACTION_STOP` + processo) → PulseAudio (se iniciado pelo supervisor) → sockets, PIDs, FIFO e snapshot.

### 8.3 Matriz de Comportamento em Outros Dispositivos / Setups

| Dispositivo / Ambiente | Detecção Automática (`gpu-stack` em `mode=auto`) | Stack Resultante |
| --- | --- | --- |
| **Samsung SM-X400 / Exynos Mali-G68 (este tablet)** | `wrapper_icd` OK (Vulkan 1.3), Zink inelegível (sem `robustness2`/`EDS`), `virgl_test_server_android` presente | **Híbrido**: Vulkan direto (`Wrapper(Mali-G68)`) + VirGL `native` (GLX/EGL/Chromium) |
| **Android Qualcomm Adreno + Turnip** | `freedreno_icd` OK com `robustness2` + `EDS` | **`turnip` / Zink** (OpenGL 4.6 + Vulkan nativo, sem VirGL, `TU_DEBUG=noconform`) |
| **Android Mali recente / Xclipse / PanVK com `robustness2` + `EDS`** | ICD Vulkan passa na checagem de capacidades / `glxinfo` vivo | **`zink`** (OpenGL 4.6 + Vulkan nativo, sem VirGL) |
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

# Auditar a stack gráfica viva (Vulkan + GLX + EGL/GLES + VirGL socket)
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

# Ajustar fonte padrão do terminal st (pontos escalam com Xft.dpi)
DWM_ST_FONT="monospace:size=9:antialias=true:autohint=false" termux-dwm.sh --bg

# Desabilitar fullscreen imersivo temporariamente se precisar das barras Android
DWM_FULLSCREEN=false termux-dwm.sh --bg

# Forçar backend VirGL específico (ex.: testar ANGLE-Vulkan)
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
Em sistemas Linux tradicionais usando [`~/.xinitrc`](.xinitrc), basta adicionar antes do `exec dwm`:
```sh
if [ -x "$HOME/bin/gpu-stack" ]; then
    eval "$("$HOME/bin/gpu-stack" env)"
fi
```
Em Linux com `/dev/dri/renderD*`, `gpu-stack` detecta `native` automaticamente e não interfere nos drivers DRM do sistema.
