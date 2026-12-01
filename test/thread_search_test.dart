import 'package:flutter_test/flutter_test.dart';
import 'package:opencodex/core/codex/wire_types.dart';

void main() {
  group('extractSearchHits (thread/search)', () {
    test('parses thread + snippet, minutes-normalized timestamps', () {
      final List<ThreadSearchHit> hits = extractSearchHits(<String, dynamic>{
        'data': <dynamic>[
          <String, dynamic>{
            'snippet': '…a busca full text…',
            'thread': <String, dynamic>{
              'id': 'th1',
              'name': 'Busca',
              'createdAt': 1796076127,
              'updatedAt': 1796076127,
            },
          },
        ],
      });
      expect(hits, hasLength(1));
      expect(hits.single.thread.id, 'th1');
      expect(hits.single.thread.title, 'Busca');
      expect(hits.single.snippet, contains('full text'));
      expect(hits.single.thread.updatedAt, 1796076127000);
    });

    test('skips entries without a thread id', () {
      final List<ThreadSearchHit> hits = extractSearchHits(<String, dynamic>{
        'data': <dynamic>[
          <String, dynamic>{'snippet': 'x', 'thread': <String, dynamic>{}},
          <String, dynamic>{'snippet': 'y'},
        ],
      });
      expect(hits, isEmpty);
    });

    test('tolerates a missing data array', () {
      expect(extractSearchHits(const <String, dynamic>{}), isEmpty);
    });
  });
}
