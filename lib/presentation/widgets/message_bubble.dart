/// Message bubbles + tool cards (command, file change) + reasoning block —
/// the timeline entries of the agent.
library;

import 'package:material_ui/material_ui.dart';
import 'package:gpt_markdown/gpt_markdown.dart';

import '../../application/session_controller.dart';
import '../../core/openai_compat/unified_diff.dart';
import '../../design_system/oc_dimens.dart';
import '../../design_system/oc_palette.dart';
import '../../design_system/oc_typography.dart';
import '../../design_system/theme.dart';
import '../../l10n/app_strings.dart';
import 'diff_view.dart';

class MessageBubble extends StatelessWidget {
  const MessageBubble({super.key, required this.entry});

  final ChatEntry entry;

  @override
  Widget build(BuildContext context) {
    switch (entry.kind) {
      case ChatEntryKind.user:
        return _UserBubble(entry: entry);
      case ChatEntryKind.agent:
        return _AgentBubble(entry: entry);
      case ChatEntryKind.reasoning:
        return ReasoningBlock(entry: entry);
      case ChatEntryKind.command:
        return CommandCard(entry: entry);
      case ChatEntryKind.fileChange:
        return FileChangeCard(entry: entry);
      case ChatEntryKind.notice:
        return _NoticeLine(entry: entry);
    }
  }
}

class _UserBubble extends StatelessWidget {
  const _UserBubble({required this.entry});
  final ChatEntry entry;

  @override
  Widget build(BuildContext context) {
    final OcColors c = context.oc;
    return Align(
      alignment: Alignment.centerRight,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 6),
        padding: const EdgeInsets.symmetric(
          horizontal: OcSpace.lg,
          vertical: OcSpace.md,
        ),
        constraints: const BoxConstraints(maxWidth: 560),
        decoration: BoxDecoration(
          color: c.userBubble,
          borderRadius: BorderRadius.circular(OcRadius.composer),
          border: Border.all(color: c.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            if (entry.images.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  alignment: WrapAlignment.end,
                  children: <Widget>[
                    for (final String path in entry.images)
                      Chip(
                        avatar: Icon(
                          Icons.image_rounded,
                          size: 16,
                          color: c.accent,
                        ),
                        label: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 140),
                          child: Text(
                            path.split('/').last,
                            style: OcType.monoChip(
                              brightness: c.brightness,
                              size: 11,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        backgroundColor: c.surfaceHigh,
                        side: BorderSide(color: c.border),
                      ),
                  ],
                ),
              ),
            if (entry.text.isNotEmpty)
              SelectableText(
                entry.text,
                style: Theme.of(context).textTheme.bodyLarge,
              ),
          ],
        ),
      ),
    );
  }
}

class _AgentBubble extends StatelessWidget {
  const _AgentBubble({required this.entry});
  final ChatEntry entry;

  @override
  Widget build(BuildContext context) {
    final OcColors c = context.oc;
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 6),
      padding: const EdgeInsets.symmetric(horizontal: OcSpace.lg, vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          GptMarkdown(entry.text, style: Theme.of(context).textTheme.bodyLarge),
          if (entry.streaming) _StreamCursor(color: c.accent),
        ],
      ),
    );
  }
}

class _StreamCursor extends StatefulWidget {
  const _StreamCursor({required this.color});
  final Color color;

  @override
  State<_StreamCursor> createState() => _StreamCursorState();
}

class _StreamCursorState extends State<_StreamCursor>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: OcMotion.bubbleFade,
  )..repeat(reverse: true);

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: Tween<double>(begin: 0.15, end: 1.0).animate(_ctrl),
      child: Container(
        margin: const EdgeInsets.only(top: 4),
        width: 9,
        height: 15,
        decoration: BoxDecoration(
          color: widget.color,
          borderRadius: BorderRadius.circular(2),
        ),
      ),
    );
  }
}

class _NoticeLine extends StatelessWidget {
  const _NoticeLine({required this.entry});
  final ChatEntry entry;

  @override
  Widget build(BuildContext context) {
    final OcColors c = context.oc;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: <Widget>[
          Icon(Icons.info_outline_rounded, size: 15, color: c.textTertiary),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              entry.text,
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: c.textSecondary),
            ),
          ),
        ],
      ),
    );
  }
}

/// Collapsible reasoning block (faded, italic, chevron toggles).
class ReasoningBlock extends StatefulWidget {
  const ReasoningBlock({super.key, required this.entry});
  final ChatEntry entry;

  @override
  State<ReasoningBlock> createState() => _ReasoningBlockState();
}

class _ReasoningBlockState extends State<ReasoningBlock> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final OcColors c = context.oc;
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 4),
      decoration: BoxDecoration(
        color: c.surface.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(OcRadius.md),
        border: Border.all(color: c.border.withValues(alpha: 0.6)),
      ),
      child: Column(
        children: <Widget>[
          InkWell(
            onTap: () => setState(() => _expanded = !_expanded),
            borderRadius: BorderRadius.circular(OcRadius.md),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: OcSpace.md,
                vertical: 8,
              ),
              child: Row(
                children: <Widget>[
                  Icon(
                    _expanded
                        ? Icons.expand_less_rounded
                        : Icons.psychology_alt_rounded,
                    size: 16,
                    color: c.textTertiary,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    context.s.reasoning,
                    style: Theme.of(context).textTheme.labelSmall,
                  ),
                  const Spacer(),
                  if (widget.entry.streaming)
                    SizedBox(
                      width: 10,
                      height: 10,
                      child: CircularProgressIndicator(
                        strokeWidth: 1.6,
                        color: c.textTertiary,
                      ),
                    ),
                ],
              ),
            ),
          ),
          if (_expanded)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                OcSpace.md,
                0,
                OcSpace.md,
                OcSpace.md,
              ),
              child: Text(
                widget.entry.text,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: c.textSecondary,
                  fontStyle: FontStyle.italic,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Command execution card: command, status, timing, exit code, output.
class CommandCard extends StatefulWidget {
  const CommandCard({super.key, required this.entry});
  final ChatEntry entry;

  @override
  State<CommandCard> createState() => _CommandCardState();
}

class _CommandCardState extends State<CommandCard> {
  bool _showOutput = false;

  @override
  Widget build(BuildContext context) {
    final OcColors c = context.oc;
    final String? status = widget.entry.status;
    final bool running =
        status == 'inProgress' || status == 'running' || widget.entry.streaming;
    final int? exit = widget.entry.exitCode;
    final Color statusColor = running
        ? c.info
        : (exit != null && exit != 0 ? c.danger : c.success);

    return Semantics(
      label:
          '${context.s.semanticsCommand}: ${widget.entry.text}. '
          '${running ? context.s.turnWorking : 'exit ${exit ?? '—'}'}',
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 6),
        decoration: BoxDecoration(
          color: c.codeBackground,
          borderRadius: BorderRadius.circular(OcRadius.md),
          border: Border.all(color: c.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: OcSpace.md,
                vertical: 8,
              ),
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: c.border)),
                color: c.surface.withValues(alpha: 0.4),
              ),
              child: Row(
                children: <Widget>[
                  Icon(Icons.terminal_rounded, size: 14, color: statusColor),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      widget.entry.text,
                      style: OcType.monoChip(
                        brightness: c.brightness,
                        size: 12,
                        color: c.textPrimary,
                      ),
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (running)
                    _StatusPillSpinner(color: statusColor)
                  else
                    _StatusPill(
                      label: 'exit ${exit ?? '—'}',
                      color: statusColor,
                    ),
                ],
              ),
            ),
            if (widget.entry.output != null && widget.entry.output!.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  OcSpace.md,
                  8,
                  OcSpace.md,
                  4,
                ),
                child: InkWell(
                  onTap: () => setState(() => _showOutput = !_showOutput),
                  child: Semantics(
                    toggled: _showOutput,
                    button: true,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        Text(
                          _showOutput
                              ? (widget.entry.output!)
                              : (widget.entry.output!.length > 160
                                    ? '${widget.entry.output!.substring(0, 160)}…'
                                    : widget.entry.output!),
                          style: OcType.mono(
                            brightness: c.brightness,
                            size: 11.5,
                            color: c.textSecondary,
                          ),
                          maxLines: _showOutput ? 24 : 3,
                          overflow: TextOverflow.fade,
                        ),
                        const SizedBox(height: OcSpace.xs),
                        Row(
                          children: <Widget>[
                            Icon(
                              _showOutput
                                  ? Icons.expand_less_rounded
                                  : Icons.expand_more_rounded,
                              size: 14,
                              color: c.textTertiary,
                            ),
                            const SizedBox(width: OcSpace.xs),
                            Text(
                              _showOutput
                                  ? context.s.showLess
                                  : context.s.showMore,
                              style: Theme.of(context).textTheme.labelSmall
                                  ?.copyWith(color: c.textTertiary),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            if (widget.entry.durationMs != null && widget.entry.durationMs! > 0)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  OcSpace.md,
                  0,
                  OcSpace.md,
                  8,
                ),
                child: Text(
                  '${(widget.entry.durationMs! / 1000).toStringAsFixed(1)} s',
                  style: Theme.of(context).textTheme.labelSmall,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// File change card: renders the per-file diffs.
class FileChangeCard extends StatelessWidget {
  const FileChangeCard({super.key, required this.entry});
  final ChatEntry entry;

  @override
  Widget build(BuildContext context) {
    final OcColors c = context.oc;
    if (entry.changes.isEmpty) {
      return Container(
        margin: const EdgeInsets.symmetric(vertical: 6),
        padding: const EdgeInsets.all(OcSpace.md),
        decoration: BoxDecoration(
          color: c.surface,
          borderRadius: BorderRadius.circular(OcRadius.md),
          border: Border.all(color: c.border),
        ),
        child: Row(
          children: <Widget>[
            Icon(Icons.edit_note_rounded, size: 16, color: c.accent),
            const SizedBox(width: 8),
            Text(
              context.s.fileChange,
              style: Theme.of(context).textTheme.titleSmall,
            ),
          ],
        ),
      );
    }
    final List<Widget> cards = <Widget>[];
    for (final change in entry.changes) {
      final String diffText = change.diff ?? '';
      if (diffText.isEmpty) {
        cards.add(
          _SimpleChangeRow(
            path: change.path ?? '',
            status: change.status,
            colors: c,
          ),
        );
      } else {
        final List<FileDiff> diffs = parseUnifiedDiff(diffText);
        cards.add(
          DiffView(diffs: diffs, initiallyExpanded: false, readOnly: true),
        );
      }
    }
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: cards,
      ),
    );
  }
}

class _SimpleChangeRow extends StatelessWidget {
  const _SimpleChangeRow({
    required this.path,
    this.status,
    required this.colors,
  });
  final String path;
  final String? status;
  final OcColors colors;

  @override
  Widget build(BuildContext context) {
    final Color color = switch (status) {
      'created' || 'added' => colors.success,
      'deleted' || 'removed' => colors.danger,
      _ => colors.warning,
    };
    return Row(
      children: <Widget>[
        Icon(Icons.description_rounded, size: 14, color: color),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            path,
            style: OcType.monoChip(brightness: colors.brightness, size: 12),
          ),
        ),
        Text(
          status ?? 'changed',
          style: Theme.of(context).textTheme.labelSmall,
        ),
      ],
    );
  }
}

/// Animated three-dot pill for a running command (OC-054): replaces the
/// static '•••' text with a subtle opacity pulse.
class _StatusPillSpinner extends StatefulWidget {
  const _StatusPillSpinner({required this.color});
  final Color color;

  @override
  State<_StatusPillSpinner> createState() => _StatusPillSpinnerState();
}

class _StatusPillSpinnerState extends State<_StatusPillSpinner>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: OcMotion.slow,
  )..repeat(reverse: true);

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (BuildContext context, Widget? child) {
        final double opacity = 0.35 + 0.65 * _ctrl.value;
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(
            color: widget.color.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(OcRadius.full),
          ),
          child: Text(
            '•••',
            style: OcType.mono(
              brightness: Brightness.dark,
              size: 10.5,
              color: widget.color.withValues(alpha: opacity),
            ),
          ),
        );
      },
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.label, required this.color});
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(OcRadius.full),
      ),
      child: Text(
        label,
        style: OcType.mono(
          brightness: Brightness.dark,
          size: 10.5,
          color: color,
        ),
      ),
    );
  }
}
