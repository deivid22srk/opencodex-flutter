import 'package:flutter_test/flutter_test.dart';
import 'package:opencodex/core/codex/json_line_parser.dart';

void main() {
  group('JsonLineParser (port of JsonLineParser.kt)', () {
    test('handles a single complete line', () {
      final JsonLineParser parser = JsonLineParser();
      expect(parser.feed('{"id":1}\n'), <String>['{"id":1}']);
    });

    test('reassembles a document split across chunks', () {
      final JsonLineParser parser = JsonLineParser();
      expect(parser.feed('{"id":'), isEmpty);
      expect(parser.feed('1,"method":"x"}'), isEmpty);
      expect(parser.feed('\n'), <String>['{"id":1,"method":"x"}']);
    });

    test('emits several documents from one chunk', () {
      final JsonLineParser parser = JsonLineParser();
      expect(
        parser.feed('{"a":1}\n{"b":2}\n'),
        <String>['{"a":1}', '{"b":2}'],
      );
    });

    test('strips CR from CRLF', () {
      final JsonLineParser parser = JsonLineParser();
      expect(parser.feed('{"a":1}\r\n'), <String>['{"a":1}']);
    });

    test('drops oversized lines and keeps counting', () {
      final JsonLineParser parser = JsonLineParser(maxLineLength: 8);
      expect(parser.feed('abcdefghij'), isEmpty); // dropped
      expect(parser.discardedLines, 1);
      // The line right after the dropped one is consumed as empty
      // (same behavior as the original Kotlin parser).
      expect(parser.feed('{"ok":1}\n'), <String>['']);
    });

    test('flush emits the trailing fragment once', () {
      final JsonLineParser parser = JsonLineParser();
      parser.feed('{"tail":');
      expect(parser.flush(), <String>['{"tail":']);
      expect(parser.flush(), isEmpty);
    });
  });
}
