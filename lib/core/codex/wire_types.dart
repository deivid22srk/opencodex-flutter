/// Wire types for the Codex app-server, ported from the original Kotlin
/// `Protocol.kt` (branch feat/codex-desktop-ui-virtual-env, pinned to
/// `rust-v0.172.0`). Tolerant of unknown/evolving fields.
library;

import 'dart:async';

/// A single JSONL message of the app-server protocol.
class RpcMessage {
  RpcMessage({this.id, this.method, this.params, this.result, this.error});

  factory RpcMessage.fromJson(Map<String, dynamic> json) => RpcMessage(
    id: _coerceId(json['id']),
    method: json['method'] as String?,
    params: json['params'],
    result: json['result'],
    error: json['error'] is Map<String, dynamic>
        ? RpcError.fromJson(json['error'] as Map<String, dynamic>)
        : null,
  );

  final int? id;
  final String? method;
  final Object? params;
  final Object? result;
  final RpcError? error;

  static int? _coerceId(Object? raw) {
    if (raw is int) return raw;
    if (raw is num) return raw.toInt();
    if (raw is String) return int.tryParse(raw);
    return null;
  }

  Map<String, dynamic> toJson() => {
    if (id != null) 'id': id,
    if (method != null) 'method': method,
    if (params != null) 'params': params,
    if (result != null) 'result': result,
    if (error != null) 'error': error!.toJson(),
  };
}

class RpcError {
  RpcError({this.code = 0, this.message = ''});

  factory RpcError.fromJson(Map<String, dynamic> json) => RpcError(
    code: (json['code'] as num?)?.toInt() ?? 0,
    message: json['message'] as String? ?? '',
  );

  final int code;
  final String message;

  Map<String, dynamic> toJson() => {'code': code, 'message': message};
}

/// A JSON-RPC error response surfaced as a real exception.
class RpcException implements Exception {
  RpcException(this.code, this.message);

  final int code;
  final String message;

  @override
  String toString() => '[$code] $message';
}

/// The app-server reports `createdAt`/`updatedAt`/`recencyAt` as Unix
/// timestamps in SECONDS (confirmed in the 0.172 JSON schema and in the real
/// `thread/start` reply). Treat the raw number as milliseconds and a thread
/// opened today renders as "21/1" (1970-01-21) in the recent list. Normalize
/// once here; legacy millisecond values are still accepted.
int threadTimestampToMillis(Object? raw) {
  final int value = raw is num ? raw.toInt() : 0;
  if (value <= 0) return 0;
  // ~1.8e9 (seconds, 10 digits) vs ~1.8e12 (milliseconds, 13 digits).
  return value < 100000000000 ? value * 1000 : value;
}

class ThreadSummary {
  ThreadSummary({
    this.id = '',
    this.name,
    this.preview,
    this.createdAt = 0,
    this.updatedAt = 0,
    this.cwd,
  });

  factory ThreadSummary.fromJson(Map<String, dynamic> json) => ThreadSummary(
    id: json['id'] as String? ?? '',
    name: json['name'] as String?,
    preview: json['preview'] as String?,
    createdAt: threadTimestampToMillis(json['createdAt']),
    updatedAt: threadTimestampToMillis(json['updatedAt']),
    cwd: json['cwd'] as String?,
  );

  final String id;
  final String? name;
  final String? preview;
  final int createdAt;
  final int updatedAt;
  final String? cwd;

  /// Falls back to preview then id — mirrors the original home list.
  String get title {
    final String n = name ?? '';
    if (n.trim().isNotEmpty) return n;
    final String p = preview ?? '';
    if (p.trim().isNotEmpty) return p;
    return id;
  }
}

class FileChangeEntry {
  FileChangeEntry({this.path, this.diff, this.status});

  factory FileChangeEntry.fromJson(Map<String, dynamic> json) =>
      FileChangeEntry(
        path: json['path'] as String?,
        diff: json['diff'] as String?,
        status: json['status'] as String?,
      );

  final String? path;
  final String? diff;
  final String? status;
}

class CommandExecution {
  CommandExecution({
    this.command,
    this.output,
    this.cwd,
    this.status,
    this.exitCode,
    this.durationMs,
  });

  factory CommandExecution.fromJson(Map<String, dynamic> json) =>
      CommandExecution(
        command: json['command'] as String?,
        output: json['output'] as String?,
        cwd: json['cwd'] as String?,
        status: json['status'] as String?,
        exitCode: (json['exitCode'] as num?)?.toInt(),
        durationMs: (json['durationMs'] as num?)?.toInt(),
      );

  final String? command;
  final String? output;
  final String? cwd;
  final String? status;
  final int? exitCode;
  final int? durationMs;
}

/// Flat shape of a `ThreadItem` in app-server 0.172 (top level fields), with
/// the nested legacy variants kept for older payloads.
class ItemInfo {
  ItemInfo({
    this.id = '',
    this.type = '',
    this.text,
    this.content = const [],
    this.command,
    this.aggregatedOutput,
    this.output,
    this.exitCode,
    this.durationMs,
    this.cwd,
    this.changes = const [],
    this.commandExecution,
    this.fileChange,
    this.status,
  });

  factory ItemInfo.fromJson(Map<String, dynamic> json) {
    final CommandExecution? exec =
        json['commandExecution'] is Map<String, dynamic>
        ? CommandExecution.fromJson(
            json['commandExecution'] as Map<String, dynamic>,
          )
        : null;
    final Map<String, dynamic>? fc = json['fileChange'] is Map<String, dynamic>
        ? json['fileChange'] as Map<String, dynamic>
        : null;
    final List<FileChangeEntry> nested = fc == null
        ? const []
        : (fc['changes'] as List<dynamic>? ?? const [])
              .whereType<Map<String, dynamic>>()
              .map(FileChangeEntry.fromJson)
              .toList();
    return ItemInfo(
      id: json['id'] as String? ?? '',
      type: json['type'] as String? ?? '',
      text: json['text'] as String?,
      content: (json['content'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(UserContent.fromJson)
          .toList(),
      command: json['command'] as String?,
      aggregatedOutput: json['aggregatedOutput'] as String?,
      output: json['output'] as String?,
      exitCode: (json['exitCode'] as num?)?.toInt(),
      durationMs: (json['durationMs'] as num?)?.toInt(),
      cwd: json['cwd'] as String?,
      changes: (json['changes'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(FileChangeEntry.fromJson)
          .toList(),
      commandExecution: exec,
      fileChange: fc == null ? null : FileChange(changes: nested),
      status: json['status'] as String?,
    );
  }

  final String id;
  final String type;
  final String? text;
  final List<UserContent> content;
  final String? command;
  final String? aggregatedOutput;
  final String? output;
  final int? exitCode;
  final int? durationMs;
  final String? cwd;
  final List<FileChangeEntry> changes;
  final CommandExecution? commandExecution;
  final FileChange? fileChange;
  final String? status;

  String get effectiveText => (text != null && text!.isNotEmpty)
      ? text!
      : content.map((c) => c.text ?? '').where((t) => t.isNotEmpty).join('\n');

  String? get effectiveCommand => command ?? commandExecution?.command;

  String? get effectiveOutput =>
      aggregatedOutput ?? output ?? commandExecution?.output;

  String? get effectiveStatus => status ?? commandExecution?.status;

  List<FileChangeEntry> get effectiveChanges =>
      changes.isNotEmpty ? changes : (fileChange?.changes ?? const []);

  int get effectiveDurationMs =>
      durationMs ?? commandExecution?.durationMs ?? 0;
}

class FileChange {
  FileChange({this.changes = const []});

  final List<FileChangeEntry> changes;
}

class UserContent {
  UserContent({this.type, this.text, this.path});

  factory UserContent.fromJson(Map<String, dynamic> json) => UserContent(
    type: json['type'] as String?,
    text: json['text'] as String?,
    path: json['path'] as String?,
  );

  final String? type;
  final String? text;
  final String? path;
}

class LoginStartResult {
  LoginStartResult({
    this.type,
    this.loginId,
    this.authUrl,
    this.verificationUrl,
    this.userCode,
  });

  factory LoginStartResult.fromJson(Map<String, dynamic> json) =>
      LoginStartResult(
        type: json['type'] as String?,
        loginId: json['loginId'] as String?,
        authUrl: json['authUrl'] as String?,
        verificationUrl: json['verificationUrl'] as String?,
        userCode: json['userCode'] as String?,
      );

  final String? type;
  final String? loginId;
  final String? authUrl;
  final String? verificationUrl;
  final String? userCode;
}

class AccountState {
  AccountState({
    this.type,
    this.email,
    this.planType,
    this.requiresOpenaiAuth = true,
  });

  factory AccountState.fromJson(Map<String, dynamic> json) => AccountState(
    type: json['type'] as String?,
    email: json['email'] as String?,
    planType: json['planType'] as String?,
    requiresOpenaiAuth: json['requiresOpenaiAuth'] is bool
        ? json['requiresOpenaiAuth'] as bool
        : true,
  );

  final String? type;
  final String? email;
  final String? planType;
  bool requiresOpenaiAuth;

  String get display => [
    type,
    (email != null && email!.trim().isNotEmpty) ? email : null,
    planType,
  ].whereType<String>().join(' · ');
}

class DeviceLogin {
  DeviceLogin({required this.loginId, required this.url, this.code});

  final String loginId;
  final String url;
  final String? code;
}

enum ApprovalTitleKind { command, fileChange }

/// Stable id for the approval sheet: kind + request id + display payload.
class ApprovalRequest {
  ApprovalRequest({
    required this.requestId,
    required this.titleKind,
    required this.command,
    required this.kind,
    this.reason,
    this.threadId,
    this.turnId,
    this.changes = const [],
  });

  final int requestId;
  final ApprovalTitleKind titleKind;
  final String command;
  final String kind;
  final String? reason;
  final String? threadId;
  final String? turnId;
  final List<FileChangeEntry> changes;
}

/// Events emitted by [CodexClient] for the application layer — Dart port of
/// the Kotlin sealed interface `UiEvent`.
sealed class UiEvent {
  UiEvent({this.threadId, this.turnId});

  final String? threadId;
  final String? turnId;
}

class ThreadStartedEvent extends UiEvent {
  ThreadStartedEvent(this.id, {super.threadId});
  final String id;
}

class TurnStartedEvent extends UiEvent {
  TurnStartedEvent(this.id, {super.threadId, super.turnId});
  final String id;
}

class MessageDeltaEvent extends UiEvent {
  MessageDeltaEvent(this.itemId, this.delta, {super.threadId, super.turnId});
  final String itemId;
  final String delta;
}

class CommandOutputEvent extends UiEvent {
  CommandOutputEvent(this.itemId, this.chunk, {super.threadId, super.turnId});
  final String itemId;
  final String chunk;
}

class ItemStartedEvent extends UiEvent {
  ItemStartedEvent(this.item, {super.threadId, super.turnId});
  final ItemInfo item;
}

class ItemCompletedEvent extends UiEvent {
  ItemCompletedEvent(this.item, {super.threadId, super.turnId});
  final ItemInfo item;
}

class TurnCompletedEvent extends UiEvent {
  TurnCompletedEvent(this.status, this.message, {super.threadId, super.turnId});
  final String status;
  final String? message;
}

class ApprovalEvent extends UiEvent {
  ApprovalEvent(this.request, {super.threadId, super.turnId});
  final ApprovalRequest request;
}

class LoginCompletedEvent extends UiEvent {
  LoginCompletedEvent(this.success, this.error, {this.loginId});
  final bool success;
  final String? error;
  final String? loginId;
}

class AccountUpdatedEvent extends UiEvent {
  AccountUpdatedEvent(this.authMode, this.planType, {this.reason});
  final String? authMode;
  final String? planType;
  final String? reason;
}

class ErrorEvent extends UiEvent {
  ErrorEvent(this.message);
  final String message;
}

class RuntimeExitedEvent extends UiEvent {
  RuntimeExitedEvent(this.code);
  final int code;
}

/// Per-turn and cumulative token accounting for one thread (payload of the
/// `thread/tokenUsage/updated` notification). Parity with the token counter the
/// Codex CLI shows; the app previously dropped this notification entirely.
class TokenUsage {
  const TokenUsage({
    this.total = const TokenBreakdown(),
    this.last = const TokenBreakdown(),
    this.modelContextWindow,
  });

  factory TokenUsage.fromJson(Map<String, dynamic> json) => TokenUsage(
    total: TokenBreakdown.fromJson(
      json['total'] as Map<String, dynamic>? ?? const <String, dynamic>{},
    ),
    last: TokenBreakdown.fromJson(
      json['last'] as Map<String, dynamic>? ?? const <String, dynamic>{},
    ),
    modelContextWindow: (json['modelContextWindow'] as num?)?.toInt(),
  );

  final TokenBreakdown total;
  final TokenBreakdown last;
  final int? modelContextWindow;

  /// Context-window utilisation of the most recent turn, when known.
  double? get contextUsedFraction {
    final int? window = modelContextWindow;
    if (window == null || window <= 0) return null;
    return (last.totalTokens / window).clamp(0.0, 1.0);
  }
}

/// One token-usage snapshot (`TokenUsageBreakdown` in the 0.172 schema).
class TokenBreakdown {
  const TokenBreakdown({
    this.totalTokens = 0,
    this.inputTokens = 0,
    this.cachedInputTokens = 0,
    this.outputTokens = 0,
    this.reasoningOutputTokens = 0,
  });

  factory TokenBreakdown.fromJson(Map<String, dynamic> json) {
    int intOf(String key) => (json[key] as num?)?.toInt() ?? 0;
    return TokenBreakdown(
      totalTokens: intOf('totalTokens'),
      inputTokens: intOf('inputTokens'),
      cachedInputTokens: intOf('cachedInputTokens'),
      outputTokens: intOf('outputTokens'),
      reasoningOutputTokens: intOf('reasoningOutputTokens'),
    );
  }

  final int totalTokens;
  final int inputTokens;
  final int cachedInputTokens;
  final int outputTokens;
  final int reasoningOutputTokens;
}

class TokenUsageEvent extends UiEvent {
  TokenUsageEvent(this.usage, {super.threadId, super.turnId});
  final TokenUsage usage;
}

/// One `experimentalFeature/list` entry (parity with `codex features list`).
class ExperimentalFeature {
  ExperimentalFeature({
    required this.name,
    required this.enabled,
    this.defaultEnabled = false,
    this.stage = '',
    this.displayName,
    this.description,
  });

  factory ExperimentalFeature.fromJson(Map<String, dynamic> json) =>
      ExperimentalFeature(
        name: json['name'] as String? ?? '',
        enabled: json['enabled'] == true,
        defaultEnabled: json['defaultEnabled'] == true,
        stage: json['stage'] as String? ?? '',
        displayName: json['displayName'] as String?,
        description: json['description'] as String?,
      );

  final String name;
  bool enabled;
  final bool defaultEnabled;
  final String stage;
  final String? displayName;
  final String? description;

  /// Label for the UI: display name when present, else the raw key.
  String get label => (displayName != null && displayName!.trim().isNotEmpty)
      ? displayName!
      : name;
}

/// Parses `experimentalFeature/list` (`{data:[...]}`) into models, skipping
/// entries without a stable name.
List<ExperimentalFeature> extractFeatures(Map<String, dynamic> root) {
  final List<dynamic> data = root['data'] as List<dynamic>? ?? const [];
  return data
      .whereType<Map<String, dynamic>>()
      .map(ExperimentalFeature.fromJson)
      .where((ExperimentalFeature f) => f.name.isNotEmpty)
      .toList(growable: false);
}

/// One `thread/search` hit: the matched thread plus a text snippet.
class ThreadSearchHit {
  ThreadSearchHit({required this.thread, this.snippet = ''});

  factory ThreadSearchHit.fromJson(Map<String, dynamic> json) {
    final Map<String, dynamic>? thread = json['thread'] is Map<String, dynamic>
        ? json['thread'] as Map<String, dynamic>
        : null;
    return ThreadSearchHit(
      thread: ThreadSummary.fromJson(thread ?? <String, dynamic>{}),
      snippet: json['snippet'] as String? ?? '',
    );
  }

  final ThreadSummary thread;
  final String snippet;
}

/// Parses a `thread/search` response (`{data:[{snippet, thread}]}`).
List<ThreadSearchHit> extractSearchHits(Map<String, dynamic> root) {
  final List<dynamic> data = root['data'] as List<dynamic>? ?? const [];
  return data
      .whereType<Map<String, dynamic>>()
      .map(ThreadSearchHit.fromJson)
      .where((ThreadSearchHit h) => h.thread.id.isNotEmpty)
      .toList(growable: false);
}

/// Payload of `thread/list` — pure helper ported from Protocol.kt (BUG-003):
/// no `sourceKinds`, so user threads created by the app are not filtered out.
Map<String, dynamic> threadListParams({bool archived = false}) =>
    <String, dynamic>{
      'limit': 50,
      'sortKey': 'updated_at',
      'sortDirection': 'desc',
      if (archived) 'archived': true,
    };

/// Extracts history items from `thread/turns/list` (data/turns arrays).
List<ItemInfo> extractHistoryItems(Map<String, dynamic> root) {
  final List<dynamic> data =
      (root['data'] as List<dynamic>?) ??
      (root['turns'] as List<dynamic>?) ??
      const [];
  final List<ItemInfo> items = <ItemInfo>[];
  for (final dynamic turn in data) {
    if (turn is! Map<String, dynamic>) continue;
    final List<dynamic> arr = turn['items'] as List<dynamic>? ?? const [];
    for (final dynamic entry in arr) {
      if (entry is! Map<String, dynamic>) continue;
      final Map<String, dynamic> candidate =
          entry['item'] is Map<String, dynamic>
          ? entry['item'] as Map<String, dynamic>
          : entry;
      try {
        items.add(ItemInfo.fromJson(candidate));
      } catch (_) {
        // Tolerate malformed history entries, like the Kotlin client.
      }
    }
  }
  return items;
}

/// True when an error means "history exists but is empty/not materialized".
bool isEmptyHistoryError(RpcException e) {
  final String m = e.message.toLowerCase();
  return e.code == -32601 ||
      m.contains('not materialized') ||
      m.contains('not supported') ||
      m.contains('not implemented');
}

/// Stream subscription alias used by the client.
typedef UiEventSink = void Function(UiEvent event);
typedef LineSink = void Function(String line);

/// Simple timer alias for watchdogs.
typedef OccasionTimer = Timer;
