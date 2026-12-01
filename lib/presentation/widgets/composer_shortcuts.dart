/// Keyboard shortcut intents for the chat composer (tablet/desktop parity —
/// the Codex CLI TUI has shortcuts the app did not expose before).
///
/// Pure definitions (no Flutter widgets) so the mapping rules are unit tested;
/// the composer binds them with [CallbackShortcuts].
library;

/// What a keyboard chord should do.
enum ComposerAction {
  /// Focus the text field and open the slash palette.
  focusComposer,

  /// Send the current message (or steer an active turn).
  send,

  /// Stop/interrupt the active turn.
  interrupt,
}

/// One key binding: an exact chord (key + modifiers) mapped to an action.
class ComposerShortcut {
  const ComposerShortcut(
    this.key,
    this.action, {
    this.control = false,
    this.meta = false,
    this.shift = false,
  });

  final String key;
  final ComposerAction action;
  final bool control;
  final bool meta;
  final bool shift;

  /// The default set: Ctrl/Cmd+K focuses the composer, Ctrl/Cmd+Enter sends,
  /// Escape interrupts the running turn. (Enter alone still sends via IME.)
  static const List<ComposerShortcut> defaults = <ComposerShortcut>[
    ComposerShortcut('k', ComposerAction.focusComposer, control: true),
    ComposerShortcut('k', ComposerAction.focusComposer, meta: true),
    ComposerShortcut('enter', ComposerAction.send, control: true),
    ComposerShortcut('enter', ComposerAction.send, meta: true),
    ComposerShortcut('escape', ComposerAction.interrupt),
  ];

  /// Resolves the action for a key event, or null when no chord matches.
  /// Matching is exact on modifiers (Ctrl and Cmd are distinct chords).
  static ComposerAction? resolve({
    required String key,
    required bool control,
    required bool meta,
    required bool shift,
  }) {
    final String normalized = key.toLowerCase();
    for (final ComposerShortcut s in defaults) {
      if (s.key != normalized) continue;
      if (s.control != control) continue;
      if (s.meta != meta) continue;
      if (s.shift != shift) continue;
      return s.action;
    }
    return null;
  }
}
