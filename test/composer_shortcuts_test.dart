import 'package:flutter_test/flutter_test.dart';
import 'package:opencodex/presentation/widgets/composer_shortcuts.dart';

void main() {
  group('ComposerShortcut.resolve', () {
    test('Ctrl+K / Cmd+K focus the composer', () {
      expect(
        ComposerShortcut.resolve(
          key: 'k',
          control: true,
          meta: false,
          shift: false,
        ),
        ComposerAction.focusComposer,
      );
      expect(
        ComposerShortcut.resolve(
          key: 'K',
          control: false,
          meta: true,
          shift: false,
        ),
        ComposerAction.focusComposer,
      );
    });

    test('Ctrl/Cmd+Enter send', () {
      expect(
        ComposerShortcut.resolve(
          key: 'enter',
          control: true,
          meta: false,
          shift: false,
        ),
        ComposerAction.send,
      );
      expect(
        ComposerShortcut.resolve(
          key: 'enter',
          control: false,
          meta: true,
          shift: false,
        ),
        ComposerAction.send,
      );
    });

    test('Escape interrupts', () {
      expect(
        ComposerShortcut.resolve(
          key: 'escape',
          control: false,
          meta: false,
          shift: false,
        ),
        ComposerAction.interrupt,
      );
    });

    test('unmodified keys and extra modifiers do not match', () {
      expect(
        ComposerShortcut.resolve(
          key: 'enter',
          control: false,
          meta: false,
          shift: false,
        ),
        isNull,
      );
      expect(
        ComposerShortcut.resolve(
          key: 'k',
          control: true,
          meta: false,
          shift: true,
        ),
        isNull,
      );
      expect(
        ComposerShortcut.resolve(
          key: 'x',
          control: true,
          meta: false,
          shift: false,
        ),
        isNull,
      );
    });
  });
}
