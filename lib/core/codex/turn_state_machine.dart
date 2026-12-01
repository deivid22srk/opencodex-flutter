/// Pure turn state machine — faithful Dart port of `TurnStateMachine.kt`.
///
/// Owns the ordering/deduplication rules (deltas, item completion, stale
/// events from another thread/turn) and returns a list of effects the
/// application layer applies to its message list. No Flutter dependency on
/// purpose: every rule is unit tested.
library;

import 'wire_types.dart';

class TurnState {
  const TurnState({
    this.turnId,
    this.active = false,
    this.streamingItemId,
    this.threadId,
    this.seenItems = const <String>{},
    this.pendingApprovalId,
  });

  final String? turnId;
  final bool active;
  final String? streamingItemId;
  final String? threadId;
  final Set<String> seenItems;
  final int? pendingApprovalId;

  TurnState copyWith({
    String? turnId,
    bool? active,
    String? streamingItemId,
    String? threadId,
    Set<String>? seenItems,
    int? pendingApprovalId,
    bool clearTurnId = false,
    bool clearStreaming = false,
    bool clearApproval = false,
  }) {
    return TurnState(
      turnId: clearTurnId ? null : (turnId ?? this.turnId),
      active: active ?? this.active,
      streamingItemId: clearStreaming
          ? null
          : (streamingItemId ?? this.streamingItemId),
      threadId: threadId ?? this.threadId,
      seenItems: seenItems ?? this.seenItems,
      pendingApprovalId: clearApproval
          ? null
          : (pendingApprovalId ?? this.pendingApprovalId),
    );
  }
}

sealed class TurnEffect {
  const TurnEffect();
}

class BeginStreamEffect extends TurnEffect {
  const BeginStreamEffect(this.itemId, this.delta);
  final String itemId;
  final String delta;
}

class AppendStreamEffect extends TurnEffect {
  const AppendStreamEffect(this.itemId, this.delta);
  final String itemId;
  final String delta;
}

/// The completed item text is authoritative; replace streamed deltas.
class FinishStreamEffect extends TurnEffect {
  const FinishStreamEffect(this.itemId, this.finalText);
  final String itemId;
  final String finalText;
}

class DropStreamEffect extends TurnEffect {
  const DropStreamEffect(this.itemId);
  final String itemId;
}

/// Insert or replace by item id — a repeated completion never duplicates.
class UpsertItemEffect extends TurnEffect {
  const UpsertItemEffect(this.item, {this.threadId});
  final ItemInfo item;
  final String? threadId;
}

class EndTurnEffect extends TurnEffect {
  const EndTurnEffect();
}

class TurnStateMachine {
  TurnState _state = const TurnState();

  TurnState get snapshot => _state;

  /// Called when the user opens/creates another conversation.
  List<TurnEffect> selectThread(String? threadId) {
    final List<TurnEffect> effects = _closeStream();
    _state = TurnState(threadId: threadId);
    return <TurnEffect>[...effects, const EndTurnEffect()];
  }

  /// Arms the machine when `turn/start` succeeded but `turn/started` is late.
  void arm(String? threadId) {
    _state = _state.copyWith(
      active: true,
      turnId: null,
      threadId: threadId ?? _state.threadId,
      clearTurnId: true,
      clearStreaming: true,
    );
  }

  List<TurnEffect> onTurnStarted(String turnId, String? threadId) {
    if (!_accepts(threadId, null)) return const <TurnEffect>[];
    _state = _state.copyWith(
      turnId: turnId,
      active: true,
      streamingItemId: null,
      threadId: threadId ?? _state.threadId,
      clearStreaming: true,
    );
    return const <TurnEffect>[];
  }

  List<TurnEffect> onItemStarted(
    String itemId,
    String? threadId,
    String? turnId,
  ) {
    if (!_accepts(threadId, turnId)) return const <TurnEffect>[];
    _state = _state.copyWith(seenItems: <String>{..._state.seenItems, itemId});
    return const <TurnEffect>[];
  }

  List<TurnEffect> onDelta(
    String itemId,
    String delta,
    String? threadId,
    String? turnId,
  ) {
    if (!_accepts(threadId, turnId) || delta.isEmpty) {
      return const <TurnEffect>[];
    }
    final String? current = _state.streamingItemId;
    _state = _state.copyWith(seenItems: <String>{..._state.seenItems, itemId});
    if (current == itemId) {
      return <TurnEffect>[AppendStreamEffect(itemId, delta)];
    }
    if (current == null) {
      _state = _state.copyWith(streamingItemId: itemId);
      return <TurnEffect>[BeginStreamEffect(itemId, delta)];
    }
    // A second message started before the first completed: close the old
    // bubble instead of appending to the wrong one.
    _state = _state.copyWith(streamingItemId: itemId);
    return <TurnEffect>[
      DropStreamEffect(current),
      BeginStreamEffect(itemId, delta),
    ];
  }

  List<TurnEffect> onItemCompleted(
    ItemInfo item,
    String? threadId,
    String? turnId,
  ) {
    if (!_accepts(threadId, turnId)) return const <TurnEffect>[];
    final List<TurnEffect> effects = <TurnEffect>[];
    final String? streaming = _state.streamingItemId;
    if (streaming == item.id) {
      _state = _state.copyWith(clearStreaming: true);
      if (item.type == 'agentMessage' && item.effectiveText.trim().isNotEmpty) {
        effects.add(FinishStreamEffect(item.id, item.effectiveText));
      } else {
        effects.add(DropStreamEffect(item.id));
      }
    }
    switch (item.type) {
      case 'agentMessage':
        if (item.effectiveText.trim().isNotEmpty && streaming != item.id) {
          effects.add(UpsertItemEffect(item, threadId: threadId));
        }
      case 'userMessage':
      case 'commandExecution':
      case 'fileChange':
        effects.add(UpsertItemEffect(item, threadId: threadId));
    }
    _state = _state.copyWith(seenItems: <String>{..._state.seenItems, item.id});
    return effects;
  }

  List<TurnEffect> onTurnCompleted(
    String status,
    String? message,
    String? turnId,
    String? threadId,
  ) {
    if (!_accepts(threadId, turnId)) return const <TurnEffect>[];
    final List<TurnEffect> effects = List<TurnEffect>.from(_closeStream());
    _state = _state.copyWith(
      active: false,
      clearTurnId: true,
      clearApproval: true,
    );
    effects.add(const EndTurnEffect());
    return effects;
  }

  List<TurnEffect> onTimeout() {
    if (!_state.active) return const <TurnEffect>[];
    return onTurnCompleted(
      'failed',
      'Tempo esgotado',
      _state.turnId,
      _state.threadId,
    );
  }

  List<TurnEffect> onTransportClosed() {
    final List<TurnEffect> effects = List<TurnEffect>.from(_closeStream());
    _state = TurnState(threadId: _state.threadId);
    effects.add(const EndTurnEffect());
    return effects;
  }

  void onApprovalRequested(int requestId) {
    _state = _state.copyWith(pendingApprovalId: requestId);
  }

  /// Clears and returns the approval the UI must answer before interrupting.
  int? onApprovalResolved() {
    final int? id = _state.pendingApprovalId;
    _state = _state.copyWith(clearApproval: true);
    return id;
  }

  List<TurnEffect> _closeStream() {
    final String? streaming = _state.streamingItemId;
    return streaming == null
        ? const <TurnEffect>[]
        : <TurnEffect>[DropStreamEffect(streaming)];
  }

  bool _accepts(String? threadId, String? turnId) {
    if (threadId != null &&
        _state.threadId != null &&
        threadId != _state.threadId) {
      return false;
    }
    if (turnId != null && _state.turnId != null && turnId != _state.turnId) {
      return false;
    }
    return true;
  }

  /// Exposes the acceptance rule so the controller can rearm watchdogs only
  /// for events that belong to the active turn.
  bool ownsEvent(String? threadId, String? turnId) =>
      _accepts(threadId, turnId);
}
