import 'package:flutter_test/flutter_test.dart';
import 'package:opencodex/application/session_controller.dart';
import 'package:opencodex/core/codex/wire_types.dart';

/// BUG-002 regression (mirrors `ReconcileUpsertTest.kt` from the Kotlin
/// reference on branch feat/codex-desktop-ui-virtual-env): the app-server
/// echoes `userMessage` with a stable server id, while `send()` uses a local
/// `u-*` optimistic id. Without reconciliation one "ola" becomes two bubbles.
ChatEntry user(String id, String body, {String thread = 't1'}) =>
    ChatEntry(id: id, kind: ChatEntryKind.user, text: body, threadId: thread);

ChatEntry agent(String id, String body, {String thread = 't1'}) =>
    ChatEntry(id: id, kind: ChatEntryKind.agent, text: body, threadId: thread);

void main() {
  test('server echo replaces the optimistic bubble instead of duplicating', () {
    final List<ChatEntry> messages = <ChatEntry>[
      agent('a1', 'resposta anterior'),
      user('u-1700000000000', 'ola'),
    ];
    final List<ChatEntry> result = reconcileUpsert(
      messages,
      user('item_server_01', 'ola'),
    );
    expect(result, hasLength(2));
    expect(result[1].id, 'item_server_01');
    expect(result.any((ChatEntry e) => e.id.startsWith('u-')), isFalse);
  });

  test('repeated sends are reconciled one by one (FIFO)', () {
    List<ChatEntry> messages = <ChatEntry>[
      user('u-1', 'ola'),
      agent('a1', 'resposta 1'),
      user('u-2', 'ola'),
    ];
    messages = reconcileUpsert(messages, user('srv-1', 'ola'));
    expect(messages.map((ChatEntry e) => e.id).toList(), <String>[
      'srv-1',
      'a1',
      'u-2',
    ]);
    messages = reconcileUpsert(messages, user('srv-2', 'ola'));
    expect(messages.map((ChatEntry e) => e.id).toList(), <String>[
      'srv-1',
      'a1',
      'srv-2',
    ]);
  });

  test('upsert by existing id replaces without appending', () {
    final List<ChatEntry> messages = <ChatEntry>[
      user('u-1', 'ola'),
      agent('srv-a', 'parcial'),
    ];
    final List<ChatEntry> result = reconcileUpsert(
      messages,
      agent('srv-a', 'parcial + final'),
    );
    expect(result, hasLength(2));
    expect(result[1].text, 'parcial + final');
  });

  test('server message without a pending optimistic entry is appended', () {
    final List<ChatEntry> result = reconcileUpsert(
      const <ChatEntry>[],
      user('srv-1', 'importada do histórico'),
    );
    expect(result, hasLength(1));
  });

  test('echo from another thread never replaces this thread’s optimistic', () {
    final List<ChatEntry> messages = <ChatEntry>[user('u-1', 'ola')];
    final List<ChatEntry> result = reconcileUpsert(
      messages,
      user('srv-x', 'ola', thread: 't9'),
    );
    expect(result, hasLength(2));
  });

  test('trailing whitespace divergence does not duplicate a bubble', () {
    final List<ChatEntry> messages = <ChatEntry>[user('u-1', 'ola mundo')];
    final List<ChatEntry> result = reconcileUpsert(
      messages,
      user('srv-2', 'ola mundo '),
    );
    expect(result, hasLength(1));
    expect(result.single.id, 'srv-2');
  });

  test('internal whitespace divergence also normalizes', () {
    final List<ChatEntry> messages = <ChatEntry>[user('u-1', 'ola  mundo')];
    final List<ChatEntry> result = reconcileUpsert(
      messages,
      user('srv-2', 'ola mundo'),
    );
    expect(result, hasLength(1));
  });

  test('command items are never reconciled by content', () {
    final List<ChatEntry> messages = <ChatEntry>[user('u-1', 'ls')];
    final ChatEntry command = ChatEntry(
      id: 'srv-cmd',
      kind: ChatEntryKind.command,
      threadId: 't1',
      text: 'ls',
    );
    final List<ChatEntry> result = reconcileUpsert(messages, command);
    expect(result, hasLength(2));
  });

  test('copyWith(clearActiveThread: true) drops the active thread', () {
    // Regression: archiving/deleting the active thread used to pass
    // `activeThreadId: null`, which the null-coalescing copyWith ignored,
    // leaving the deleted/archived thread selected.
    const SessionState initial = SessionState(
      activeThreadId: 'th1',
      tokenUsage: TokenUsage(total: TokenBreakdown(totalTokens: 9)),
      archivedThreads: <ThreadSummary>[],
    );
    final SessionState cleared = initial.copyWith(
      clearActiveThread: true,
      clearTokenUsage: true,
    );
    expect(cleared.activeThreadId, isNull);
    expect(cleared.tokenUsage, isNull);
    // A normal copyWith still keeps the previous value.
    expect(initial.copyWith(busy: true).activeThreadId, 'th1');
  });
}
