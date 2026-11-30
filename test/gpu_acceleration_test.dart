/// Tests for the Termux-equivalent GPU stack: env vars, probe parsing and the
/// honest ready/not-ready reporting. All pure — no rootfs, no device needed.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:opencodex/core/runtime/gpu_acceleration.dart';

void main() {
  group('gpuEnvironment', () {
    test('selects Zink for OpenGL and the Turnip ICD for Vulkan', () {
      final Map<String, String> env = gpuEnvironment(
        turnipIcd: '/usr/share/vulkan/icd.d/freedreno_icd.aarch64.json',
      );
      expect(env['MESA_LOADER_DRIVER_OVERRIDE'], 'zink');
      expect(env['GALLIUM_DRIVER'], 'zink');
      expect(env['LIBGL_ALWAYS_SOFTWARE'], '0');
      expect(
        env['VK_ICD_FILENAMES'],
        '/usr/share/vulkan/icd.d/freedreno_icd.aarch64.json',
      );
      expect(env['VK_DRIVER_FILES'], env['VK_ICD_FILENAMES']);
    });

    test('falls back to the canonical Debian ICD path', () {
      final Map<String, String> env = gpuEnvironment();
      expect(
        env['VK_ICD_FILENAMES'],
        '/usr/share/vulkan/icd.d/freedreno_icd.aarch64.json',
      );
    });

    test('never contains secrets', () {
      final Map<String, String> env = gpuEnvironment();
      for (final String key in env.keys) {
        expect(key.toLowerCase(), isNot(contains('token')));
        expect(key.toLowerCase(), isNot(contains('key')));
      }
    });
  });

  group('probe script', () {
    test('checks the KGSL node, loader, Turnip ICD and Zink', () {
      final String script = buildGpuProbeScript();
      expect(script, contains('/dev/kgsl-3d0'));
      expect(script, contains('libvulkan.so.1'));
      expect(script, contains('freedreno'));
      expect(script, contains('zink_dri.so'));
      expect(script, contains('vulkaninfo'));
    });

    test('contains no secrets or user-provided values', () {
      final String script = buildGpuProbeScript();
      expect(script, isNot(contains('GITHUB_TOKEN')));
      expect(script, isNot(contains('OPENCODEX_PROVIDER_KEY')));
    });
  });

  group('parseGpuProbe', () {
    test('reports full hardware readiness (Turnip + Zink + node)', () {
      final GpuStatus status = parseGpuProbe(
        <String>[
          'device=yes',
          'loader=/usr/lib/aarch64-linux-gnu/libvulkan.so.1',
          'icd=/usr/share/vulkan/icd.d/freedreno_icd.aarch64.json',
          'zink=/usr/lib/aarch64-linux-gnu/dri/zink_dri.so',
          'gpu=Turnip Adreno (TM) 660',
          'api=1.3.363',
        ].join('\n'),
      );
      expect(status.hardwareReady, isTrue);
      expect(status.vulkanReady, isTrue);
      expect(status.renderer, 'Turnip Adreno (TM) 660');
      expect(status.apiVersion, '1.3.363');
      expect(status.summary, contains('Turnip'));
      expect(status.summary, contains('Adreno (TM) 660'));
    });

    test('Vulkan only (no Zink) is reported as partial', () {
      final GpuStatus status = parseGpuProbe(
        'device=yes\n'
        'loader=/usr/lib/libvulkan.so.1\n'
        'icd=/usr/share/vulkan/icd.d/freedreno_icd.json',
      );
      expect(status.hardwareReady, isFalse);
      expect(status.vulkanReady, isTrue);
      expect(status.summary, contains('Zink'));
    });

    test('missing KGSL node explains exactly what is lacking', () {
      final GpuStatus status = parseGpuProbe('device=no');
      expect(status.hardwareReady, isFalse);
      expect(status.vulkanReady, isFalse);
      expect(status.summary, contains('/dev/kgsl-3d0'));
      expect(status.summary, contains('Turnip'));
    });

    test('probe error is surfaced instead of hidden', () {
      final GpuStatus status = parseGpuProbe('', error: 'proot falhou');
      expect(status.probeError, 'proot falhou');
      expect(status.hardwareReady, isFalse);
    });
  });

  test('gpuPackages names the Debian equivalent of the Termux stack', () {
    expect(gpuPackages, contains('mesa-vulkan-drivers')); // Turnip
    expect(gpuPackages, contains('libgl1-mesa-dri')); // Zink
    expect(gpuPackages, contains('libvulkan1'));
  });

  test('findTurnipIcd locates the ICD inside a guest rootfs', () async {
    final Directory rootfs = await Directory.systemTemp.createTemp('oc-gpu');
    addTearDown(() => rootfs.delete(recursive: true));
    expect(findTurnipIcd(rootfs), isNull);

    final File icd = File(
      '${rootfs.path}/usr/share/vulkan/icd.d/freedreno_icd.aarch64.json',
    );
    await icd.create(recursive: true);
    expect(
      findTurnipIcd(rootfs),
      '/usr/share/vulkan/icd.d/freedreno_icd.aarch64.json',
    );
  });

  test('hostHasKgsl is a non-throwing existence check', () {
    expect(hostHasKgsl('/definitely/not/a/device'), isFalse);
  });
}
