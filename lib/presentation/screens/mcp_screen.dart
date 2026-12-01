/// MCP servers screen: list, add, toggle, probe, remove.
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../application/providers.dart';
import '../../core/config/mcp_client.dart';
import '../../design_system/oc_dimens.dart';
import '../../design_system/oc_palette.dart';
import '../../design_system/oc_typography.dart';
import '../../design_system/theme.dart';
import '../../l10n/app_strings.dart';
import '../widgets/oc_page_header.dart';

class McpScreen extends ConsumerWidget {
  const McpScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final OcColors c = context.oc;
    final AppStrings s = context.s;
    final AsyncValue<McpState> async = ref.watch(mcpProvider);
    final McpState? state = async.value;

    return Scaffold(
      backgroundColor: c.background,
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.only(bottom: OcSpace.lg),
          children: <Widget>[
            OcPageHeader(
              title: s.mcp,
              subtitle: s.mcpIntro,
              actions: <Widget>[
                FilledButton.icon(
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: Text(s.addServer),
                  onPressed: () => _addDialog(context, ref),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: OcSpace.lg),
              child: Column(
                children: <Widget>[
                  // Distinct loading / error / empty / data states: previously the
                  // AsyncValue was unwrapped with `?? const McpState(...)`, so while
                  // loading (or on error) the screen claimed "no servers configured".
                  if (async.isLoading)
                    _PanelCard(
                      colors: c,
                      child: Padding(
                        padding: const EdgeInsets.all(OcSpace.xl),
                        child: Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              const CircularProgressIndicator(),
                              const SizedBox(height: OcSpace.md),
                              Text(
                                s.loading,
                                style: Theme.of(context).textTheme.bodySmall
                                    ?.copyWith(color: c.textSecondary),
                              ),
                            ],
                          ),
                        ),
                      ),
                    )
                  else if (async.hasError)
                    _PanelCard(
                      colors: c,
                      child: Padding(
                        padding: const EdgeInsets.all(OcSpace.lg),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: <Widget>[
                            Icon(
                              Icons.error_outline_rounded,
                              size: 28,
                              color: c.danger,
                            ),
                            const SizedBox(height: OcSpace.md),
                            Text(
                              s.mcpLoadError,
                              style: Theme.of(context).textTheme.bodyMedium,
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: OcSpace.lg),
                            OutlinedButton.icon(
                              icon: const Icon(Icons.refresh_rounded, size: 18),
                              label: Text(s.retry),
                              onPressed: () => ref.invalidate(mcpProvider),
                            ),
                          ],
                        ),
                      ),
                    )
                  else if (state == null || state.servers.isEmpty)
                    _PanelCard(
                      colors: c,
                      child: Padding(
                        padding: const EdgeInsets.all(OcSpace.xl),
                        child: Center(
                          child: Text(
                            s.noMcpServers,
                            style: Theme.of(context).textTheme.bodyMedium
                                ?.copyWith(color: c.textSecondary),
                          ),
                        ),
                      ),
                    )
                  else
                    for (final server in state.servers)
                      _McpServerCard(server: server, state: state, colors: c),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _addDialog(BuildContext context, WidgetRef ref) async {
    final TextEditingController nameCtrl = TextEditingController();
    final TextEditingController urlCtrl = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: Text(context.s.addServer),
        content: ListBody(
          children: <Widget>[
            TextField(
              controller: nameCtrl,
              autofocus: true,
              decoration: InputDecoration(hintText: context.s.serverName),
            ),
            const SizedBox(height: OcSpace.sm),
            TextField(
              controller: urlCtrl,
              decoration: InputDecoration(hintText: context.s.serverUrl),
              keyboardType: TextInputType.url,
            ),
            // Silent early-return on save was invisible feedback; disabling
            // the save button makes the requirement explicit.
            ValueListenableBuilder<TextEditingValue>(
              valueListenable: nameCtrl,
              builder: (BuildContext ctx, TextEditingValue name, _) =>
                  ValueListenableBuilder<TextEditingValue>(
                    valueListenable: urlCtrl,
                    builder: (BuildContext ctx, TextEditingValue url, _) {
                      final bool valid =
                          name.text.trim().isNotEmpty &&
                          url.text.trim().isNotEmpty;
                      return Padding(
                        padding: const EdgeInsets.only(top: OcSpace.sm),
                        child: Text(
                          valid ? '' : context.s.mcpAddHint,
                          style: Theme.of(ctx).textTheme.labelSmall?.copyWith(
                            color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                          ),
                        ),
                      );
                    },
                  ),
            ),
          ],
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(context.s.cancel),
          ),
          ListenableBuilder(
            listenable: Listenable.merge(<Listenable>[nameCtrl, urlCtrl]),
            builder: (BuildContext ctx, _) {
              final bool valid =
                  nameCtrl.text.trim().isNotEmpty &&
                  urlCtrl.text.trim().isNotEmpty;
              return FilledButton(
                onPressed: valid
                    ? () {
                        ref
                            .read(mcpProvider.notifier)
                            .addServer(
                              nameCtrl.text.trim(),
                              urlCtrl.text.trim(),
                            );
                        Navigator.of(ctx).pop();
                      }
                    : null,
                child: Text(context.s.save),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _PanelCard extends StatelessWidget {
  const _PanelCard({required this.colors, required this.child});
  final OcColors colors;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(OcRadius.lg),
        border: Border.all(color: colors.border),
      ),
      child: child,
    );
  }
}

class _McpServerCard extends ConsumerWidget {
  const _McpServerCard({
    required this.server,
    required this.state,
    required this.colors,
  });

  final McpServerConfig server;
  final McpState state;
  final OcColors colors;

  Future<void> _confirmRemove(BuildContext context, WidgetRef ref) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: Text(ctx.s.removeServer),
        content: Text(ctx.s.removeServerBody(server.name)),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(ctx.s.cancel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: ctx.oc.danger,
              foregroundColor: ctx.oc.onAccent,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(ctx.s.delete),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await ref.read(mcpProvider.notifier).removeServer(server.id);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final OcColors c = context.oc;
    return Container(
      margin: const EdgeInsets.only(bottom: OcSpace.md),
      padding: const EdgeInsets.all(OcSpace.md),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(OcRadius.lg),
        border: Border.all(color: c.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(
                Icons.extension_rounded,
                size: 18,
                color: server.enabled ? c.accent : c.textTertiary,
              ),
              const SizedBox(width: OcSpace.sm),
              Expanded(
                child: Text(
                  server.name,
                  style: Theme.of(context).textTheme.titleMedium,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Switch(
                value: server.enabled,
                onChanged: (bool v) =>
                    ref.read(mcpProvider.notifier).toggleServer(server.id, v),
              ),
              IconButton(
                tooltip: context.s.removeServer,
                icon: Icon(
                  Icons.delete_outline_rounded,
                  size: 18,
                  color: c.danger,
                ),
                onPressed: () => _confirmRemove(context, ref),
              ),
            ],
          ),
          Text(
            server.url,
            style: OcType.monoChip(
              brightness: c.brightness,
              size: 11.5,
              color: c.textSecondary,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 6),
          Row(
            children: <Widget>[
              OutlinedButton(
                onPressed: () =>
                    ref.read(mcpProvider.notifier).probeServer(server.id),
                child: Text(
                  context.s.probe,
                  style: Theme.of(context).textTheme.labelMedium,
                ),
              ),
              const SizedBox(width: OcSpace.sm),
              Flexible(
                child: Text(
                  state.toolCounts[server.id] ?? '',
                  style: Theme.of(context).textTheme.bodySmall,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
