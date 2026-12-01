import 'package:flutter_test/flutter_test.dart';
import 'package:opencodex/core/codex/codex_client.dart';

void main() {
  group('CodexClient.projectPath (workspace subdirs)', () {
    test('slugifies spaces and unsafe characters', () {
      expect(CodexClient.projectPath('meu app'), '/root/workspace/meu-app');
      expect(CodexClient.projectPath('Bom_dia'), '/root/workspace/Bom_dia');
    });

    test('never allows path traversal', () {
      final String p = CodexClient.projectPath('app/../../etc');
      expect(p.startsWith('/root/workspace/'), isTrue);
      expect(p.contains('..'), isFalse);
      expect(p, '/root/workspace/app-etc');
    });

    test('blank name falls back to "projeto"', () {
      expect(CodexClient.projectPath('   '), '/root/workspace/projeto');
    });

    test('strips leading/trailing dashes', () {
      expect(CodexClient.projectPath('---x---'), '/root/workspace/x');
    });
  });
}
