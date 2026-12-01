/// DiffView: renders unified diffs (unified or side-by-side), per-file and
/// per-hunk accept/reject hooks, parsing via the shared unified_diff module.
library;

import 'package:material_ui/material_ui.dart';

import '../../core/openai_compat/unified_diff.dart';
import '../../design_system/oc_dimens.dart';
import '../../design_system/oc_palette.dart';
import '../../design_system/oc_typography.dart';
import '../../design_system/theme.dart';
import '../../l10n/app_strings.dart';

enum DiffMode { unified, sideBySide }

class DiffView extends StatefulWidget {
  const DiffView({
    super.key,
    required this.diffs,
    this.mode = DiffMode.unified,
    this.onAcceptFile,
    this.onRejectFile,
    this.readOnly = true,
    this.initiallyExpanded = true,
  });

  final List<FileDiff> diffs;
  final DiffMode mode;
  final ValueChanged<String>? onAcceptFile;
  final ValueChanged<String>? onRejectFile;
  final bool readOnly;
  final bool initiallyExpanded;

  @override
  State<DiffView> createState() => _DiffViewState();
}

class _DiffViewState extends State<DiffView> {
  late DiffMode _mode = widget.mode;
  final Set<String> _collapsed = <String>{};

  @override
  Widget build(BuildContext context) {
    if (widget.diffs.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(OcSpace.lg),
        child: Text(
          'Sem alterações',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      );
    }
    return Semantics(
      container: true,
      label: (context.s.semanticsDiffFiles).replaceAll(
        '%d',
        '${widget.diffs.length}',
      ),
      child: Column(
        children: <Widget>[
          Row(
            children: <Widget>[
              SegmentedButton<DiffMode>(
                segments: const <ButtonSegment<DiffMode>>[
                  ButtonSegment<DiffMode>(
                    value: DiffMode.unified,
                    icon: Icon(Icons.view_stream_rounded, size: 16),
                    label: Text('Unificado'),
                  ),
                  ButtonSegment<DiffMode>(
                    value: DiffMode.sideBySide,
                    icon: Icon(Icons.splitscreen_rounded, size: 16),
                    label: Text('Lado a lado'),
                  ),
                ],
                selected: <DiffMode>{_mode},
                onSelectionChanged: (Set<DiffMode> s) =>
                    setState(() => _mode = s.first),
                style: const ButtonStyle(visualDensity: VisualDensity.compact),
              ),
            ],
          ),
          const SizedBox(height: OcSpace.sm),
          for (final FileDiff d in widget.diffs)
            _FileDiffCard(
              diff: d,
              mode: _mode,
              collapsed: _collapsed.contains(d.displayPath),
              onToggle: () => setState(() {
                if (_collapsed.contains(d.displayPath)) {
                  _collapsed.remove(d.displayPath);
                } else {
                  _collapsed.add(d.displayPath);
                }
              }),
              onAccept: widget.onAcceptFile,
              onReject: widget.onRejectFile,
              readOnly: widget.readOnly,
            ),
        ],
      ),
    );
  }
}

class _FileDiffCard extends StatelessWidget {
  const _FileDiffCard({
    required this.diff,
    required this.mode,
    required this.collapsed,
    required this.onToggle,
    this.onAccept,
    this.onReject,
    required this.readOnly,
  });

  final FileDiff diff;
  final DiffMode mode;
  final bool collapsed;
  final VoidCallback onToggle;
  final ValueChanged<String>? onAccept;
  final ValueChanged<String>? onReject;
  final bool readOnly;

  @override
  Widget build(BuildContext context) {
    final OcColors c = context.oc;
    final int adds = diff.hunks
        .expand((DiffHunk h) => h.lines)
        .where((DiffLine l) => l.kind == DiffLineKind.add)
        .length;
    final int dels = diff.hunks
        .expand((DiffHunk h) => h.lines)
        .where((DiffLine l) => l.kind == DiffLineKind.remove)
        .length;
    final bool created = diff.created;
    final bool deleted = diff.deleted;
    return Container(
      margin: const EdgeInsets.only(bottom: OcSpace.sm),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(OcRadius.md),
        border: Border.all(color: c.border),
      ),
      child: Column(
        children: <Widget>[
          InkWell(
            onTap: onToggle,
            borderRadius: BorderRadius.circular(OcRadius.md),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: OcSpace.md,
                vertical: 10,
              ),
              child: Row(
                children: <Widget>[
                  Icon(
                    collapsed
                        ? Icons.chevron_right_rounded
                        : Icons.expand_more_rounded,
                    size: 18,
                    color: c.textTertiary,
                  ),
                  const SizedBox(width: OcSpace.sm),
                  Expanded(
                    child: Text(
                      diff.displayPath,
                      style: OcType.monoChip(
                        brightness: c.brightness,
                        size: 12,
                        color: c.textPrimary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: OcSpace.sm),
                  if (created) _badge(context, 'novo', c.success),
                  if (deleted) _badge(context, 'apagado', c.danger),
                  const SizedBox(width: 6),
                  Text(
                    '+$adds',
                    style: TextStyle(
                      color: c.success,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    '-$dels',
                    style: TextStyle(
                      color: c.danger,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (!readOnly) ...<Widget>[
                    IconButton(
                      icon: Icon(
                        Icons.check_rounded,
                        size: 18,
                        color: c.success,
                      ),
                      tooltip: 'Aceitar',
                      onPressed: onAccept != null
                          ? () => onAccept!(diff.displayPath)
                          : null,
                    ),
                    IconButton(
                      icon: Icon(
                        Icons.close_rounded,
                        size: 18,
                        color: c.danger,
                      ),
                      tooltip: 'Rejeitar',
                      onPressed: onReject != null
                          ? () => onReject!(diff.displayPath)
                          : null,
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (!collapsed)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                OcSpace.sm,
                0,
                OcSpace.sm,
                OcSpace.sm,
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(OcRadius.sm),
                child: Container(
                  color: c.codeBackground,
                  child: mode == DiffMode.unified
                      ? _UnifiedLines(hunks: diff.hunks, colors: c)
                      : _SideBySide(hunks: diff.hunks, colors: c),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _badge(BuildContext context, String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(OcRadius.full),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 10,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _UnifiedLines extends StatelessWidget {
  const _UnifiedLines({required this.hunks, required this.colors});
  final List<DiffHunk> hunks;
  final OcColors colors;

  @override
  Widget build(BuildContext context) {
    final TextStyle mono = OcType.mono(
      brightness: colors.brightness,
      size: 12,
      height: 1.5,
    );
    final List<Widget> rows = <Widget>[];
    for (final DiffHunk h in hunks) {
      rows.add(
        Container(
          padding: const EdgeInsets.symmetric(
            horizontal: OcSpace.md,
            vertical: 2,
          ),
          color: colors.surfaceHigh.withValues(alpha: 0.5),
          child: Text(
            '@@ -${h.oldStart},${h.oldCount} +${h.newStart},${h.newCount} @@',
            style: mono.copyWith(color: colors.info, fontSize: 11),
          ),
        ),
      );
      for (final DiffLine l in h.lines) {
        final Color bg = l.kind == DiffLineKind.add
            ? colors.diffAdd.withValues(alpha: 0.22)
            : l.kind == DiffLineKind.remove
            ? colors.diffRemove.withValues(alpha: 0.22)
            : Colors.transparent;
        final Color fg = l.kind == DiffLineKind.add
            ? colors.success
            : l.kind == DiffLineKind.remove
            ? colors.danger
            : colors.textSecondary;
        rows.add(
          Container(
            color: bg,
            padding: const EdgeInsets.symmetric(horizontal: OcSpace.md),
            // Row with intrinsic width inside a horizontal scroll view:
            // long code lines scroll sideways instead of wrapping (which
            // broke the +/- gutter alignment) — same behaviour as CodeBlock.
            child: Row(
              children: <Widget>[
                SizedBox(
                  width: 14,
                  child: Text(
                    l.kind == DiffLineKind.add
                        ? '+'
                        : l.kind == DiffLineKind.remove
                        ? '-'
                        : ' ',
                    style: mono.copyWith(color: fg, fontSize: 11),
                  ),
                ),
                Text(
                  l.text,
                  style: mono.copyWith(color: colors.textPrimary, fontSize: 12),
                ),
              ],
            ),
          ),
        );
      }
    }
    // Horizontal scroll around the intrinsic-width rows (OC-033).
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: rows,
      ),
    );
  }
}

class _SideBySide extends StatelessWidget {
  const _SideBySide({required this.hunks, required this.colors});
  final List<DiffHunk> hunks;
  final OcColors colors;

  @override
  Widget build(BuildContext context) {
    final TextStyle mono = OcType.mono(
      brightness: colors.brightness,
      size: 11.5,
      height: 1.5,
    );
    final List<Widget> rows = <Widget>[];
    for (final DiffHunk h in hunks) {
      // Pair removals/additions greedily, keep contexts aligned.
      final List<DiffLine> lines = h.lines;
      int i = 0;
      while (i < lines.length) {
        final DiffLine l = lines[i];
        if (l.kind == DiffLineKind.context) {
          rows.add(_pair(l, l, mono));
          i++;
        } else if (l.kind == DiffLineKind.remove) {
          final DiffLine? next =
              (i + 1 < lines.length && lines[i + 1].kind == DiffLineKind.add)
              ? lines[i + 1]
              : null;
          rows.add(_pair(l, next, mono));
          i += next != null ? 2 : 1;
        } else {
          rows.add(_pair(null, l, mono));
          i++;
        }
      }
    }
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: rows,
      ),
    );
  }

  Widget _pair(DiffLine? left, DiffLine? right, TextStyle mono) {
    Widget cell(DiffLine? l, Color tint, Color marker) {
      return Expanded(
        child: Container(
          color: l == null ? Colors.transparent : tint,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Text(
            l == null ? '' : l.text,
            style: mono.copyWith(color: colors.textPrimary),
            maxLines: 20,
            overflow: TextOverflow.clip,
          ),
        ),
      );
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        cell(
          left,
          left?.kind == DiffLineKind.remove
              ? colors.diffRemove.withValues(alpha: 0.22)
              : Colors.transparent,
          colors.danger,
        ),
        Container(width: 1, color: colors.border),
        cell(
          right,
          right?.kind == DiffLineKind.add
              ? colors.diffAdd.withValues(alpha: 0.22)
              : Colors.transparent,
          colors.success,
        ),
      ],
    );
  }
}
