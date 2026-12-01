/// Small shared widgets: EmptyState, StatusChip, SectionHeader, SettingsTile,
/// ThreadTile.
library;

import 'package:material_ui/material_ui.dart';

import '../../design_system/oc_dimens.dart';
import '../../design_system/oc_palette.dart';
import '../../design_system/theme.dart';
import '../../l10n/app_strings.dart';

class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.title,
    required this.body,
    this.icon,
    this.action,
  });

  final String title;
  final String body;
  final Widget? icon;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(OcSpace.xxl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            ?icon,
            const SizedBox(height: OcSpace.lg),
            Text(
              title,
              style: theme.textTheme.headlineSmall,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: OcSpace.sm),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Text(
                body,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
                textAlign: TextAlign.center,
              ),
            ),
            if (action != null) ...<Widget>[
              const SizedBox(height: OcSpace.lg),
              action!,
            ],
          ],
        ),
      ),
    );
  }
}

class StatusChip extends StatelessWidget {
  const StatusChip({
    super.key,
    required this.label,
    this.color,
    this.dot = true,
    this.onTap,
  });

  final String label;
  final Color? color;
  final bool dot;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final OcColors c = context.oc;
    final Color accent = color ?? c.accent;
    return Material(
      color: c.surfaceHigh,
      borderRadius: BorderRadius.circular(OcRadius.sm),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(OcRadius.sm),
        child: Container(
          // Tap target ≥ 40dp when interactive (OC-028).
          constraints: BoxConstraints(minHeight: onTap != null ? 40 : 0),
          alignment: onTap != null ? Alignment.center : null,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              if (dot) ...<Widget>[
                Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    color: accent,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 6),
              ],
              Text(
                label,
                style: Theme.of(context).textTheme.labelMedium
                    ?.copyWith(color: c.textPrimary, letterSpacing: 0.1),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class SectionHeader extends StatelessWidget {
  const SectionHeader({
    super.key,
    required this.title,
    this.trailing,
    this.padding,
  });
  final String title;
  final Widget? trailing;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    final OcColors c = context.oc;
    return Padding(
      padding:
          padding ??
          const EdgeInsets.fromLTRB(
            OcSpace.lg,
            OcSpace.xl,
            OcSpace.lg,
            OcSpace.sm,
          ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Text(
              title.toUpperCase(),
              style: Theme.of(context).textTheme.labelSmall
                  ?.copyWith(color: c.textTertiary, letterSpacing: 1.1),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

class SettingsTile extends StatelessWidget {
  const SettingsTile({
    super.key,
    required this.title,
    this.subtitle,
    this.icon,
    this.trailing,
    this.onTap,
    this.danger = false,
  });

  final String title;
  final String? subtitle;
  final IconData? icon;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final OcColors c = context.oc;
    return ListTile(
      onTap: onTap,
      leading: icon != null
          ? Icon(icon, size: 21, color: danger ? c.danger : c.textSecondary)
          : null,
      title: Text(
        title,
        style: Theme.of(context).textTheme.bodyLarge
            ?.copyWith(color: danger ? c.danger : c.textPrimary),
      ),
      subtitle: subtitle != null
          ? Text(
              subtitle!,
              style: Theme.of(context).textTheme.bodySmall,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            )
          : null,
      trailing: trailing,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(OcRadius.md),
      ),
    );
  }
}

class ThreadTile extends StatelessWidget {
  const ThreadTile({
    super.key,
    required this.title,
    required this.subtitle,
    this.onTap,
    this.onLongPress,
    this.trailing,
    this.selected = false,
  });

  final String title;
  final String subtitle;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final Widget? trailing;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final OcColors c = context.oc;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: OcSpace.sm),
      child: Material(
        color: selected ? c.accentContainer : Colors.transparent,
        borderRadius: BorderRadius.circular(OcRadius.md),
        child: InkWell(
          onTap: onTap,
          onLongPress: onLongPress,
          borderRadius: BorderRadius.circular(OcRadius.md),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: OcSpace.md,
              vertical: 10,
            ),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        title,
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          color: c.textPrimary,
                          fontWeight: FontWeight.w600,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: Theme.of(context).textTheme.bodySmall,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                ?trailing,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Shimmering placeholder rows shown while the thread list loads, so the Home
/// never flashes an empty state before the first `thread/list` returns.
class SkeletonThreadList extends StatefulWidget {
  const SkeletonThreadList({super.key, this.rows = 6});
  final int rows;

  @override
  State<SkeletonThreadList> createState() => _SkeletonThreadListState();
}

class _SkeletonThreadListState extends State<SkeletonThreadList>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: OcMotion.shimmer,
  )..repeat(reverse: true);

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final OcColors c = context.oc;
    return Semantics(
      label: context.s.skeletonLoading,
      child: AnimatedBuilder(
        animation: _ctrl,
        builder: (BuildContext context, Widget? child) {
          final double alpha = 0.25 + 0.35 * _ctrl.value;
          return ListView.builder(
            physics: const NeverScrollableScrollPhysics(),
            padding: const EdgeInsets.symmetric(horizontal: OcSpace.sm),
            itemCount: widget.rows,
            itemBuilder: (BuildContext context, int index) => Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Row(
                children: <Widget>[
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: c.surfaceHigh.withValues(alpha: alpha),
                      borderRadius: BorderRadius.circular(OcRadius.sm),
                    ),
                  ),
                  const SizedBox(width: OcSpace.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Container(
                          height: 12,
                          width: double.infinity,
                          decoration: BoxDecoration(
                            color: c.surfaceHigh.withValues(alpha: alpha),
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                        const SizedBox(height: 8),
                        FractionallySizedBox(
                          widthFactor: 0.4,
                          child: Container(
                            height: 10,
                            decoration: BoxDecoration(
                              color: c.surfaceHigh.withValues(alpha: alpha),
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
