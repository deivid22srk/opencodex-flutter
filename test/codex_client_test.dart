import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:opencodex/core/codex/codex_client.dart';
import 'package:opencodex/core/codex/process_transport.dart';
import 'package:opencodex/core/codex/wire_types.dart';

/// In-memory fake of the app-server child: records requests and lets tests
/// push JSONL replies into the stdout stream.
class FakeTransport implements ProcessTransport {
  final StreamController<String> _lines = StreamController<String>.broadcast();
  final StreamController<String> _logs = StreamController<String>.broadcast();
  final StreamController<int> _exited = StreamController<int>.broadcast();
  final List<Map<String, dynamic>> sent = <Map<String, dynamic>>[];
  bool started = false;

  /// Last exit summary pushed by tests (see [exit]).
  @override
  String? exitSummary;

  @override
  Stream<String> get lines => _lines.stream;
  @override
  Stream<String> get logs => _logs.stream;
  @override
  Stream<int> get exited => _exited.stream;
  @override
  bool get isRunning => started;

  /// Simulates the child dying, completing pending calls with the summary.
  void exit(int code, {String? summary}) {
    exitSummary = summary;
    started = false;
    _exited.add(code);
  }

  @override
  Future<void> start() async {
    started = true;
  }

  @override
  Future<void> send(String line) async {
    sent.add(jsonDecode(line) as Map<String, dynamic>);
  }

  @override
  Future<void> stop() async {
    started = false;
  }

  void reply(String json) => _lines.add(json);

  void replyTo(Map<String, dynamic> request, Object? result) {
    reply(jsonEncode(<String, dynamic>{'id': request['id'], 'result': result}));
  }

  void serverRequest(int id, String method, Map<String, dynamic> params) {
    reply(
      jsonEncode(<String, dynamic>{
        'id': id,
        'method': method,
        'params': params,
      }),
    );
  }

  void notification(String method, Map<String, dynamic> params) {
    reply(jsonEncode(<String, dynamic>{'method': method, 'params': params}));
  }

  Map<String, dynamic>? lastRequest(String method) {
    for (final Map<String, dynamic> m in sent.reversed) {
      if (m['method'] == method) return m;
    }
    return null;
  }
}

void main() {
  test(
    'connect performs initialize handshake then notifies initialized',
    () async {
      final FakeTransport transport = FakeTransport();
      final CodexClient client = CodexClient(transport);

      final Future<void> connecting = client.connect();
      await Future<void>.delayed(const Duration(milliseconds: 30));
      final Map<String, dynamic>? init = transport.lastRequest('initialize');
      expect(init, isNotNull);
      expect(
        (init!['params'] as Map<String, dynamic>)['clientInfo'],
        isNotNull,
      );
      transport.replyTo(init, <String, dynamic>{'userAgent': 'codex'});

      await connecting;
      expect(client.connected, isTrue);
      expect(transport.lastRequest('initialized'), isNotNull);
      await client.dispose();
    },
  );

  test(
    'config/read always sends a params member (0.172 rejects a missing one)',
    () async {
      final FakeTransport transport = FakeTransport();
      final CodexClient client = CodexClient(transport);
      await client.connectAndRun(transport);

      final Future<Map<String, dynamic>> reading = client.configRead();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      final Map<String, dynamic>? request = transport.lastRequest(
        'config/read',
      );
      expect(request, isNotNull);
      final Map<String, dynamic> req = request!;
      expect(req, containsPair('params', isA<Map<String, dynamic>>()));
      expect(req['params'], isEmpty);
      transport.replyTo(req, <String, dynamic>{
        'config': <String, dynamic>{'model': 'gpt-5-codex'},
      });
      expect((await reading)['model'], 'gpt-5-codex');
      await client.dispose();
    },
  );

  test('startTurn captures the turn id and streams events', () async {
    final FakeTransport transport = FakeTransport();
    final CodexClient client = CodexClient(transport);
    await client.connectAndRun(transport);
    client.threadId = 'th1';

    final List<UiEvent> events = <UiEvent>[];
    client.events.listen(events.add);

    final Future<String> turnFuture = client.startTurn('ola');
    await Future<void>.delayed(const Duration(milliseconds: 30));
    final Map<String, dynamic>? req = transport.lastRequest('turn/start');
    expect(req, isNotNull);
    transport.replyTo(req!, <String, dynamic>{
      'turn': <String, dynamic>{'id': 'turn9'},
    });
    transport.notification('turn/started', <String, dynamic>{
      'turn': <String, dynamic>{'id': 'turn9'},
      'threadId': 'th1',
    });
    transport.notification('item/agentMessage/delta', <String, dynamic>{
      'itemId': 'i1',
      'delta': 'Ola',
      'threadId': 'th1',
      'turnId': 'turn9',
    });
    transport.notification('turn/completed', <String, dynamic>{
      'turn': <String, dynamic>{'id': 'turn9', 'status': 'completed'},
      'threadId': 'th1',
    });

    expect(await turnFuture, 'turn9');
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(events.any((UiEvent e) => e is TurnStartedEvent), isTrue);
    expect(
      events
          .whereType<MessageDeltaEvent>()
          .map((MessageDeltaEvent e) => e.delta)
          .join(),
      'Ola',
    );
    expect(events.whereType<TurnCompletedEvent>().single.status, 'completed');
    await client.dispose();
  });

  test(
    'approval request surfaces as event and answer sends the decision',
    () async {
      final FakeTransport transport = FakeTransport();
      final CodexClient client = CodexClient(transport);
      await client.connectAndRun(transport);

      final List<ApprovalEvent> approvals = <ApprovalEvent>[];
      client.events.listen((UiEvent e) {
        if (e is ApprovalEvent) approvals.add(e);
      });

      transport.serverRequest(7, 'execCommandApproval', <String, dynamic>{
        'command': 'rm -rf /tmp/x',
        'reason': 'perigoso',
        'threadId': 'th1',
      });
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(approvals, hasLength(1));
      expect(approvals.single.request.command, 'rm -rf /tmp/x');
      expect(approvals.single.request.titleKind, ApprovalTitleKind.command);

      await client.answerApproval(7, 'accept');
      await Future<void>.delayed(const Duration(milliseconds: 30));
      final Map<String, dynamic>? answer = transport.sent
          .where(
            (Map<String, dynamic> m) =>
                m.containsKey('id') && m['id'] == 7 && m.containsKey('result'),
          )
          .firstOrNull;
      expect(answer, isNotNull);
      expect(
        (answer!['result'] as Map<String, dynamic>)['decision'],
        'approved',
      );
      await client.dispose();
    },
  );

  runExitSummaryTests();
}

extension CodexClientTestHooks on CodexClient {
  /// Bridges the fake transport into the real line handler for tests that do
  /// not go through [ProotTransport].
  Future<void> connectAndRun(FakeTransport transport) async {
    await transport.start();
    await attach();
  }
}

/// Regression: when the runtime dies while a call is in flight, the pending
/// call must fail with the transport's exit summary (stderr tail), not the
/// opaque "runtime exited" — that summary is what tells the user (and the
/// developer) WHY the process died, e.g. proot's temp-directory error.
void runExitSummaryTests() {
  test(
    'pending calls fail with the transport exit summary (not bare message)',
    () async {
      final FakeTransport transport = FakeTransport();
      final CodexClient client = CodexClient(transport);
      await client.connectAndRun(transport);

      final Future<Object?> failing = client.call(
        'account/login/start',
        <String, dynamic>{'type': 'chatgptDeviceCode'},
      );
      await Future<void>.delayed(const Duration(milliseconds: 10));
      transport.exit(
        1,
        summary: "código 1 — proot: can't create temporary directory",
      );

      await expectLater(
        failing,
        throwsA(
          isA<StateError>().having(
            (StateError e) => e.message,
            'message',
            contains("can't create temporary directory"),
          ),
        ),
      );
      await client.dispose();
    },
  );

  test('without an exit summary the failure keeps the plain message', () async {
    final FakeTransport transport = FakeTransport();
    final CodexClient client = CodexClient(transport);
    await client.connectAndRun(transport);

    final Future<Object?> failing = client.call('thread/list');
    await Future<void>.delayed(const Duration(milliseconds: 10));
    transport.exit(137);

    await expectLater(
      failing,
      throwsA(
        isA<StateError>().having(
          (StateError e) => e.message,
          'message',
          'runtime exited',
        ),
      ),
    );
    await client.dispose();
  });
}
