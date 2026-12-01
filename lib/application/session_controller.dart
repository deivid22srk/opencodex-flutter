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
import '../core/codex/review_target.dart';
import '../core/codex/turn_state_machine.dart';
import '../core/codex/wire_types.dart';
import '../core/config/app_settings.dart';
import '../core/openai_compat/openai_agent.dart';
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
    this.threadId,
    this.output,
    this.status,
    this.exitCode,
    this.durationMs,
    this.changes = const <FileChangeEntry>[],
    this.images = const <String>[],
    this.streaming = false,
    this.expanded = true,
  });

  final String id;
  final ChatEntryKind kind;
  String text;

  /// Thread the entry belongs to. The app-server echoes userMessage items on
  /// the event's thread (BUG-002 reconciliation needs this to match the local
  /// optimistic bubble against the server echo).
  final String? threadId;
  String? output;
  String? status;
  int? exitCode;
  int? durationMs;
  List<FileChangeEntry> changes;
  bool streaming;
  bool expanded;

  /// Guest paths (`/root/workspace/...`) of images attached to this user
  /// message, rendered as thumbnails in the bubble.
  List<String> images;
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
    this.tokenUsage,
    this.archivedThreads = const <ThreadSummary>[],
  });

  final List<ThreadSummary> threads;
  final String? activeThreadId;
  final List<ChatEntry> entries;
  final bool turnActive;
  final ApprovalRequest? pendingApproval;
  final String? lastError;
  final bool busy;

  /// Archived threads (CLI `codex unarchive`), loaded on demand.
  final List<ThreadSummary> archivedThreads;

  /// Latest cumulative token accounting for the active thread (nil until the
  /// app-server emits `thread/tokenUsage/updated`).
  final TokenUsage? tokenUsage;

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
    TokenUsage? tokenUsage,
    bool clearTokenUsage = false,
    List<ThreadSummary>? archivedThreads,
    bool clearActiveThread = false,
  }) {
    return SessionState(
      threads: threads ?? this.threads,
      activeThreadId: clearActiveThread
          ? null
          : (activeThreadId ?? this.activeThreadId),
      entries: entries ?? this.entries,
      turnActive: turnActive ?? this.turnActive,
      pendingApproval: clearApproval
          ? null
          : (pendingApproval ?? this.pendingApproval),
      lastError: clearError ? null : (lastError ?? this.lastError),
      busy: busy ?? this.busy,
      tokenUsage: clearTokenUsage ? null : (tokenUsage ?? this.tokenUsage),
      archivedThreads: archivedThreads ?? this.archivedThreads,
    );
  }
}

/// BUG-002 (paridade com `reconcileUpsert` do projeto de referência): o
/// app-server faz ECO do `userMessage` em `item/started` + `item/completed`
/// com um ID estável do servidor, enquanto o envio otimista usa `u-*` local.
/// Sem reconciliação viram DUAS bolhas para um único envio ("ola" → "ola",
/// "ola"), exatamente o sintoma reportado. A reconciliação acontece no estado,
/// não na renderização, e é uma função pura para poder ser testada sem Flutter.
List<ChatEntry> reconcileUpsert(List<ChatEntry> entries, ChatEntry rendered) {
  final int byId = entries.indexWhere((ChatEntry e) => e.id == rendered.id);
  if (byId >= 0) {
    final List<ChatEntry> next = List<ChatEntry>.from(entries);
    next[byId] = rendered;
    return next;
  }
  final String? optimistic = findOptimisticMatch(entries, rendered);
  if (optimistic != null) {
    final int idx = entries.indexWhere((ChatEntry e) => e.id == optimistic);
    if (idx >= 0) {
      final List<ChatEntry> next = List<ChatEntry>.from(entries);
      next[idx] = rendered;
      return next;
    }
  }
  return <ChatEntry>[...entries, rendered];
}

/// First pending optimistic bubble matching a server user-message echo (FIFO),
/// compared by normalized body inside the SAME thread. Commands/agent items are
/// never matched by content.
String? findOptimisticMatch(List<ChatEntry> entries, ChatEntry rendered) {
  if (rendered.kind != ChatEntryKind.user) return null;
  for (final ChatEntry e in entries) {
    if (e.id.startsWith('u-') &&
        e.kind == ChatEntryKind.user &&
        e.threadId == rendered.threadId &&
        normalizeForMatch(e.text) == normalizeForMatch(rendered.text)) {
      return e.id;
    }
  }
  return null;
}

/// Whitespace-tolerant match: trim + collapse internal whitespace, because the
/// echo may preserve spaces that [send] trimmed.
String normalizeForMatch(String text) =>
    text.trim().replaceAll(RegExp(r'\s+'), ' ');

/// Extracts the model/effort/approval/sandbox fields from a `config/read`
/// payload, ignoring missing or non-string values. Pure (no Flutter), so the
/// mapping rules are unit tested; the controller applies the result.
class ConfigSync {
  const ConfigSync({
    this.model,
    this.effort,
    this.approvalPolicy,
    this.sandboxMode,
  });

  factory ConfigSync.fromConfig(Map<String, dynamic> config) {
    String? str(String key) {
      final Object? raw = config[key];
      if (raw is String && raw.trim().isNotEmpty) return raw.trim();
      return null;
    }

    return ConfigSync(
      model: str('model'),
      effort: str('model_reasoning_effort'),
      approvalPolicy: str('approval_policy'),
      sandboxMode: str('sandbox_mode'),
    );
  }

  final String? model;
  final String? effort;
  final String? approvalPolicy;
  final String? sandboxMode;

  bool get isEmpty =>
      model == null &&
      effort == null &&
      approvalPolicy == null &&
      sandboxMode == null;
}

class SessionController extends Notifier<SessionState> {
  final TurnStateMachine _machine = TurnStateMachine();
  final Uuid _uuid = const Uuid();
  final List<_PendingMessage> _queue = <_PendingMessage>[];

  /// Optimistic user entries awaiting the server echo (id → raw body).
  final Map<String, String> _pendingOptimistic = <String, String>{};
  StreamSubscription<UiEvent>? _sub;
  CodexClient? _client;

  /// Whether the server config has already been merged into local settings.
  bool _configSynced = false;

  /// Active workspace (guest path) new threads start in. Defaults to the
  /// app-server root; a project can switch it to a subdirectory (CLI `-C`).
  String workspace = CodexClient.workspaceRoot;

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
    // Mark busy only when there is nothing to show yet, so the Home shows the
    // skeleton on first load and a refresh doesn't blank an existing list.
    final bool showSkeleton = state.threads.isEmpty;
    if (showSkeleton) state = state.copyWith(busy: true);
    final CodexClient? client = await _ensureClient();
    if (client == null) {
      if (showSkeleton) state = state.copyWith(busy: false);
      return;
    }
    try {
      final List<ThreadSummary> threads = await client.listThreads();
      state = state.copyWith(threads: threads, clearError: true);
      // Pull the server's config once per app session so the UI matches the
      // real config.toml (model/effort/approval/sandbox).
      if (!_configSynced) {
        _configSynced = true;
        await syncConfigFromServer();
      }
    } catch (e) {
      state = state.copyWith(lastError: 'thread/list falhou: $e');
    } finally {
      if (showSkeleton) state = state.copyWith(busy: false);
    }
  }

  /// Pulls `config/read` once after connecting and applies the server's
  /// model/effort/approval/sandbox to the local settings, so the UI reflects
  /// the actual `config.toml` instead of hard-coded defaults (CLI parity).
  Future<void> syncConfigFromServer() async {
    final CodexClient? client = await _ensureClient();
    if (client == null) return;
    try {
      final Map<String, dynamic> config = await client.configRead();
      final ConfigSync sync = ConfigSync.fromConfig(config);
      if (sync.isEmpty) return;
      // Clone before mutating (same contract as settings/chat): assigning
      // the live instance back never notifies listeners nor triggers the
      // app-level persistence listener.
      final AppSettings next = ref.read(settingsProvider).copy();
      if (sync.model != null) next.defaultModel = sync.model!;
      if (sync.effort != null) next.reasoningEffort = sync.effort!;
      if (sync.approvalPolicy != null) {
        next.approvalPolicy = sync.approvalPolicy!;
      }
      if (sync.sandboxMode != null) next.sandboxMode = sync.sandboxMode!;
      ref.read(settingsProvider.notifier).state = next;
    } catch (e) {
      // config/read can fail before login; never block the UI for it.
      _log.d('config/read sync skipped: $e');
    }
  }

  Future<void> newThread(String cwd) async {
    final CodexClient? client = await _ensureClient();
    if (client == null) return;
    _pendingOptimistic.clear();
    state = state.copyWith(
      busy: true,
      clearError: true,
      clearTokenUsage: true,
      entries: <ChatEntry>[],
    );
    try {
      final AppSettings settings = ref.read(settingsProvider);
      final String id = await client.newThread(
        cwd,
        model: settings.defaultModel,
        approvalPolicy: settings.approvalPolicy,
        sandbox: settings.sandboxMode,
      );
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
    _pendingOptimistic.clear();
    state = state.copyWith(
      busy: true,
      clearError: true,
      clearTokenUsage: true,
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
        _pendingOptimistic.clear();
        state = state.copyWith(clearActiveThread: true, entries: <ChatEntry>[]);
      }
      await loadThreads();
    } catch (e) {
      state = state.copyWith(lastError: 'thread/delete falhou: $e');
    }
  }

  /// Archives a thread (CLI `codex archive`) so it leaves the recent list.
  Future<void> archiveThread(String id) async {
    final CodexClient? client = await _ensureClient();
    if (client == null) return;
    try {
      await client.archive(id);
      if (state.activeThreadId == id) {
        _pendingOptimistic.clear();
        state = state.copyWith(clearActiveThread: true, entries: <ChatEntry>[]);
      }
      await loadThreads();
    } catch (e) {
      state = state.copyWith(lastError: 'thread/archive falhou: $e');
    }
  }

  /// Restores an archived thread (CLI `codex unarchive`).
  Future<void> unarchiveThread(String id) async {
    final CodexClient? client = await _ensureClient();
    if (client == null) return;
    try {
      await client.unarchive(id);
      await loadArchivedThreads();
      await loadThreads();
    } catch (e) {
      state = state.copyWith(lastError: 'thread/unarchive falhou: $e');
    }
  }

  Future<void> loadArchivedThreads() async {
    final CodexClient? client = await _ensureClient();
    if (client == null) return;
    try {
      final List<ThreadSummary> archived = await client.listArchivedThreads();
      state = state.copyWith(archivedThreads: archived, clearError: true);
    } catch (e) {
      state = state.copyWith(lastError: 'thread/list (arquivadas) falhou: $e');
    }
  }

  /// Server-side full-text search (`thread/search`), with snippets. Falls
  /// back to the local title filter on the Home when it returns nothing.
  Future<List<ThreadSearchHit>> searchThreads(String term) async {
    final CodexClient? client = await _ensureClient();
    if (client == null) return const <ThreadSearchHit>[];
    return client.searchThreads(term);
  }

  /// Lists project subdirectories inside the workspace (for the switcher).
  Future<List<String>> listProjects() async {
    final CodexClient? client = await _ensureClient();
    if (client == null) return const <String>[];
    return client.listDirectories(CodexClient.workspaceRoot);
  }

  /// Creates `/root/workspace/<name>` and makes it the active workspace.
  Future<String?> newProject(String name) async {
    final CodexClient? client = await _ensureClient();
    if (client == null) return null;
    try {
      final String path = await client.createProjectDir(name);
      workspace = path;
      return path;
    } catch (e) {
      state = state.copyWith(lastError: 'fs/createDirectory falhou: $e');
      return null;
    }
  }

  /// Switches the active workspace; the next new thread starts there.
  void selectWorkspace(String path) {
    workspace = path;
  }

  // ---------- Turn flow ----------

  Future<void> send(
    String text, {
    List<String> imagePaths = const <String>[],
  }) async {
    if (text.trim().isEmpty && imagePaths.isEmpty) return;
    final CodexClient? client = await _ensureClient();
    if (client == null) return;

    if (state.turnActive) {
      // Queue and steer into the active turn (turn/steer), like the original.
      _queue.add(_PendingMessage(text, imagePaths));
      state = state.copyWith(lastError: null);
      try {
        await client.steer(text, imagePaths: imagePaths);
      } catch (_) {
        // steer unsupported: keep queued; will be sent on turn completion
      }
      return;
    }

    if (state.activeThreadId == null) {
      await newThread(workspace);
    }
    // BUG-002: optimistic id uses the `u-` prefix so the server echo can be
    // reconciled against it by body + thread instead of creating a 2nd bubble.
    final String optimisticId = 'u-${_uuid.v4()}';
    final ChatEntry userEntry = ChatEntry(
      id: optimisticId,
      kind: ChatEntryKind.user,
      text: text.trim(),
      threadId: state.activeThreadId,
      images: imagePaths,
    );
    _pendingOptimistic[optimisticId] = text.trim();
    state = state.copyWith(
      entries: <ChatEntry>[...state.entries, userEntry],
      turnActive: true,
      clearError: true,
    );
    _machine.arm(state.activeThreadId);
    try {
      await client.startTurn(text, imagePaths: imagePaths);
    } catch (e) {
      // Failed send must not leave an orphan optimistic bubble: the user
      // should be able to retry without seeing a message that was never sent.
      _pendingOptimistic.remove(optimisticId);
      state = state.copyWith(
        entries: state.entries
            .where((ChatEntry e) => e.id != optimisticId)
            .toList(),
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

  Future<void> startReview([
    ReviewTarget target = const ReviewTarget.uncommittedChanges(),
  ]) async {
    final CodexClient? client = await _ensureClient();
    if (client == null) return;
    try {
      await client.startReview(target);
      _appendNotice(switch (target.kind) {
        ReviewTargetKind.uncommittedChanges =>
          'Revisando alterações não commitadas...',
        ReviewTargetKind.baseBranch => 'Revisando contra ${target.value}...',
        ReviewTargetKind.commit => 'Revisando commit ${target.value}...',
        ReviewTargetKind.custom => 'Revisando: ${target.value}',
      });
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
      case TokenUsageEvent():
        if (_machine.ownsEvent(event.threadId, event.turnId) ||
            event.threadId == state.activeThreadId) {
          state = state.copyWith(tokenUsage: event.usage);
        }
      case RuntimeExitedEvent():
        _pendingOptimistic.clear();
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
          final ChatEntry newEntry = _entryFromItem(
            effect.item,
            threadId: effect.threadId,
          );
          // The app-server echoes userMessage with a stable server id; consume
          // the matching optimistic entry (FIFO) so it is never restored.
          final String? optimistic = findOptimisticMatch(entries, newEntry);
          entries = reconcileUpsert(entries, newEntry);
          if (optimistic != null) _pendingOptimistic.remove(optimistic);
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

  ChatEntry _entryFromItem(ItemInfo item, {String? threadId}) {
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
      threadId: threadId,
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
    _pendingOptimistic.clear();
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
    final _PendingMessage next = _queue.removeAt(0);
    await send(next.text, imagePaths: next.imagePaths);
  }
}

/// A message waiting for the active turn to finish (drained in FIFO order).
class _PendingMessage {
  const _PendingMessage(this.text, this.imagePaths);
  final String text;
  final List<String> imagePaths;
}
