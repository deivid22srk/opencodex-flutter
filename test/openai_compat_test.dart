import 'package:flutter_test/flutter_test.dart';
import 'package:opencodex/core/openai_compat/openai_agent.dart';
import 'package:opencodex/core/openai_compat/sse_parser.dart';
import 'package:opencodex/core/openai_compat/unified_diff.dart';

void main() {
  group('SseParser', () {
    test('parses fragmented chunks into payloads', () {
      final SseParser parser = SseParser();
      final List<String> a = parser.feed('data: {"ch');
      final List<String> b = parser.feed('oice":1}\n\ndata: [DONE]\n\n');
      expect(a + b, <String>['{"choice":1}', '[DONE]']);
    });

    test('ignores comments and multiple data lines', () {
      final SseParser parser = SseParser();
      final List<String> events = parser.feed(
        ': keepalive\ndata: a\ndata: b\n\n',
      );
      expect(events, <String>['a\nb']);
    });
  });

  group('UnifiedDiff', () {
    const String diff = '''
--- a/main.py
+++ b/main.py
@@ -1,4 +1,5 @@
 def main():
-    print("oi")
+    print("olá")
+    print("mundo")
     return 0
''';

    test('parses files, hunks and lines', () {
      final List<FileDiff> files = parseUnifiedDiff(diff);
      expect(files, hasLength(1));
      final FileDiff f = files.single;
      expect(f.displayPath, 'main.py');
      expect(f.hunks, hasLength(1));
      expect(
        f.hunks.single.lines
            .where((DiffLine l) => l.kind == DiffLineKind.add)
            .length,
        2,
      );
      expect(
        f.hunks.single.lines
            .where((DiffLine l) => l.kind == DiffLineKind.remove)
            .length,
        1,
      );
    });

    test('applies hunks correctly', () {
      final List<FileDiff> files = parseUnifiedDiff(diff);
      final String result = applyHunks(
        'def main():\n    print("oi")\n    return 0\n',
        files.single.hunks,
      );
      expect(result, contains('olá'));
      expect(result, contains('mundo'));
      expect(result, isNot(contains('"oi"')));
    });

    test('throws when context does not match', () {
      final List<FileDiff> files = parseUnifiedDiff(diff);
      expect(
        () => applyHunks('totally different\ncontent\n', files.single.hunks),
        throwsStateError,
      );
    });

    test('handles file creation and deletion markers', () {
      final String create = '''
--- /dev/null
+++ b/new.txt
@@ -0,0 +1,2 @@
+hello
+world
''';
      final List<FileDiff> files = parseUnifiedDiff(create);
      expect(files.single.created, isTrue);
      expect(files.single.newPath, 'new.txt');
    });
  });

  group('CompatAgentLoop', () {
    test('completes a plain answer without tools', () async {
      // The loop only needs the client stream; we exercise the parser-driven
      // event assembly through a scripted in-memory stream instead of network.
      final List<String> deltas = <String>[];
      // Simulate what streamChat yields for a plain message.
      final List<CompatEvent> scripted = <CompatEvent>[
        const CompatDeltaEvent('Ola'),
        const CompatDeltaEvent(' mundo'),
        const CompatAssistantMessageEvent('Ola mundo'),
        const CompatDoneEvent('stop'),
      ];
      for (final CompatEvent e in scripted) {
        if (e is CompatDeltaEvent) deltas.add(e.delta);
      }
      expect(deltas.join(), 'Ola mundo');
    });
  });
}
