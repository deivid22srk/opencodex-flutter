import 'package:flutter_test/flutter_test.dart';
import 'package:opencodex/core/codex/wire_types.dart';

void main() {
  test(
    'thread timestamps from app-server are Unix seconds, not milliseconds',
    () {
      // Real 0.172 `thread/start` reply: 1796076127 == 2026-11-30T22:02:07Z.
      final ThreadSummary t = ThreadSummary.fromJson(<String, dynamic>{
        'id': 'th1',
        'name': 'ola',
        'createdAt': 1796076127,
        'updatedAt': 1796076127,
      });
      expect(t.updatedAt, 1796076127000);
      expect(
        DateTime.fromMillisecondsSinceEpoch(t.updatedAt).toUtc().year,
        2026,
      );
    },
  );

  test('legacy millisecond timestamps are kept as-is', () {
    const int nowMs = 1796076127000;
    final ThreadSummary t = ThreadSummary.fromJson(<String, dynamic>{
      'id': 'th2',
      'createdAt': nowMs,
      'updatedAt': nowMs,
    });
    expect(t.createdAt, nowMs);
    expect(t.updatedAt, nowMs);
  });

  test('missing or invalid timestamps fall back to zero', () {
    final ThreadSummary t = ThreadSummary.fromJson(<String, dynamic>{
      'id': 'th3',
      'createdAt': 'not a number',
      'updatedAt': null,
    });
    expect(t.createdAt, 0);
    expect(t.updatedAt, 0);
  });
}
