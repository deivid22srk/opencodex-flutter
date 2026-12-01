/// MCP servers screen: list, add, toggle, probe, remove.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../application/providers.dart';
import '../../design_system/oc_dimens.dart';
import '../../design_system/oc_palette.dart';
import '../../design_system/oc_typography.dart';
import '../../design_system/theme.dart';
import '../../l10n/app_strings.dart';

class McpScreen extends ConsumerWidget {
  const McpScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final OcColors c = context.oc;
    final AppStrings s = context.s;
    final AsyncValue<McpState> async = ref.watch(mcpProvider);
    final McpState state =
        async.value ?? const McpState(servers: [], toolCounts: {});

    return Scaffold(
      backgroundColor: c.background,
      body: ListView(
        padding: const EdgeInsets.all(OcSpace.lg),
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  s.mcp,
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
              ),
              FilledButton.icon(
                icon: const Icon(Icons.add_rounded, size: 18),
                label: Text(s.addServer),
                onPressed: () => _addDialog(context, ref),
              ),
            ],
          ),
          const SizedBox(height: OcSpace.sm),
          Text(
            'Servidores MCP via HTTP (streamable). Stdio não é suportado dentro do app — '
            'use um túnel HTTP ou rode no provedor.',
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: c.textSecondary),
          ),
          const SizedBox(height: OcSpace.lg),
          if (state.servers.isEmpty)
            Container(
              padding: const EdgeInsets.all(OcSpace.xl),
              decoration: BoxDecoration(
                color: c.surface,
                borderRadius: BorderRadius.circular(OcRadius.lg),
                border: Border.all(color: c.border),
              ),
              child: Center(
                child: Text(
                  'Nenhum servidor MCP configurado',
                  style: Theme.of(context).textTheme.bodyMedium
                      ?.copyWith(color: c.textSecondary),
                ),
              ),
            )
          else
            for (final server in state.servers)
              Container(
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
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            server.name,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ),
                        Switch(
                          value: server.enabled,
                          onChanged: (bool v) => ref
                              .read(mcpProvider.notifier)
                              .toggleServer(server.id, v),
                        ),
                        IconButton(
                          tooltip: 'Remover servidor',
                          icon: Icon(
                            Icons.delete_outline_rounded,
                            size: 18,
                            color: c.danger,
                          ),
                          onPressed: () => ref
                              .read(mcpProvider.notifier)
                              .removeServer(server.id),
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
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: <Widget>[
                        OutlinedButton(
                          onPressed: () => ref
                              .read(mcpProvider.notifier)
                              .probeServer(server.id),
                          child: Text(
                            'Verificar',
                            style: Theme.of(context).textTheme.labelMedium,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          state.toolCounts[server.id] ?? '',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
        ],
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
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            TextField(
              controller: nameCtrl,
              decoration: InputDecoration(hintText: context.s.serverName),
            ),
            const SizedBox(height: OcSpace.sm),
            TextField(
              controller: urlCtrl,
              decoration: InputDecoration(hintText: context.s.serverUrl),
              keyboardType: TextInputType.url,
            ),
          ],
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(context.s.cancel),
          ),
          FilledButton(
            onPressed: () {
              if (nameCtrl.text.trim().isEmpty || urlCtrl.text.trim().isEmpty)
                return;
              ref
                  .read(mcpProvider.notifier)
                  .addServer(nameCtrl.text.trim(), urlCtrl.text.trim());
              Navigator.of(ctx).pop();
            },
            child: Text(context.s.save),
          ),
        ],
      ),
    );
  }
}
