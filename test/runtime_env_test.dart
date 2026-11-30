/// Regression tests for the child environment: secrets stay opt-in, while the
/// GPU variables that make the agent's graphical tests reach the Adreno GPU
/// (Zink → Turnip, the Termux path) are present by default.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:opencodex/core/runtime/runtime_manager.dart';

void main() {
  test('default environment includes the Zink → Turnip path', () {
    final Map<String, String> env = defaultChildEnvironment();
    expect(env['MESA_LOADER_DRIVER_OVERRIDE'], 'zink');
    expect(env['GALLIUM_DRIVER'], 'zink');
    expect(env['VK_ICD_FILENAMES'], contains('freedreno'));
    expect(env['VK_DRIVER_FILES'], env['VK_ICD_FILENAMES']);
  });

  test('a discovered guest ICD overrides the default path', () {
    final Map<String, String> env = defaultChildEnvironment(
      turnipIcd: '/usr/share/vulkan/icd.d/freedreno_icd.json',
    );
    expect(
      env['VK_ICD_FILENAMES'],
      '/usr/share/vulkan/icd.d/freedreno_icd.json',
    );
  });

  test(
    'provider key and GitHub token are still injected only when provided',
    () {
      final Map<String, String> bare = defaultChildEnvironment();
      expect(bare.containsKey('GITHUB_TOKEN'), isFalse);
      expect(bare.containsKey('OPENCODEX_PROVIDER_KEY'), isFalse);

      final Map<String, String> full = defaultChildEnvironment(
        providerKey: 'pk-test',
        githubToken: 'gh-test',
      );
      expect(full['OPENCODEX_PROVIDER_KEY'], 'pk-test');
      expect(full['GITHUB_TOKEN'], 'gh-test');
    },
  );
}
