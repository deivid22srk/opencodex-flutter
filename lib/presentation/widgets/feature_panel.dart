/// Feature panel — port of the original `FeaturePanelSheet` ("Recursos do
/// Codex"): models, security (approval/sandbox), threads, files and status
/// tabs over the REAL app-server methods (model/list, config/read,
/// config/batchWrite, thread/*, fuzzyFileSearch, account/rateLimits/read).
library;

import 'dart:async';

import 'package:logger/logger.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../application/providers.dart';
import '../../core/codex/codex_client.dart';
import '../../core/codex/wire_types.dart';
import '../../design_system/oc_dimens.dart';
import '../../design_system/oc_typography.dart';
import '../../design_system/oc_palette.dart';
import '../../l10n/app_strings.dart';
import '../../router.dart';
import '../../design_system/theme.dart';

part 'feature_panel/models_tab.dart';
part 'feature_panel/security_tab.dart';
part 'feature_panel/threads_tab.dart';
part 'feature_panel/files_tab.dart';
part 'feature_panel/status_tab.dart';

/// Opens the Codex feature panel from anywhere.
Future<void> showFeaturePanel(
  BuildContext context, {
  TextEditingController? composerController,
  int initialTab = 0,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (BuildContext ctx) => FeaturePanel(
      composerController: composerController,
      initialTab: initialTab,
    ),
  );
}

class FeaturePanel extends ConsumerStatefulWidget {
  const FeaturePanel({super.key, this.composerController, this.initialTab = 0});

  /// When provided, picking a file inserts an `@path` mention into the chat
  /// composer (same behavior as the original `pickFile`).
  final TextEditingController? composerController;
  final int initialTab;

  @override
  ConsumerState<FeaturePanel> createState() => _FeaturePanelState();
}

class _FeaturePanelState extends ConsumerState<FeaturePanel>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(
    length: 5,
    vsync: this,
    initialIndex: widget.initialTab.clamp(0, 4),
  );

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  Future<CodexClient?> _ensureClient() async {
    // start() may throw (auto-install failed, no network…) — the panel is
    // interactive UI, so degrade to null instead of an unhandled exception.
    try {
      return await ref.read(runtimeProvider.notifier).start();
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final OcColors c = context.oc;
    final AppStrings s = context.s;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.85,
        child: Column(
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(
                OcSpace.lg,
                OcSpace.md,
                OcSpace.lg,
                0,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          s.featurePanelTitle,
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                      ),
                      IconButton(
                        tooltip: context.s.close,
                        icon: const Icon(Icons.close_rounded, size: 20),
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                    ],
                  ),
                  Text(
                    context.s.panelSubtitle,
                    style: Theme.of(context).textTheme.labelSmall
                        ?.copyWith(color: c.textSecondary),
                  ),
                  const SizedBox(height: OcSpace.sm),
                  TabBar(
                    controller: _tabs,
                    isScrollable: true,
                    tabAlignment: TabAlignment.start,
                    tabs: <Tab>[
                      Tab(text: s.panelTabModels),
                      Tab(text: s.panelTabSecurity),
                      Tab(text: s.panelTabThreads),
                      Tab(text: s.panelTabFiles),
                      Tab(text: s.panelTabStatus),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: OcSpace.sm),
            Expanded(
              child: TabBarView(
                controller: _tabs,
                children: <Widget>[
                  _ModelsTab(ensureClient: _ensureClient),
                  _SecurityTab(ensureClient: _ensureClient),
                  _ThreadsTab(ensureClient: _ensureClient),
                  _FilesTab(
                    ensureClient: _ensureClient,
                    composerController: widget.composerController,
                  ),
                  _StatusTab(ensureClient: _ensureClient),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Shared small pieces
// ---------------------------------------------------------------------------

class _PanelError extends StatelessWidget {
  const _PanelError({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final OcColors c = context.oc;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(OcSpace.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(Icons.error_outline_rounded, color: c.danger),
            const SizedBox(height: OcSpace.sm),
            Text(
              message,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: c.textSecondary),
            ),
            const SizedBox(height: OcSpace.md),
            OutlinedButton(onPressed: onRetry, child: Text(context.s.retry)),
          ],
        ),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty(this.message);
  final String message;

  @override
  Widget build(BuildContext context) {
    final OcColors c = context.oc;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(OcSpace.lg),
        child: Text(
          message,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodySmall
              ?.copyWith(color: c.textSecondary),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Models tab
// ---------------------------------------------------------------------------

class _ModelInfo {
  _ModelInfo.fromJson(Map<String, dynamic> json)
    : id = (json['id'] ?? '') as String,
      displayName = (json['displayName'] ?? json['id'] ?? '') as String,
      isDefault = json['isDefault'] == true,
      defaultEffort = json['defaultReasoningEffort'] is String
          ? json['defaultReasoningEffort'] as String
          : null,
      efforts = _parseEfforts(json['supportedReasoningEfforts']);

  static List<String> _parseEfforts(Object? raw) {
    if (raw is! List) return const <String>[];
    return raw
        .map<String>((dynamic e) {
          if (e is String) return e;
          if (e is Map) return (e['reasoningEffort'] ?? '') as String;
          return '';
        })
        .where((String s) => s.isNotEmpty)
        .toList();
  }

  final String id;
  final String displayName;
  final bool isDefault;
  final String? defaultEffort;
  final List<String> efforts;
}
