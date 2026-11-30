/// Chat session controller: binds [CodexClient] + [TurnStateMachine] to a
/// renderable list of [ChatEntry], with message queue (steer), approvals,
/// thread management and a one-shot compat fallback (`exec` mode).
library;

import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart' show CancelToken;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logger/logger.dart';
import 'package:uuid/uuid.dart';

import '../core/codex/codex_client.dart';
import '../core/codex/turn_state_machine.dart';
import '../core/codex/wire_types.dart';
import '../core/openai_compat/openai_agent.dart';
import '../core/runtime/runtime_config.dart';
import 'providers.dart';

final Logger _log = Logger(
  printer: PrettyPrinter(methodCount: 0, colors: false),
);

enum ChatEntryKind { user, agent, reasoning, command, fileChange, notice }

class ChatEntry {
  ChatEntry({
    required this.id,
    required this.kind,
    this.text = '',
    this.output,
    this.status,
    this.exitCode,
    this.durationMs,
    this.changes = const <FileChangeEntry>[],
    this.streaming = false,
    this.expanded = true,
  });

  final String id;
  final ChatEntryKind kind;
  String text;
  String? output;
  String? status;
  int? exitCode;
  int? durationMs;
  List<FileChangeEntry> changes;
  bool streaming;
  bool expanded;
}

class SessionState {
  const SessionState({
    this.threads = const <ThreadSummary>[],
    this.activeThreadId,
    this.entries = const <ChatEntry>[],
    this.turnActive = false,
    this.pendingApproval,
    this.lastError,
    this.busy = false,
  });

  final List<ThreadSummary> threads;
  final String? activeThreadId;
  final List<ChatEntry> entries;
  final bool turnActive;
  final ApprovalRequest? pendingApproval;
  final String? lastError;
  final bool busy;

  SessionState copyWith({
    List<ThreadSummary>? threads,
    String? activeThreadId,
    List<ChatEntry>? entries,
    bool? turnActive,
    ApprovalRequest? pendingApproval,
    bool clearApproval = false,
    String? lastError,
    bool clearError = false,
    bool? busy,
  }) {
    return SessionState(
      threads: threads ?? this.threads,
      activeThreadId: activeThreadId ?? this.activeThreadId,
      entries: entries ?? this.entries,
      turnActive: turnActive ?? this.turnActive,
      pendingApproval: clearApproval
          ? null
          : (pendingApproval ?? this.pendingApproval),
      lastError: clearError ? null : (lastError ?? this.lastError),
      busy: busy ?? this.busy,
    );
  }
}

class SessionController extends Notifier<SessionState> {
  final TurnStateMachine _machine = TurnStateMachine();
  final Uuid _uuid = const Uuid();
  final List<String> _queue = <String>[];
  StreamSubscription<UiEvent>? _sub;
  CodexClient? _client;

  @override
  SessionState build() {
    return const SessionState();
  }

  /// Ensures a connected client (starts runtime if needed). Auto-install runs
  /// inside start(); failures surface as null + lastError instead of throwing.
  Future<CodexClient?> _ensureClient() async {
    if (_client != null && _client!.connected) return _client;
    final RuntimeController runtime = ref.read(runtimeProvider.notifier);
    final CodexClient? client;
    try {
      client = await runtime.start();
    } catch (e) {
      state = state.copyWith(lastError: 'Runtime indisponível: $e');
      return null;
    }
    if (client == null) {
      state = state.copyWith(lastError: 'Runtime indisponível');
      return null;
    }
    _client = client;
    await _sub?.cancel();
    _sub = client.events.listen(_onEvent);
    return client;
  }

  // ---------- Lifecycle ----------

  Future<void> loadThreads() async {
    final CodexClient? client = await _ensureClient();
    if (client == null) return;
    try {
      final List<ThreadSummary> threads = await client.listThreads();
      state = state.copyWith(threads: threads, clearError: true);
    } catch (e) {
      state = state.copyWith(lastError: 'thread/list falhou: $e');
    }
  }

  Future<void> newThread(String cwd) async {
    final CodexClient? client = await _ensureClient();
    if (client == null) return;
    state = state.copyWith(
      busy: true,
      clearError: true,
      entries: <ChatEntry>[],
    );
    try {
      final String id = await client.newThread(cwd);
      _machine.selectThread(id);
      state = state.copyWith(
        activeThreadId: id,
        busy: false,
        turnActive: false,
      );
      await loadThreads();
    } catch (e) {
      state = state.copyWith(busy: false, lastError: 'thread/start falhou: $e');
    }
  }

  Future<void> openThread(String id) async {
    final CodexClient? client = await _ensureClient();
    if (client == null) return;
    state = state.copyWith(
      busy: true,
      clearError: true,
      entries: <ChatEntry>[],
    );
    try {
      await client.resumeThread(id);
      final List<TurnEffect> effects = _machine.selectThread(id);
      _applyEffects(effects);
      final List<ItemInfo> items = await client.loadItems(id);
      final List<ChatEntry> entries = items.map(_entryFromItem).toList();
      state = state.copyWith(
        activeThreadId: id,
        entries: entries,
        busy: false,
        turnActive: false,
      );
    } catch (e) {
      state = state.copyWith(
        busy: false,
        lastError: 'thread/resume falhou: $e',
      );
    }
  }

  Future<void> forkThread() async {
    final CodexClient? client = await _ensureClient();
    final String? id = state.activeThreadId;
    if (client == null || id == null) return;
    try {
      final String newId = await client.fork(id);
      await loadThreads();
      await openThread(newId);
    } catch (e) {
      state = state.copyWith(lastError: 'thread/fork falhou: $e');
    }
  }

  Future<void> renameThread(String name) async {
    final CodexClient? client = await _ensureClient();
    final String? id = state.activeThreadId;
    if (client == null || id == null) return;
    try {
      await client.setName(id, name);
      await loadThreads();
    } catch (e) {
      state = state.copyWith(lastError: 'thread/name/set falhou: $e');
    }
  }

  Future<void> deleteThread(String id) async {
    final CodexClient? client = await _ensureClient();
    if (client == null) return;
    try {
      await client.delete(id);
      if (state.activeThreadId == id) {
        state = state.copyWith(activeThreadId: null, entries: <ChatEntry>[]);
      }
      await loadThreads();
    } catch (e) {
      state = state.copyWith(lastError: 'thread/delete falhou: $e');
    }
  }

  // ---------- Turn flow ----------

  Future<void> send(String text) async {
    if (text.trim().isEmpty) return;
    final CodexClient? client = await _ensureClient();
    if (client == null) return;

    if (state.turnActive) {
      // Queue and steer into the active turn (turn/steer), like the original.
      _queue.add(text);
      state = state.copyWith(lastError: null);
      try {
        await client.steer(text);
      } catch (_) {
        // steer unsupported: keep queued; will be sent on turn completion
      }
      return;
    }

    if (state.activeThreadId == null) {
      await newThread(OcRuntimeConfig.workspace);
    }
    final ChatEntry userEntry = ChatEntry(
      id: _uuid.v4(),
      kind: ChatEntryKind.user,
      text: text,
    );
    state = state.copyWith(
      entries: <ChatEntry>[...state.entries, userEntry],
      turnActive: true,
      clearError: true,
    );
    _machine.arm(state.activeThreadId);
    try {
      await client.startTurn(text);
    } catch (e) {
      state = state.copyWith(
        turnActive: false,
        lastError: 'turn/start falhou: $e',
      );
    }
  }

  Future<void> compact() async {
    final CodexClient? client = await _ensureClient();
    if (client == null) return;
    try {
      await client.compact();
      _appendNotice('Compactando contexto…');
    } catch (e) {
      state = state.copyWith(lastError: 'thread/compact/start falhou: $e');
    }
  }

  Future<void> startReview() async {
    final CodexClient? client = await _ensureClient();
    if (client == null) return;
    try {
      await client.startReview();
      _appendNotice('Revisando alterações não commitadas…');
    } catch (e) {
      state = state.copyWith(lastError: 'review/start falhou: $e');
    }
  }

  Future<void> interrupt() async {
    final CodexClient? client = await _ensureClient();
    if (client == null) return;
    try {
      await client.interrupt();
    } catch (e) {
      _log.w('interrupt: $e');
    }
  }

  Future<void> answerApproval(
    int requestId,
    String decision, {
    bool forSession = false,
  }) async {
    final CodexClient? client = _client;
    if (client == null) return;
    await client.answerApproval(requestId, decision, forSession: forSession);
    state = state.copyWith(clearApproval: true);
    if (decision == 'cancel') {
      await interrupt();
    }
  }

  // ---------- Compat one-shot (`exec` equivalent) ----------

  /// Runs a single non-interactive task against a direct OpenAI-compatible
  /// endpoint, streaming into the entries list. Used when no runtime is set
  /// up yet or on desktop.
  Future<void> runOnce({
    required String baseUrl,
    required String apiKey,
    required String model,
    required String prompt,
    required Directory workspace,
  }) async {
    if (prompt.trim().isEmpty) return;
    final OpenAiCompatClient compat = OpenAiCompatClient(
      baseUrl: baseUrl,
      apiKey: apiKey,
    );
    final HostToolRegistry registry = HostToolRegistry(
      workspaceDir: workspace,
      approve: (String command, String? preview) async =>
          true, // one-shot mode asks nothing
    );
    final CancelToken cancelToken = CancelToken();
    state = state.copyWith(
      turnActive: true,
      clearError: true,
      entries: <ChatEntry>[
        ...state.entries,
        ChatEntry(id: _uuid.v4(), kind: ChatEntryKind.user, text: prompt),
      ],
    );
    try {
      final CompatAgentLoop loop = CompatAgentLoop(
        client: compat,
        tools: registry,
        model: model,
        systemPrompt: 'Você é o agente OpenCodex. Workspace: ${workspace.path}',
      );
      await for (final CompatEvent e in loop.run(
        userMessage: prompt,
        cancelToken: cancelToken,
      )) {
        if (e is CompatDeltaEvent) {
          _appendStreamingDelta(e.delta);
        } else if (e is CompatReasoningDeltaEvent) {
          _appendReasoningDelta(e.delta);
        } else if (e is CompatToolCallsEvent) {
          final CompatToolCall c = e.toolCalls.first;
          state = state.copyWith(
            entries: <ChatEntry>[
              ...state.entries,
              ChatEntry(
                id: _uuid.v4(),
                kind: ChatEntryKind.command,
                text: '${c.name} ${c.arguments}',
              ),
            ],
          );
        } else if (e is CompatDoneEvent) {
          _finishStreaming();
        }
      }
    } catch (e) {
      state = state.copyWith(turnActive: false, lastError: 'exec falhou: $e');
    } finally {
      _finishStreaming();
      state = state.copyWith(turnActive: false);
    }
  }

  // ---------- Event handling ----------

  void _onEvent(UiEvent event) {
    switch (event) {
      case ThreadStartedEvent():
        state = state.copyWith(activeThreadId: event.id);
      case TurnStartedEvent():
        if (_machine.ownsEvent(event.threadId, event.turnId)) {
          _machine.onTurnStarted(event.id, event.threadId);
          state = state.copyWith(turnActive: true);
        }
      case MessageDeltaEvent():
        if (!_machine.ownsEvent(event.threadId, event.turnId)) return;
        _applyEffects(
          _machine.onDelta(
            event.itemId,
            event.delta,
            event.threadId,
            event.turnId,
          ),
        );
      case CommandOutputEvent():
        if (!_machine.ownsEvent(event.threadId, event.turnId)) return;
        _appendCommandOutput(event.itemId, event.chunk);
      case ItemStartedEvent():
        if (!_machine.ownsEvent(event.threadId, event.turnId)) return;
        _machine.onItemStarted(event.item.id, event.threadId, event.turnId);
      case ItemCompletedEvent():
        if (!_machine.ownsEvent(event.threadId, event.turnId)) return;
        _applyEffects(
          _machine.onItemCompleted(event.item, event.threadId, event.turnId),
        );
      case TurnCompletedEvent():
        if (!_machine.ownsEvent(event.threadId, event.turnId)) return;
        _applyEffects(
          _machine.onTurnCompleted(
            event.status,
            event.message,
            event.turnId,
            event.threadId,
          ),
        );
        state = state.copyWith(turnActive: false);
        _drainQueue();
      case ApprovalEvent():
        _machine.onApprovalRequested(event.request.requestId);
        state = state.copyWith(pendingApproval: event.request);
      case LoginCompletedEvent():
        _appendNotice(
          event.success
              ? 'Login concluído'
              : 'Login falhou: ${event.error ?? 'erro'}',
        );
      case ErrorEvent():
        state = state.copyWith(lastError: event.message);
      case RuntimeExitedEvent():
        state = state.copyWith(
          turnActive: false,
          lastError: 'Runtime encerrado (${event.code})',
        );
      case AccountUpdatedEvent():
        break;
    }
  }

  void _applyEffects(List<TurnEffect> effects) {
    List<ChatEntry> entries = List<ChatEntry>.from(state.entries);
    for (final TurnEffect effect in effects) {
      switch (effect) {
        case BeginStreamEffect():
          entries = _upsertStream(entries, effect.itemId, effect.delta);
        case AppendStreamEffect():
          entries = _appendStream(entries, effect.itemId, effect.delta);
        case FinishStreamEffect():
          entries = _finishStream(entries, effect.itemId, effect.finalText);
        case DropStreamEffect():
          entries = entries
              .map(
                (ChatEntry e) =>
                    e.id == effect.itemId ? (e..streaming = false) : e,
              )
              .toList();
        case UpsertItemEffect():
          final ChatEntry newEntry = _entryFromItem(effect.item);
          entries = _upsertById(entries, newEntry);
        case EndTurnEffect():
          entries = entries
              .map((ChatEntry e) => (e..streaming = false))
              .toList();
      }
    }
    state = state.copyWith(entries: entries);
  }

  List<ChatEntry> _upsertStream(
    List<ChatEntry> entries,
    String itemId,
    String delta,
  ) {
    final int idx = entries.indexWhere((ChatEntry e) => e.id == itemId);
    if (idx >= 0) {
      final ChatEntry e = entries[idx]..text = delta;
      e.streaming = true;
      return entries;
    }
    return <ChatEntry>[
      ...entries,
      ChatEntry(
        id: itemId,
        kind: ChatEntryKind.agent,
        text: delta,
        streaming: true,
      ),
    ];
  }

  List<ChatEntry> _appendStream(
    List<ChatEntry> entries,
    String itemId,
    String delta,
  ) {
    final int idx = entries.indexWhere((ChatEntry e) => e.id == itemId);
    if (idx < 0) {
      return <ChatEntry>[
        ...entries,
        ChatEntry(
          id: itemId,
          kind: ChatEntryKind.agent,
          text: delta,
          streaming: true,
        ),
      ];
    }
    final ChatEntry e = entries[idx]..text += delta;
    e.streaming = true;
    return entries;
  }

  List<ChatEntry> _finishStream(
    List<ChatEntry> entries,
    String itemId,
    String finalText,
  ) {
    final int idx = entries.indexWhere((ChatEntry e) => e.id == itemId);
    if (idx < 0) {
      return <ChatEntry>[
        ...entries,
        ChatEntry(id: itemId, kind: ChatEntryKind.agent, text: finalText),
      ];
    }
    entries[idx]
      ..text = finalText
      ..streaming = false;
    return entries;
  }

  List<ChatEntry> _upsertById(List<ChatEntry> entries, ChatEntry entry) {
    final int idx = entries.indexWhere((ChatEntry e) => e.id == entry.id);
    if (idx >= 0) {
      entries[idx] = entry;
      return entries;
    }
    return <ChatEntry>[...entries, entry];
  }

  ChatEntry _entryFromItem(ItemInfo item) {
    final ChatEntryKind kind = switch (item.type) {
      'userMessage' => ChatEntryKind.user,
      'agentMessage' => ChatEntryKind.agent,
      'commandExecution' => ChatEntryKind.command,
      'fileChange' => ChatEntryKind.fileChange,
      _ => ChatEntryKind.notice,
    };
    final String text = switch (kind) {
      ChatEntryKind.command => item.effectiveCommand ?? '',
      ChatEntryKind.fileChange => '',
      _ => item.effectiveText,
    };
    return ChatEntry(
      id: item.id,
      kind: kind,
      text: text,
      output: item.effectiveOutput,
      status: item.effectiveStatus,
      exitCode: item.exitCode,
      durationMs: item.effectiveDurationMs,
      changes: item.effectiveChanges,
      streaming: false,
    );
  }

  void _appendNotice(String message) {
    state = state.copyWith(
      entries: <ChatEntry>[
        ...state.entries,
        ChatEntry(id: _uuid.v4(), kind: ChatEntryKind.notice, text: message),
      ],
    );
  }

  /// Public notice used by screens (slash command feedback).
  void notify(String message) => _appendNotice(message);

  /// Clears the current conversation view (local only; server thread intact).
  void clearEntries() {
    state = state.copyWith(entries: <ChatEntry>[]);
  }

  void _appendCommandOutput(String itemId, String chunk) {
    final int idx = state.entries.indexWhere((ChatEntry e) => e.id == itemId);
    if (idx < 0) return;
    final ChatEntry e = state.entries[idx];
    e.output = (e.output ?? '') + chunk;
    state = state.copyWith(entries: List<ChatEntry>.from(state.entries));
  }

  void _appendStreamingDelta(String delta) {
    final List<ChatEntry> entries = List<ChatEntry>.from(state.entries);
    if (entries.isEmpty ||
        entries.last.kind != ChatEntryKind.agent ||
        !entries.last.streaming) {
      entries.add(
        ChatEntry(
          id: _uuid.v4(),
          kind: ChatEntryKind.agent,
          text: '',
          streaming: true,
        ),
      );
    }
    entries.last.text += delta;
    state = state.copyWith(entries: entries);
  }

  void _appendReasoningDelta(String delta) {
    final List<ChatEntry> entries = List<ChatEntry>.from(state.entries);
    final int idx = entries.lastIndexWhere(
      (ChatEntry e) => e.kind == ChatEntryKind.reasoning && e.streaming,
    );
    if (idx < 0) {
      entries.add(
        ChatEntry(
          id: _uuid.v4(),
          kind: ChatEntryKind.reasoning,
          text: '',
          streaming: true,
        ),
      );
    } else {
      entries[idx].text += delta;
    }
    state = state.copyWith(entries: entries);
  }

  void _finishStreaming() {
    state = state.copyWith(
      entries: state.entries
          .map((ChatEntry e) => (e..streaming = false))
          .toList(),
    );
  }

  Future<void> _drainQueue() async {
    if (_queue.isEmpty) return;
    final String next = _queue.removeAt(0);
    await send(next);
  }
}
