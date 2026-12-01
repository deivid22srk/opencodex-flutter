import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:opencodex/core/codex/codex_client.dart';
import 'package:opencodex/core/codex/process_transport.dart';
import 'package:opencodex/core/codex/wire_types.dart';

/// Minimal transport that only needs to emit lines (same shape as the fake in
/// `codex_client_test.dart`, kept local so this test file is self-contained).
class _Lines implements ProcessTransport {
  final StreamController<String> _lines = StreamController<String>.broadcast();
  final StreamController<String> _logs = StreamController<String>.broadcast();
  final StreamController<int> _exited = StreamController<int>.broadcast();
  bool running = false;

  @override
  Stream<String> get lines => _lines.stream;
  @override
  Stream<String> get logs => _logs.stream;
  @override
  Stream<int> get exited => _exited.stream;
  @override
  bool get isRunning => running;
  @override
  Future<void> start() async => running = true;
  @override
  Future<void> send(String line) async {}
  @override
  Future<void> stop() async => running = false;

  void notification(String method, Map<String, dynamic> params) {
    _lines.add(
      jsonEncode(<String, dynamic>{'method': method, 'params': params}),
    );
  }
}

void main() {
  group('TokenUsage parsing (thread/tokenUsage/updated parity)', () {
    test('parses total/last breakdown and context window', () {
      final TokenUsage usage = TokenUsage.fromJson(<String, dynamic>{
        'total': <String, dynamic>{
          'inputTokens': 1200,
          'cachedInputTokens': 800,
          'outputTokens': 300,
          'reasoningOutputTokens': 120,
          'totalTokens': 1500,
        },
        'last': <String, dynamic>{
          'inputTokens': 100,
          'cachedInputTokens': 0,
          'outputTokens': 40,
          'reasoningOutputTokens': 0,
          'totalTokens': 140,
        },
        'modelContextWindow': 258400,
      });
      expect(usage.total.totalTokens, 1500);
      expect(usage.total.cachedInputTokens, 800);
      expect(usage.total.reasoningOutputTokens, 120);
      expect(usage.last.totalTokens, 140);
      expect(usage.modelContextWindow, 258400);
      expect(usage.contextUsedFraction, closeTo(140 / 258400, 1e-9));
    });

    test('tolerates missing/partial payloads', () {
      final TokenUsage usage = TokenUsage.fromJson(const <String, dynamic>{});
      expect(usage.total.totalTokens, 0);
      expect(usage.last.totalTokens, 0);
      expect(usage.modelContextWindow, isNull);
      expect(usage.contextUsedFraction, isNull);
    });

    test('contextUsedFraction is null for a zero/negative window', () {
      final TokenUsage usage = TokenUsage.fromJson(<String, dynamic>{
        'total': <String, dynamic>{'totalTokens': 10},
        'last': <String, dynamic>{'totalTokens': 5},
        'modelContextWindow': 0,
      });
      expect(usage.contextUsedFraction, isNull);
    });

    test(
      'notification becomes a TokenUsageEvent with thread/turn ids',
      () async {
        final _Lines transport = _Lines();
        final CodexClient client = CodexClient(transport);
        await transport.start();
        await client.attach();

        final List<TokenUsageEvent> events = <TokenUsageEvent>[];
        client.events.listen((UiEvent e) {
          if (e is TokenUsageEvent) events.add(e);
        });

        transport.notification('thread/tokenUsage/updated', <String, dynamic>{
          'threadId': 'th1',
          'turnId': 'turn2',
          'tokenUsage': <String, dynamic>{
            'total': <String, dynamic>{'totalTokens': 42},
            'last': <String, dynamic>{'totalTokens': 7},
            'modelContextWindow': 1000,
          },
        });
        await Future<void>.delayed(const Duration(milliseconds: 20));

        expect(events, hasLength(1));
        expect(events.single.threadId, 'th1');
        expect(events.single.turnId, 'turn2');
        expect(events.single.usage.total.totalTokens, 42);
        expect(events.single.usage.last.totalTokens, 7);
        await client.dispose();
      },
    );
  });
}
