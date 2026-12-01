/// ApprovalSheet: bottom sheet for exec/patch approvals with command preview,
/// diff preview and once/session/deny options.
library;

import 'package:material_ui/material_ui.dart';

import '../../core/codex/wire_types.dart';
import '../../core/openai_compat/unified_diff.dart';
import '../../design_system/oc_dimens.dart';
import '../../design_system/oc_palette.dart';
import '../../design_system/oc_typography.dart';
import '../../design_system/theme.dart';
import '../../l10n/app_strings.dart';

class ApprovalSheet extends StatelessWidget {
  const ApprovalSheet({
    super.key,
    required this.request,
    required this.onDecision,
  });

  final ApprovalRequest request;
  final void Function(String decision, {bool forSession}) onDecision;

  @override
  Widget build(BuildContext context) {
    final OcColors c = context.oc;
    final ThemeData theme = Theme.of(context);
    final List<FileDiff> diffs = <FileDiff>[];
    for (final FileChangeEntry change in request.changes) {
      final String diff = change.diff ?? '';
      if (diff.isNotEmpty) diffs.addAll(parseUnifiedDiff(diff));
    }
    final bool isPatch = request.titleKind == ApprovalTitleKind.fileChange;

    return SafeArea(
      // The sheet is presented with useSafeArea: true; this inner SafeArea
      // (top:false) guards direct uses as well. The three action buttons
      // (approve/always/deny) must stay above the gesture navigation bar.
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          OcSpace.lg,
          0,
          OcSpace.lg,
          OcSpace.lg,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                Icon(
                  isPatch ? Icons.edit_note_rounded : Icons.terminal_rounded,
                  size: 18,
                  color: c.accent,
                ),
                const SizedBox(width: 8),
                Text(
                  isPatch ? context.s.fileChange : context.s.command,
                  style: theme.textTheme.titleMedium,
                ),
                const Spacer(),
                Text(
                  request.kind,
                  style: OcType.monoChip(
                    brightness: c.brightness,
                    size: 10,
                    color: c.textTertiary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: OcSpace.md),
            if (request.reason != null && request.reason!.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: OcSpace.sm),
                child: Text(
                  request.reason!,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: c.textSecondary,
                  ),
                ),
              ),
            Container(
              padding: const EdgeInsets.all(OcSpace.md),
              decoration: BoxDecoration(
                color: c.codeBackground,
                borderRadius: BorderRadius.circular(OcRadius.md),
                border: Border.all(color: c.border),
              ),
              constraints: const BoxConstraints(maxHeight: 260),
              child: SingleChildScrollView(
                child: diffs.isNotEmpty
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          for (final FileDiff d in diffs)
                            Padding(
                              padding: const EdgeInsets.only(
                                bottom: OcSpace.sm,
                              ),
                              child: _RawDiff(d: d, colors: c),
                            ),
                        ],
                      )
                    : SelectableText(
                        request.command,
                        style: OcType.mono(
                          brightness: c.brightness,
                          color: c.textPrimary,
                          size: 12.5,
                        ),
                      ),
              ),
            ),
            const SizedBox(height: OcSpace.lg),
            FilledButton.icon(
              icon: const Icon(Icons.check_rounded, size: 18),
              label: Text(context.s.approve),
              onPressed: () => onDecision('accept'),
            ),
            const SizedBox(height: OcSpace.sm),
            OutlinedButton.icon(
              icon: const Icon(Icons.repeat_rounded, size: 18),
              label: Text(context.s.approveAlways),
              onPressed: () => onDecision('accept', forSession: true),
            ),
            const SizedBox(height: OcSpace.sm),
            TextButton.icon(
              icon: Icon(Icons.close_rounded, size: 18, color: c.danger),
              label: Text(context.s.decline, style: TextStyle(color: c.danger)),
              onPressed: () => onDecision('decline'),
            ),
          ],
        ),
      ),
    );
  }
}

class _RawDiff extends StatelessWidget {
  const _RawDiff({required this.d, required this.colors});
  final FileDiff d;
  final OcColors colors;

  @override
  Widget build(BuildContext context) {
    final TextStyle mono = OcType.mono(
      brightness: colors.brightness,
      size: 11,
      height: 1.5,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          d.displayPath,
          style: OcType.monoChip(brightness: colors.brightness, size: 11),
        ),
        const SizedBox(height: 4),
        for (final DiffHunk h in d.hunks)
          for (final DiffLine l in h.lines)
            Text(
              (l.kind == DiffLineKind.add
                      ? '+ '
                      : l.kind == DiffLineKind.remove
                      ? '- '
                      : '  ') +
                  l.text,
              style: mono.copyWith(
                color: l.kind == DiffLineKind.add
                    ? colors.success
                    : l.kind == DiffLineKind.remove
                    ? colors.danger
                    : colors.textSecondary,
              ),
            ),
      ],
    );
  }
}
