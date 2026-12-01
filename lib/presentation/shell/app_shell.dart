/// Adaptive AppShell: drawer on compact, navigation rail on medium/wide.
/// The chat screen internally splits into a 3-pane layout on expanded widths.
library;

import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../../design_system/oc_dimens.dart';
import '../../design_system/oc_palette.dart';
import '../../design_system/theme.dart';
import '../../l10n/app_strings.dart';
import '../widgets/app_logo.dart';

class AppShell extends StatelessWidget {
  const AppShell({super.key, required this.child});

  final Widget child;

  static const List<_Dest> _dests = <_Dest>[
    _Dest('/', Icons.chat_bubble_outline_rounded),
    _Dest('/runtime', Icons.memory_rounded),
    _Dest('/files', Icons.folder_open_rounded),
    _Dest('/mcp', Icons.extension_rounded),
    _Dest('/settings', Icons.settings_outlined),
    _Dest('/customize', Icons.tune_rounded),
    _Dest('/features', Icons.science_outlined),
  ];

  @override
  Widget build(BuildContext context) {
    final OcColors c = context.oc;
    final String location = GoRouterState.of(context).matchedLocation;
    final bool compact = MediaQuery.sizeOf(context).width < 640;

    final int selectedIndex = _dests
        .indexWhere((_Dest d) {
          if (d.path == '/') {
            return location == '/' || location.startsWith('/chat');
          }
          return location.startsWith(d.path);
        })
        .clamp(0, _dests.length - 1);

    final List<_RailItem> items = <_RailItem>[
      _RailItem(context.s.homeTitle, Icons.chat_bubble_outline_rounded),
      _RailItem(context.s.runtime, Icons.memory_rounded),
      _RailItem(context.s.files, Icons.folder_open_rounded),
      _RailItem(context.s.mcp, Icons.extension_rounded),
      _RailItem(context.s.settings, Icons.settings_outlined),
      _RailItem('Customize', Icons.tune_rounded),
      _RailItem('Features', Icons.science_outlined),
    ];

    if (compact) {
      return Scaffold(
        drawer: Drawer(
          backgroundColor: c.surface,
          child: SafeArea(
            child: ListView(
              padding: const EdgeInsets.all(OcSpace.sm),
              children: <Widget>[
                const Padding(
                  padding: EdgeInsets.all(OcSpace.lg),
                  child: Row(
                    children: <Widget>[
                      AppLogo(size: 34),
                      SizedBox(width: OcSpace.md),
                      Text(
                        'OpenCodex',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 17,
                        ),
                      ),
                    ],
                  ),
                ),
                for (int i = 0; i < _dests.length; i++)
                  ListTile(
                    leading: Icon(
                      items[i].icon,
                      color: i == selectedIndex ? c.accent : c.textSecondary,
                    ),
                    title: Text(items[i].label),
                    selected: i == selectedIndex,
                    onTap: () {
                      Navigator.of(context).pop();
                      context.go(_dests[i].path);
                    },
                  ),
              ],
            ),
          ),
        ),
        appBar: AppBar(
          title: Row(
            children: <Widget>[
              const AppLogo(size: 30),
              const SizedBox(width: OcSpace.md),
              Text(items[selectedIndex].label),
            ],
          ),
          leading: Builder(
            builder: (BuildContext ctx) => IconButton(
              tooltip: 'Abrir menu',
              icon: const Icon(Icons.menu_rounded),
              onPressed: () => Scaffold.of(ctx).openDrawer(),
            ),
          ),
        ),
        body: child,
      );
    }

    return Scaffold(
      body: Row(
        children: <Widget>[
          SizedBox(
            width: 220,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    OcSpace.lg,
                    OcSpace.xl,
                    OcSpace.lg,
                    OcSpace.lg,
                  ),
                  child: Row(
                    children: <Widget>[
                      const AppLogo(size: 34),
                      const SizedBox(width: OcSpace.md),
                      Text(
                        'OpenCodex',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: OcSpace.md),
                  child: Column(
                    children: <Widget>[
                      for (int i = 0; i < _dests.length; i++)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: Material(
                            color: i == selectedIndex
                                ? c.accentContainer
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(OcRadius.md),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(OcRadius.md),
                              onTap: () => context.go(_dests[i].path),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: OcSpace.md,
                                  vertical: OcSpace.md,
                                ),
                                child: Row(
                                  children: <Widget>[
                                    Icon(
                                      items[i].icon,
                                      size: 19,
                                      color: i == selectedIndex
                                          ? c.accent
                                          : c.textSecondary,
                                    ),
                                    const SizedBox(width: OcSpace.md),
                                    Text(
                                      items[i].label,
                                      style: Theme.of(context)
                                          .textTheme
                                          .labelLarge
                                          ?.copyWith(
                                            color: i == selectedIndex
                                                ? c.accent
                                                : c.textSecondary,
                                          ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const Spacer(),
                Padding(
                  padding: const EdgeInsets.all(OcSpace.lg),
                  child: Text(
                    'v0.1.0',
                    style: Theme.of(context).textTheme.labelSmall,
                  ),
                ),
              ],
            ),
          ),
          VerticalDivider(width: 1, color: c.border),
          Expanded(child: child),
        ],
      ),
    );
  }
}

class _Dest {
  const _Dest(this.path, this.icon);
  final String path;
  final IconData icon;
}

class _RailItem {
  const _RailItem(this.label, this.icon);
  final String label;
  final IconData icon;
}
