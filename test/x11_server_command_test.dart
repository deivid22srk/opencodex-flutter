/// Tests for the guest command construction and package probing. No proot is
/// spawned: the argv/script builders are pure so secrets and wrong flags are
/// caught without an Android device.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:opencodex/core/x11/x11_server.dart';

void main() {
  late Directory tmp;
  late X11ServerController controller;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('oc-x11-test');
    controller = X11ServerController(tmp);
  });

  tearDown(() async {
    await tmp.delete(recursive: true);
  });

  test('start script launches Xvfb then x11vnc on display :99', () {
    final String script = controller.buildStartScript();
    expect(script, contains('Xvfb :99 -screen 0 1280x720x24'));
    expect(script, contains('x11vnc'));
    expect(script, contains('-rfbport 5900'));
    expect(script, contains('-display :99'));
    expect(script, contains('trap'));
    expect(script, contains('XVFB_PID'));
  });

  test('install script is explicit, non-silent and secret-free', () {
    final String script = controller.buildInstallScript();
    expect(script, contains('apt-get update'));
    expect(
      script,
      contains('apt-get install -y --no-install-recommends xvfb x11vnc'),
    );
    expect(script, isNot(contains('/dev/null')));
    expect(script, isNot(contains('-qq')));
    expect(script, isNot(contains('OPENCODEX_PROVIDER_KEY')));
    expect(script, isNot(contains('GITHUB_TOKEN')));
  });

  test('install script also brings the Termux-equivalent GPU stack', () {
    final String script = controller.buildInstallScript();
    expect(script, contains('mesa-vulkan-drivers')); // Turnip
    expect(script, contains('libgl1-mesa-dri')); // Zink
    expect(script, contains('libvulkan1'));
    // Failure of the optional GPU step must not abort the X11 install.
    expect(script, contains('AVISO'));
  });

  test('guest environment exposes the GPU path without secrets', () {
    final Map<String, String> env = controller.guestEnvironment;
    expect(env['MESA_LOADER_DRIVER_OVERRIDE'], 'zink');
    expect(env['VK_ICD_FILENAMES'], contains('freedreno'));
  });

  test('GPU probe argv only binds /dev and reads the guest', () {
    final File proot = File('${tmp.path}/proot/libproot.so');
    final Directory rootfs = Directory('${tmp.path}/rootfs');
    final List<String> command = controller.buildProbeCommand(proot, rootfs);
    expect(command, contains('/bin/sh'));
    expect(command.last, contains('/dev/kgsl-3d0'));
    expect(command.any((String a) => a.startsWith('GITHUB_TOKEN=')), isFalse);
  });

  test('proot argv uses rootfs, workspace, env -i and /bin/sh -c', () {
    final File proot = File('${tmp.path}/proot/libproot.so');
    final Directory rootfs = Directory('${tmp.path}/rootfs');
    final List<String> command = controller.buildCommand(proot, rootfs);
    expect(command.first, proot.path);
    expect(command, contains('--kill-on-exit'));
    expect(command, contains('-r'));
    expect(command[command.indexOf('-r') + 1], rootfs.path);
    expect(command[command.indexOf('-w') + 1], '/root/workspace');
    expect(command, contains('/usr/bin/env'));
    expect(command, contains('-i'));
    expect(command, contains('/bin/sh'));
    expect(command, contains('-c'));
    expect(command.last, controller.buildStartScript());
    expect(
      command.any((String arg) => arg.startsWith('GITHUB_TOKEN=')),
      isFalse,
    );
  });

  test('guest environment carries DISPLAY but no secrets', () {
    expect(controller.guestEnvironment['DISPLAY'], ':99');
    expect(controller.guestEnvironment['DEBIAN_FRONTEND'], 'noninteractive');
    expect(
      controller.guestEnvironment.keys.any(
        (String key) => key.toLowerCase().contains('token'),
      ),
      isFalse,
    );
    expect(controller.prootEnvironment['PROOT_NO_SECCOMP'], '1');
  });

  test('package probe reports missing binaries clearly', () {
    final X11Packages packages = controller.packages();
    expect(packages.isReady, isFalse);
    expect(packages.missingSummary, 'Xvfb + x11vnc');
  });

  test('package probe finds guest binaries at canonical paths', () async {
    final Directory rootfs = Directory('${tmp.path}/rootfs/usr/bin');
    await rootfs.create(recursive: true);
    await File('${rootfs.path}/Xvfb').create();
    await File('${rootfs.path}/x11vnc').create();
    final X11Packages packages = controller.packages();
    expect(packages.xvfb, '/usr/bin/Xvfb');
    expect(packages.vnc, '/usr/bin/x11vnc');
    expect(packages.isReady, isTrue);
    expect(packages.missingSummary, '');
    // GPU is optional: X11 readiness must not depend on it.
    expect(packages.gpuReady, isFalse);
  });

  test('package probe detects the Turnip ICD when Mesa is installed', () async {
    final File icd = File(
      '${tmp.path}/rootfs/usr/share/vulkan/icd.d/freedreno_icd.aarch64.json',
    );
    await icd.create(recursive: true);
    final X11Packages packages = controller.packages();
    expect(
      packages.turnipIcd,
      '/usr/share/vulkan/icd.d/freedreno_icd.aarch64.json',
    );
    expect(packages.gpuReady, isTrue);
  });
}
