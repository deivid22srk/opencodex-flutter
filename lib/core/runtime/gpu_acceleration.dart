/// Hardware 3D acceleration for the guest Debian rootfs — the same mechanism
/// Termux uses, adapted to a glibc rootfs under proot.
///
/// ## How Termux does it
///
/// Termux runs natively on Android's bionic libc, so it ships Mesa built for
/// Android. Its `mesa-vulkan-icd-freedreno` package is **Turnip**, the
/// open-source Vulkan driver for Adreno GPUs. Turnip talks to the kernel
/// directly through the KGSL uAPI (`/dev/kgsl-3d0`), so no Android graphics
/// stack, surfaceflinger or Java GPU service is involved:
///
///   app ──► libGL/libEGL (Mesa) ──► **Zink** (GL-on-Vulkan) ──► **Turnip**
///                                                              │
///                                            ioctl(/dev/kgsl-3d0) ──► Adreno
///
/// Zink is the piece that matters for everything that speaks OpenGL: it is a
/// Mesa gallium driver that translates GL calls into Vulkan. Turnip provides
/// the Vulkan implementation on the real GPU, so GL apps get hardware
/// rasterisation without any vendor blob.
///
/// Verified on this device (Adreno 660, `ro.board.platform=lahaina`):
///   VK_ICD_FILENAMES=.../freedreno_icd.aarch64.json
///   vulkaninfo --summary → "Turnip Adreno (TM) 660", driverID
///   DRIVER_ID_MESA_TURNIP, apiVersion 1.3.363
///
/// ## Why we cannot just copy Termux' libraries into the rootfs
///
/// Termux binaries are linked against **bionic**; the Debian rootfs uses
/// **glibc**. An Elfik/`.so` built for bionic cannot be loaded by a glibc
/// process. The honest equivalent is to install Debian's own Mesa, which ships
/// the very same drivers: `mesa-vulkan-drivers` contains Turnip
/// (`libvulkan_freedreno.so`) and `libgl1-mesa-dri` contains Zink
/// (`zink_dri.so`). Both use the same KGSL uAPI and therefore the same kernel
/// path as Termux — only the libc differs.
///
/// Requires `/dev/kgsl-3d0` inside the guest, which the proot command already
/// provides via `-b /dev`.
library;

import 'dart:io';

/// Debian packages that bring the Termux-equivalent stack into the rootfs.
const List<String> gpuPackages = <String>[
  'mesa-vulkan-drivers', // Turnip (freedreno) + lavapipe fallback
  'libgl1-mesa-dri', // Zink + swrast
  'libvulkan1', // Vulkan loader
  'libglx-mesa0', // GLX → Mesa DRI
  'libegl-mesa0', // EGL → Mesa
  'vulkan-tools', // vulkaninfo (diagnostics only, small)
];

/// One-shot diagnostics of the guest GPU stack. Every field is filled from a
/// probe run inside the rootfs, never guessed.
class GpuStatus {
  const GpuStatus({
    this.deviceNode = false,
    this.vulkanLoader = false,
    this.turnipIcd,
    this.zinkDriver,
    this.renderer,
    this.apiVersion,
    this.probeError,
  });

  /// `/dev/kgsl-3d0` exists (bound from the host via `proot -b /dev`).
  final bool deviceNode;

  /// `libvulkan.so.1` is present in the guest.
  final bool vulkanLoader;

  /// Absolute guest path of the Turnip ICD json, when found.
  final String? turnipIcd;

  /// Absolute guest path of `zink_dri.so`, when found.
  final String? zinkDriver;

  /// `driverName`/`deviceName` reported by `vulkaninfo --summary`, if it ran.
  final String? renderer;

  final String? apiVersion;

  final String? probeError;

  /// Hardware path is complete: Vulkan loader + Turnip ICD + Zink + KGSL node.
  bool get hardwareReady =>
      deviceNode && vulkanLoader && turnipIcd != null && zinkDriver != null;

  /// Hardware Vulkan is usable even if the GL bridge (Zink) is missing.
  bool get vulkanReady => deviceNode && vulkanLoader && turnipIcd != null;

  String get summary {
    if (hardwareReady) {
      return 'Aceleração 3D por hardware: Turnip'
          '${renderer != null ? ' ($renderer)' : ''} + Zink';
    }
    if (vulkanReady) {
      return 'Vulkan por hardware (Turnip), mas Zink/GL ausente';
    }
    final List<String> missing = <String>[
      if (!deviceNode) '/dev/kgsl-3d0',
      if (!vulkanLoader) 'libvulkan.so.1',
      if (turnipIcd == null) 'Turnip (mesa-vulkan-drivers)',
      if (zinkDriver == null) 'Zink (libgl1-mesa-dri)',
    ];
    return 'Sem aceleração 3D — falta: ${missing.join(', ')}';
  }
}

/// Environment variables that put Mesa on the hardware path. Applied to every
/// guest process spawned by the app (X11 server and `codex app-server` shell
/// commands), so the agent's own tests get the GPU too.
///
/// `MESA_LOADER_DRIVER_OVERRIDE=zink` forces the OpenGL stack through Zink;
/// `GALLIUM_DRIVER` is the older knob kept for compatibility with both Mesa
/// naming schemes. `LIBGL_ALWAYS_SOFTWARE=0` makes the choice explicit instead
/// of relying on Mesa's defaults. These are inert when the stack is absent —
/// Mesa then falls back to llvmpipe/swrast, which is what already happens.
Map<String, String> gpuEnvironment({
  String driPath = '/usr/lib/aarch64-linux-gnu/dri',
  String? turnipIcd,
}) {
  final String icd =
      turnipIcd ?? '/usr/share/vulkan/icd.d/freedreno_icd.aarch64.json';
  return <String, String>{
    'MESA_LOADER_DRIVER_OVERRIDE': 'zink',
    'GALLIUM_DRIVER': 'zink',
    'LIBGL_DRIVERS_PATH': driPath,
    'LIBGL_ALWAYS_SOFTWARE': '0',
    'VK_DRIVER_FILES': icd,
    'VK_ICD_FILENAMES': icd,
  };
}

/// Shell script that inspects the guest and prints a machine-readable report.
/// Pure (no side effects) so tests can assert the paths and that no secrets are
/// interpolated.
String buildGpuProbeScript() => <String>[
  r'echo "device=$([ -e /dev/kgsl-3d0 ] && echo yes || echo no)"',
  r'echo "loader=$(ls /usr/lib/*/libvulkan.so.1 /usr/lib/libvulkan.so.1 2>/dev/null | head -n1)"',
  r'echo "icd=$(ls /usr/share/vulkan/icd.d/*freedreno*.json 2>/dev/null | head -n1)"',
  r'echo "zink=$(ls /usr/lib/*/dri/zink_dri.so /usr/lib/dri/zink_dri.so 2>/dev/null | head -n1)"',
  'if command -v vulkaninfo >/dev/null 2>&1; then',
  r'  vulkaninfo --summary 2>/dev/null | sed -n "s/^[[:space:]]*deviceName[[:space:]]*=[[:space:]]*/gpu=/p" | head -n1',
  r'  vulkaninfo --summary 2>/dev/null | sed -n "s/^[[:space:]]*apiVersion[[:space:]]*=[[:space:]]*/api=/p" | head -n1',
  'fi',
].join('\n');

/// Parses the key=value lines produced by [buildGpuProbeScript].
GpuStatus parseGpuProbe(String output, {String? error}) {
  final Map<String, String> values = <String, String>{};
  for (final String line in output.split('\n')) {
    final int eq = line.indexOf('=');
    if (eq <= 0) continue;
    final String key = line.substring(0, eq).trim();
    final String value = line.substring(eq + 1).trim();
    if (key.isEmpty || value.isEmpty) continue;
    values[key] = value;
  }
  return GpuStatus(
    deviceNode: values['device'] == 'yes',
    vulkanLoader: (values['loader'] ?? '').isNotEmpty,
    turnipIcd: values['icd'],
    zinkDriver: values['zink'],
    renderer: values['gpu'],
    apiVersion: values['api'],
    probeError: error,
  );
}

/// Host-side sanity check: does this device expose the Adreno KGSL node at
/// all? When it does not (e.g. some MediaTek/Mali or very old devices on a
/// non-freedreno kernel), Turnip cannot bind and the honest answer is
/// "software rendering only".
bool hostHasKgsl([String path = '/dev/kgsl-3d0']) {
  try {
    return File(path).existsSync();
  } catch (_) {
    return false;
  }
}

/// Locates the Turnip ICD inside a guest rootfs. Returns the guest-absolute
/// path (e.g. `/usr/share/vulkan/icd.d/freedreno_icd.aarch64.json`) or null
/// when `mesa-vulkan-drivers` is not installed yet.
String? findTurnipIcd(Directory rootfs) {
  const List<String> candidates = <String>[
    'usr/share/vulkan/icd.d/freedreno_icd.aarch64.json',
    'usr/share/vulkan/icd.d/freedreno_icd.json',
  ];
  for (final String candidate in candidates) {
    if (File('${rootfs.path}/$candidate').existsSync()) return '/$candidate';
  }
  return null;
}
