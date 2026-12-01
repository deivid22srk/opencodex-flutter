import 'package:flutter_test/flutter_test.dart';
import 'package:opencodex/core/codex/review_target.dart';

void main() {
  group('ReviewTarget.toJson (review/start parity)', () {
    test('uncommittedChanges', () {
      const ReviewTarget t = ReviewTarget.uncommittedChanges();
      expect(t.toJson(), <String, dynamic>{'type': 'uncommittedChanges'});
      expect(t.isComplete, isTrue);
    });

    test('baseBranch carries the branch name', () {
      const ReviewTarget t = ReviewTarget.baseBranch('main');
      expect(t.toJson(), <String, dynamic>{
        'type': 'baseBranch',
        'branch': 'main',
      });
      expect(t.isComplete, isTrue);
    });

    test('commit carries the sha and optional title', () {
      const ReviewTarget a = ReviewTarget.commit('abc123');
      expect(a.toJson(), <String, dynamic>{'type': 'commit', 'sha': 'abc123'});
      const ReviewTarget b = ReviewTarget.commit('abc123', label: 'fix thing');
      expect(b.toJson()['title'], 'fix thing');
    });

    test('custom carries instructions', () {
      const ReviewTarget t = ReviewTarget.custom('revise segurança');
      expect(t.toJson(), <String, dynamic>{
        'type': 'custom',
        'instructions': 'revise segurança',
      });
    });

    test('blank target is incomplete so callers can block it', () {
      expect(const ReviewTarget.baseBranch('  ').isComplete, isFalse);
      expect(const ReviewTarget.commit('').isComplete, isFalse);
      expect(const ReviewTarget.custom('').isComplete, isFalse);
    });
  });
}
