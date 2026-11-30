import 'package:flutter_test/flutter_test.dart';
import 'package:opencodex/core/codex/turn_state_machine.dart';
import 'package:opencodex/core/codex/wire_types.dart';

void main() {
  group('TurnStateMachine (port of TurnStateMachine.kt)', () {
    test('delta stream: begin, append, finish', () {
      final TurnStateMachine sm = TurnStateMachine();
      sm.onTurnStarted('t1', 'th1');
      expect(
        sm.onDelta('i1', 'Ola', 'th1', 't1').single,
        isA<BeginStreamEffect>(),
      );
      final List<TurnEffect> effects = sm.onDelta('i1', ' mundo', 'th1', 't1');
      expect(effects.single, isA<AppendStreamEffect>());
      final List<TurnEffect> done = sm.onItemCompleted(
        ItemInfo(id: 'i1', type: 'agentMessage', text: 'Ola mundo'),
        'th1',
        't1',
      );
      expect(done.single, isA<FinishStreamEffect>());
      final FinishStreamEffect finish = done.single as FinishStreamEffect;
      expect(finish.finalText, 'Ola mundo');
    });

    test('a second streaming item closes the first bubble', () {
      final TurnStateMachine sm = TurnStateMachine();
      sm.onTurnStarted('t1', 'th1');
      sm.onDelta('i1', 'primeira', 'th1', 't1');
      final List<TurnEffect> effects = sm.onDelta('i2', 'segunda', 'th1', 't1');
      expect(effects.first, isA<DropStreamEffect>());
      expect((effects.first as DropStreamEffect).itemId, 'i1');
      expect(effects.last, isA<BeginStreamEffect>());
    });

    test('repeated item completion never duplicates (upsert by id)', () {
      final TurnStateMachine sm = TurnStateMachine();
      sm.onTurnStarted('t1', 'th1');
      final ItemInfo item = ItemInfo(
        id: 'c1',
        type: 'commandExecution',
        command: 'ls',
      );
      sm.onItemCompleted(item, 'th1', 't1');
      final List<TurnEffect> effects = sm.onItemCompleted(item, 'th1', 't1');
      expect(effects.length, 1);
      expect(effects.single, isA<UpsertItemEffect>());
    });

    test('stale events from another thread are rejected', () {
      final TurnStateMachine sm = TurnStateMachine();
      sm.onTurnStarted('t1', 'th1');
      expect(sm.onDelta('i1', 'x', 'other', 't1'), isEmpty);
      expect(sm.onTurnCompleted('completed', null, 't1', 'other'), isEmpty);
    });

    test('turn completion closes stream and ends turn', () {
      final TurnStateMachine sm = TurnStateMachine();
      sm.onTurnStarted('t1', 'th1');
      sm.onDelta('i1', 'texto', 'th1', 't1');
      final List<TurnEffect> effects = sm.onTurnCompleted(
        'completed',
        null,
        't1',
        'th1',
      );
      expect(effects.first, isA<DropStreamEffect>());
      expect(effects.last, isA<EndTurnEffect>());
      expect(sm.snapshot.active, isFalse);
    });

    test('selectThread closes the stream and resets state', () {
      final TurnStateMachine sm = TurnStateMachine();
      sm.onTurnStarted('t1', 'th1');
      sm.onDelta('i1', 'x', 'th1', 't1');
      final List<TurnEffect> effects = sm.selectThread('th2');
      expect(effects.first, isA<DropStreamEffect>());
      expect(effects.last, isA<EndTurnEffect>());
      expect(sm.snapshot.threadId, 'th2');
    });
  });
}
