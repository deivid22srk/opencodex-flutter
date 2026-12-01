/// Floating composer: input + send/stop + attach + slash palette + @ file
/// mentions + model/approval chips. Mirrors the Codex Desktop composer with
/// the Claude-style rounded floating card.
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../../design_system/oc_dimens.dart';
import '../../design_system/oc_palette.dart';
import '../../design_system/oc_typography.dart';
import '../../design_system/theme.dart';
import '../../l10n/app_strings.dart';
import 'composer_shortcuts.dart';

class SlashCommand {
  const SlashCommand(this.command, this.description, this.action);
  final String command;
  final String description;
  final void Function() action;
}

class Composer extends StatefulWidget {
  const Composer({
    super.key,
    required this.onSend,
    required this.onStop,
    required this.turnActive,
    required this.onSlashCommand,
    this.onAttachImage,
    this.queuedHint,
    this.fileSearch,
    this.trailingChips,
    this.controller,
    this.pendingImages = const <String>[],
    this.onRemoveImage,
  });

  final ValueChanged<String> onSend;
  final VoidCallback onStop;
  final bool turnActive;
  final ValueChanged<String> onSlashCommand;
  final VoidCallback? onAttachImage;
  final String? queuedHint;
  final Future<List<String>> Function(String query)? fileSearch;
  final List<Widget>? trailingChips;
  final TextEditingController? controller;

  /// Attached image paths (guest paths) still waiting to be sent.
  final List<String> pendingImages;

  /// Removes a pending attachment by path.
  final ValueChanged<String>? onRemoveImage;

  @override
  State<Composer> createState() => _ComposerState();
}

class _ComposerState extends State<Composer> {
  late final TextEditingController _ctrl =
      widget.controller ?? TextEditingController();
  final FocusNode _focus = FocusNode();

  bool get _inSlashMode => _ctrl.text.startsWith('/');
  String get _slashQuery => _ctrl.text.startsWith('/')
      ? _ctrl.text.substring(1).split(' ').first.toLowerCase()
      : '';

  String? _mentionQuery;
  List<String> _mentionResults = <String>[];

  @override
  void initState() {
    super.initState();
    _ctrl.addListener(_onChanged);
  }

  @override
  void dispose() {
    if (widget.controller == null) _ctrl.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _onChanged() async {
    // No full rebuild per keystroke (OC-051): the TextField keeps its own
    // state; setState is only needed when mention/slash UI toggles below.
    final String text = _ctrl.text;
    // Detect a trailing "@path query" mention segment.
    final RegExpMatch? m = RegExp(r'@([^\s@]*)$').firstMatch(text);
    if (m != null && widget.fileSearch != null) {
      _mentionQuery = m.group(1);
      final List<String> results = await widget.fileSearch!(
        _mentionQuery ?? '',
      );
      if (mounted && _ctrl.text.endsWith('@${_mentionQuery ?? ''}')) {
        setState(() => _mentionResults = results.take(8).toList());
      }
    } else {
      if (_mentionQuery != null || _mentionResults.isNotEmpty) {
        _mentionQuery = null;
        _mentionResults = const <String>[];
        if (mounted) setState(() {});
      }
    }
  }

  void _insertMention(String path) {
    final String text = _ctrl.text;
    final RegExpMatch? m = RegExp(r'@([^\s@]*)$').firstMatch(text);
    if (m != null) {
      _ctrl.value = TextEditingValue(
        text: '${text.substring(0, m.start)}@$path ',
        selection: TextSelection.collapsed(offset: m.start + path.length + 2),
      );
    }
    setState(() {
      _mentionQuery = null;
      _mentionResults = const <String>[];
    });
    _focus.requestFocus();
  }

  void _submit() {
    final String text = _ctrl.text.trim();
    if (text.isEmpty && widget.pendingImages.isEmpty) return;
    if (text.startsWith('/') && text.contains(' ')) {
      final String command = text.split(' ').first;
      widget.onSlashCommand(command);
      _ctrl.clear();
      return;
    }
    if (text.startsWith('/')) {
      widget.onSlashCommand(text);
      _ctrl.clear();
      return;
    }
    widget.onSend(text);
    _ctrl.clear();
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final OcColors c = context.oc;
    final ThemeData theme = Theme.of(context);
    final bool slashMode = _inSlashMode;
    final bool mentionMode = _mentionResults.isNotEmpty;

    return Padding(
      padding: const EdgeInsets.fromLTRB(OcSpace.lg, 0, OcSpace.lg, OcSpace.lg),
      child: CallbackShortcuts(
        bindings: _shortcutBindings(),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            if (widget.queuedHint != null && widget.queuedHint!.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: OcSpace.sm),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: <Widget>[
                    Icon(Icons.schedule_rounded, size: 14, color: c.warning),
                    const SizedBox(width: 6),
                    Text(widget.queuedHint!, style: theme.textTheme.labelSmall),
                  ],
                ),
              ),
            if (mentionMode)
              _MentionResults(results: _mentionResults, onPick: _insertMention),
            if (widget.pendingImages.isNotEmpty)
              _PendingImageStrip(
                paths: widget.pendingImages,
                onRemove: widget.onRemoveImage,
              ),
            if (slashMode) _SlashHint(query: _slashQuery),
            Container(
              decoration: BoxDecoration(
                color: c.surface,
                borderRadius: BorderRadius.circular(OcRadius.composer),
                border: Border.all(
                  color: c.borderStrong.withValues(alpha: 0.5),
                ),
                boxShadow: OcShadow.composer,
              ),
              child: Column(
                children: <Widget>[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      OcSpace.lg,
                      6,
                      OcSpace.md,
                      0,
                    ),
                    child: TextField(
                      controller: _ctrl,
                      focusNode: _focus,
                      maxLines: 5,
                      minLines: 1,
                      textInputAction: TextInputAction.send,
                      keyboardType: TextInputType.multiline,
                      style: theme.textTheme.bodyLarge,
                      cursorColor: c.accent,
                      decoration: InputDecoration(
                        hintText: context.s.composerHint,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        filled: false,
                        contentPadding: const EdgeInsets.symmetric(
                          vertical: OcSpace.md,
                        ),
                      ),
                      onSubmitted: (_) => _submit(),
                      inputFormatters: <TextInputFormatter>[
                        LengthLimitingTextInputFormatter(20000),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      OcSpace.lg,
                      0,
                      OcSpace.md,
                      OcSpace.md,
                    ),
                    child: Row(
                      children: <Widget>[
                        if (widget.onAttachImage != null)
                          IconButton(
                            onPressed: widget.onAttachImage,
                            icon: const Icon(Icons.add_rounded, size: 22),
                            tooltip: 'Anexar imagem',
                          ),
                        // Flexible + Wrap: chips (model name, tokens) must
                        // shrink/wrap instead of pushing the send button out
                        // of the 320dp viewport.
                        Flexible(
                          child: Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            children: <Widget>[...?widget.trailingChips],
                          ),
                        ),
                        const SizedBox(width: OcSpace.sm),
                        _SendButton(
                          active: widget.turnActive,
                          colors: c,
                          onPressed: widget.turnActive
                              ? widget.onStop
                              : _submit,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Binds the pure [ComposerShortcut] table to Flutter's [CallbackShortcuts].
  /// Ctrl and Cmd variants are both registered (desktop/tablet keyboards).
  Map<ShortcutActivator, VoidCallback> _shortcutBindings() {
    return <ShortcutActivator, VoidCallback>{
      const SingleActivator(LogicalKeyboardKey.keyK, control: true): () {
        _focus.requestFocus();
      },
      const SingleActivator(LogicalKeyboardKey.keyK, meta: true): () {
        _focus.requestFocus();
      },
      const SingleActivator(LogicalKeyboardKey.enter, control: true): _submit,
      const SingleActivator(LogicalKeyboardKey.enter, meta: true): _submit,
      const SingleActivator(LogicalKeyboardKey.escape): () {
        if (widget.turnActive) widget.onStop();
      },
    };
  }
}

class _SendButton extends StatelessWidget {
  const _SendButton({
    required this.active,
    required this.colors,
    required this.onPressed,
  });
  final bool active;
  final OcColors colors;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      // The send/stop button is icon-only: expose a label to TalkBack.
      button: true,
      label: active ? context.s.stop : context.s.send,
      child: Material(
        color: active ? colors.surfaceHigh : colors.accent,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onPressed,
          child: SizedBox(
            width: 48,
            height: 48,
            child: Icon(
              active ? Icons.stop_rounded : Icons.arrow_upward_rounded,
              color: active ? colors.textPrimary : colors.onAccent,
              size: 22,
            ),
          ),
        ),
      ),
    );
  }
}

class _SlashHint extends StatelessWidget {
  const _SlashHint({required this.query});
  final String query;

  static const List<(String, String)> _commands = <(String, String)>[
    ('/new', 'Nova conversa'),
    ('/model', 'Escolher modelo'),
    ('/approvals', 'Política de aprovação'),
    ('/diff', 'Ver alterações'),
    ('/review', 'Revisar código'),
    ('/init', 'Gerar AGENTS.md'),
    ('/compact', 'Compactar contexto'),
    ('/status', 'Status da sessão'),
    ('/fork', 'Bifurcar conversa'),
    ('/clear', 'Limpar conversa'),
    ('/archive', 'Arquivar conversa'),
    ('/theme', 'Trocar tema'),
    ('/env', 'Ambientes'),
    ('/mcp', 'Servidores MCP'),
    ('/help', 'Ajuda'),
    ('/quit', 'Sair'),
  ];

  @override
  Widget build(BuildContext context) {
    final OcColors c = context.oc;
    final List<(String, String)> filtered = _commands
        .where(
          ((String, String) e) =>
              query.isEmpty || e.$1.substring(1).startsWith(query),
        )
        .toList();
    if (filtered.isEmpty) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.only(bottom: OcSpace.sm),
      padding: const EdgeInsets.all(OcSpace.sm),
      decoration: BoxDecoration(
        color: c.surfaceOverlay,
        borderRadius: BorderRadius.circular(OcRadius.md),
        border: Border.all(color: c.border),
      ),
      child: Wrap(
        spacing: 6,
        runSpacing: 6,
        children: <Widget>[
          for (final (String, String) e in filtered)
            Tooltip(
              message: e.$2,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: c.surfaceHigh,
                  borderRadius: BorderRadius.circular(OcRadius.sm),
                ),
                child: Text(
                  e.$1,
                  style: OcType.monoChip(brightness: c.brightness, size: 12),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _MentionResults extends StatelessWidget {
  const _MentionResults({required this.results, required this.onPick});
  final List<String> results;
  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) {
    final OcColors c = context.oc;
    return Container(
      margin: const EdgeInsets.only(bottom: OcSpace.sm),
      decoration: BoxDecoration(
        color: c.surfaceOverlay,
        borderRadius: BorderRadius.circular(OcRadius.md),
        border: Border.all(color: c.border),
      ),
      child: Column(
        children: <Widget>[
          for (final String path in results)
            ListTile(
              dense: true,
              visualDensity: const VisualDensity(vertical: -3),
              leading: Icon(
                Icons.description_rounded,
                size: 16,
                color: c.textTertiary,
              ),
              title: Text(
                path,
                style: OcType.monoChip(brightness: c.brightness, size: 12),
              ),
              onTap: () => onPick(path),
            ),
        ],
      ),
    );
  }
}

/// Preview strip for images attached to the message being composed. The
/// thumbnails show the file name; tapping × removes the attachment.
class _PendingImageStrip extends StatelessWidget {
  const _PendingImageStrip({required this.paths, this.onRemove});
  final List<String> paths;
  final ValueChanged<String>? onRemove;

  @override
  Widget build(BuildContext context) {
    final OcColors c = context.oc;
    return Container(
      margin: const EdgeInsets.only(bottom: OcSpace.sm),
      padding: const EdgeInsets.all(OcSpace.sm),
      decoration: BoxDecoration(
        color: c.surfaceOverlay,
        borderRadius: BorderRadius.circular(OcRadius.md),
        border: Border.all(color: c.border),
      ),
      child: Wrap(
        spacing: 6,
        runSpacing: 6,
        children: <Widget>[
          for (final String path in paths)
            Chip(
              avatar: Icon(Icons.image_rounded, size: 16, color: c.accent),
              label: Text(
                path.split('/').last,
                style: OcType.monoChip(brightness: c.brightness, size: 12),
                overflow: TextOverflow.ellipsis,
              ),
              onDeleted: onRemove == null ? null : () => onRemove!(path),
              deleteIcon: const Icon(Icons.close_rounded, size: 16),
              backgroundColor: c.surfaceHigh,
              side: BorderSide(color: c.border),
            ),
        ],
      ),
    );
  }
}
