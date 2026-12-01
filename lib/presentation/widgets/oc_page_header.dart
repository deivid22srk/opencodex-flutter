/// Unified page header for shell screens (OC-052): replaces the 7 ad-hoc
/// header patterns (hero card, icon+text, bare Text, nested AppBar…) with one
/// component so every page starts with the same rhythm.
library;

import 'package:material_ui/material_ui.dart';

import '../../design_system/oc_dimens.dart';
import '../../design_system/oc_palette.dart';
import '../../design_system/theme.dart';

class OcPageHeader extends StatelessWidget {
  const OcPageHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.actions = const <Widget>[],
  });

  final String title;
  final String? subtitle;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final OcColors c = context.oc;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        OcSpace.lg,
        OcSpace.lg,
        OcSpace.lg,
        OcSpace.sm,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  title,
                  style: Theme.of(context).textTheme.headlineSmall,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              ...actions,
            ],
          ),
          if (subtitle != null) ...<Widget>[
            const SizedBox(height: OcSpace.xs),
            Text(
              subtitle!,
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: c.textSecondary),
            ),
          ],
        ],
      ),
    );
  }
}
