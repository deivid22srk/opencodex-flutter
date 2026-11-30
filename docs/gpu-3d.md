# Aceleração 3D (Turnip + Zink) no OpenCodex

O objetivo desta página é responder de forma verificável: **como o Termux
consegue 3D por hardware e como o OpenCodex replica o mesmo caminho dentro do
rootfs Debian** — sem prometer nada que o dispositivo não entregue.

## Como o Termux faz

O Termux roda **nativamente** no Android, compilado contra **bionic** (a libc
do Android). Por isso ele pode usar o driver Vulkan do próprio Android/Mesa
para Adreno:

```
app ──► libGL / libEGL (Mesa)
         │
         └──► Zink  (Mesa gallium: OpenGL por cima de Vulkan)
                │
                └──► Turnip (Mesa Vulkan freedreno)
                       │
                       └── ioctl(/dev/kgsl-3d0) ──► GPU Adreno
```

- **Turnip** (`mesa-vulkan-icd-freedreno`) é o driver Vulkan open-source do
  Adreno. Ele fala direto com o kernel pelo uAPI KGSL (`/dev/kgsl-3d0`), sem
  passar pelo SurfaceFlinger, por serviços Java ou por qualquer blob da
  Qualcomm.
- **Zink** (`zink_dri.so`) é o que dá 3D a aplicações OpenGL: traduz chamadas
  GL para Vulkan, que o Turnip executa na GPU.

Verificação real neste aparelho (Adreno 660, `ro.board.platform=lahaina`):

```console
$ VK_ICD_FILENAMES=$PREFIX/share/vulkan/icd.d/freedreno_icd.aarch64.json \
    vulkaninfo --summary
GPU0:
    apiVersion    = 1.3.363
    driverVersion = 26.3.1
    vendorID      = 0x5143
    deviceName    = Turnip Adreno (TM) 660
    driverID      = DRIVER_ID_MESA_TURNIP
    driverName    = turnip Mesa driver
```

## Por que não copiar as bibliotecas do Termux

As `.so` do Termux (inclusive `libvulkan_freedreno.so` e `zink_dri.so`) são
ligadas contra **bionic**. O rootfs Debian do OpenCodex é **glibc**: carregar
um ELF bionic num processo glibc falha no carregamento. Copiar arquivos não
funciona — e qualquer solução que apenas copie arquivos estaria mentindo.

## O que o OpenCodex faz (mesmo caminho, libc diferente)

O rootfs recebe o **Mesa do Debian**, que ships exatamente os mesmos drivers:

| Pacote Debian | Fornece | Equivalente Termux |
|---|---|---|
| `mesa-vulkan-drivers` | `libvulkan_freedreno.so` (**Turnip**) | `mesa-vulkan-icd-freedreno` |
| `libgl1-mesa-dri` | `zink_dri.so` (**Zink**) + swrast | `mesa` |
| `libvulkan1` | loader Vulkan | `vulkan-loader` |
| `libglx-mesa0` / `libegl-mesa0` | GLX/EGL → Mesa | `mesa` |
| `vulkan-tools` | `vulkaninfo` (diagnóstico) | `vulkan-tools` |

O kernel não muda: `proot -b /dev` já expõe `/dev/kgsl-3d0` ao guest, então
Turnip usa o **mesmo** caminho de kernel que usa no Termux.

### Variáveis de ambiente aplicadas

Todo processo do guest — o servidor X11 **e** os comandos que o agente executa
via `codex app-server` — sobe com:

```
MESA_LOADER_DRIVER_OVERRIDE=zink
GALLIUM_DRIVER=zink
LIBGL_ALWAYS_SOFTWARE=0
VK_ICD_FILENAMES=/usr/share/vulkan/icd.d/freedreno_icd.aarch64.json
VK_DRIVER_FILES=<o mesmo>
```

Assim a IA testa gráficos com aceleração sem precisar de nenhum setup extra: o
comando `DISPLAY=:99 glxinfo` (ou um app GTK/Qt/SDL) já sai por Zink → Turnip.

## Como verificar no app

Na tela **X11 / Ambiente gráfico** existe o cartão **Aceleração 3D (GPU)**:

- **Testar GPU** roda a sonda dentro do rootfs e mostra:
  - se `/dev/kgsl-3d0` está visível;
  - o caminho do ICD do Turnip e do driver Zink;
  - o `deviceName`/`apiVersion` relatados pelo `vulkaninfo`.

Estados possíveis, sempre explícitos:

| Estado | Significado |
|---|---|
| **Aceleração 3D por hardware: Turnip (…) + Zink** | caminho completo pronto |
| **Vulkan por hardware (Turnip), mas Zink/GL ausente** | Vulkan acelera; OpenGL cai para software |
| **Sem aceleração 3D — falta: …** | lista exatamente o que falta |

## Limitações honestas

- **Rootfs precisa do Mesa do Debian.** O botão *Instalar pacotes X11* já
  inclui os pacotes de GPU (passo opcional: se o `apt-get` falhar, o X11
  continua funcionando com software rendering e o cartão mostra isso).
- **GPU precisa ser Adreno/freedreno.** Turnip só fala KGSL. Em aparelhos
  Mali/PowerVR (ex.: muitos MediaTek/Exynos) não há Turnip; o Mesa cai para
  `llvmpipe`/`swrast` e o cartão informa a ausência.
- **Sem aceleração de vídeo.** Decodificação de vídeo por hardware e CUDA/OpenCL
  não fazem parte deste caminho.
- **Chrome/Firefox** podem exigir `--disable-gpu-sandbox` ou `--no-sandbox`
  dentro do proot; a aceleração funciona, mas sandbox de processo não.
- **Não há garantia de performance de jogos.** Tudo depende do driver, do
  app e do renderizador escolhido (GL vs Vulkan).