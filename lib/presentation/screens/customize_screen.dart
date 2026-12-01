/// Skills and plugin catalog backed by the Codex app-server JSON-RPC API.
library;

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../application/providers.dart';
import '../../core/codex/codex_client.dart';
import '../../core/customize/customize_repository.dart';
import '../../core/runtime/rootfs_installer.dart';
import '../../core/runtime/runtime_manager.dart';
import '../../design_system/oc_dimens.dart';
import '../../design_system/oc_palette.dart';
import '../../design_system/theme.dart';
import '../../l10n/app_strings.dart';

class CustomizeScreen extends ConsumerStatefulWidget {
  const CustomizeScreen({super.key});

  @override
  ConsumerState<CustomizeScreen> createState() => _CustomizeScreenState();
}

class _CustomizeScreenState extends ConsumerState<CustomizeScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 2, vsync: this);
  final TextEditingController _skillSearch = TextEditingController();
  final TextEditingController _pluginSearch = TextEditingController();
  Timer? _searchDebounce;
  CustomizeRepository? _repository;
  bool _busy = false;
  bool _searching = false;
  int _searchSequence = 0;
  String? _error;
  String _skillQuery = '';
  String _pluginQuery = '';

  @override
  void initState() {
    super.initState();
    Future<void>.microtask(_loadIfConnected);
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _tabs.dispose();
    _skillSearch.dispose();
    _pluginSearch.dispose();
    super.dispose();
  }

  Future<void> _loadIfConnected() async {
    final client = ref.read(runtimeProvider.notifier).client;
    if (client?.connected == true) await _load(client!);
  }

  Future<void> _connect() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final client = await ref.read(runtimeProvider.notifier).start();
      if (client == null || !client.connected) {
        throw StateError('O ambiente Codex não conectou.');
      }
      await _load(client);
    } catch (error) {
      if (mounted) setState(() => _error = 'Falha ao conectar: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _loadIfConnectedAndRefresh() async {
    final client = ref.read(runtimeProvider.notifier).client;
    if (client?.connected != true) {
      await _connect();
      return;
    }
    await _load(client!);
  }

  Future<void> _load(CodexClient client) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final base = await resolveRuntimeBaseDir();
      final repository = CustomizeRepository(
        client: client,
        rootfs: RootfsInstaller(base).rootfs,
      );
      await repository.refresh();
      if (!mounted) return;
      setState(() {
        _repository = repository;
        _error = repository.diagnostic;
      });
    } catch (error) {
      if (mounted) {
        setState(() => _error = 'Não foi possível carregar Customize: $error');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _onPluginQuery(String query) {
    final int sequence = ++_searchSequence;
    setState(() {
      _pluginQuery = query;
      _searching = query.trim().isNotEmpty;
    });
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 400), () async {
      final CustomizeRepository? repository = _repository;
      if (repository == null || query.trim().isEmpty) {
        if (mounted && sequence == _searchSequence) {
          setState(() => _searching = false);
        }
        return;
      }
      try {
        await repository.searchPlugins(query, sequence: sequence);
        if (mounted && sequence == _searchSequence) {
          setState(() => _error = null);
        }
      } catch (error) {
        if (mounted && sequence == _searchSequence) {
          setState(
            () => _error = 'Busca de plugins indisponível neste Codex: $error',
          );
        }
      } finally {
        if (mounted && sequence == _searchSequence) {
          setState(() => _searching = false);
        }
      }
    });
  }

  Future<void> _install(CustomizePlugin plugin) async {
    final CustomizeRepository? repository = _repository;
    if (repository == null) return;
    setState(() => _busy = true);
    try {
      await repository.install(plugin);
      if (_pluginQuery.trim().isNotEmpty) {
        await repository.searchPlugins(_pluginQuery, sequence: _searchSequence);
      }
      if (mounted) {
        setState(() {
          _error = repository.diagnostic;
          _pluginQuery = _pluginSearch.text;
        });
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('${plugin.title} instalado')));
      }
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = 'Não foi possível instalar ${plugin.title}: $error',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _uninstall(CustomizePlugin plugin) async {
    final CustomizeRepository? repository = _repository;
    if (repository == null) return;
    // Destructive action: confirm before removing (a single tap used to
    // uninstall silently).
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: Text(ctx.s.uninstallConfirmTitle),
        content: Text(ctx.s.uninstallConfirmBody(plugin.title)),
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
            child: Text(ctx.s.remove),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    setState(() => _busy = true);
    try {
      await repository.uninstall(plugin);
      if (_pluginQuery.trim().isNotEmpty) {
        await repository.searchPlugins(_pluginQuery, sequence: _searchSequence);
      }
      if (mounted) setState(() => _error = repository.diagnostic);
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = 'Não foi possível remover ${plugin.title}: $error',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _toggleSkill(CustomizeSkill skill, bool value) async {
    final CustomizeRepository? repository = _repository;
    if (repository == null) return;
    setState(() => _busy = true);
    try {
      await repository.setSkillEnabled(skill, value);
      if (mounted) setState(() => _error = null);
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final OcColors colors = context.oc;
    final CustomizeRepository? repository = _repository;
    return Scaffold(
      backgroundColor: colors.background,
      body: SafeArea(
        child: Column(
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(
                OcSpace.lg,
                OcSpace.lg,
                OcSpace.lg,
                OcSpace.sm,
              ),
              child: Row(
                children: <Widget>[
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: colors.accentContainer,
                      borderRadius: BorderRadius.circular(OcRadius.md),
                    ),
                    child: Icon(Icons.tune_rounded, color: colors.accent),
                  ),
                  const SizedBox(width: OcSpace.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          'Customize',
                          style: Theme.of(context).textTheme.headlineSmall,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Plugins, skills e ferramentas do seu ambiente Codex',
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: colors.textSecondary),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Atualizar catálogo',
                    onPressed: _busy ? null : _loadIfConnectedAndRefresh,
                    icon: const Icon(Icons.refresh_rounded),
                  ),
                ],
              ),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: OcSpace.lg),
                child: _Notice(message: _error!, color: colors),
              ),
            if (repository == null)
              Expanded(
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(OcSpace.xl),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Icon(
                          Icons.hub_outlined,
                          size: 42,
                          color: colors.textTertiary,
                        ),
                        const SizedBox(height: OcSpace.md),
                        Text(
                          'Conecte o ambiente para ver plugins e skills',
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: OcSpace.sm),
                        Text(
                          'O catálogo é consultado pelo Codex app-server instalado no runtime.',
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: colors.textSecondary),
                        ),
                        const SizedBox(height: OcSpace.lg),
                        FilledButton.icon(
                          onPressed: _busy ? null : _connect,
                          icon: _busy
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.power_settings_new_rounded),
                          label: Text(
                            _busy ? 'Conectando…' : 'Conectar ambiente',
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              )
            else ...<Widget>[
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: OcSpace.lg),
                child: TabBar(
                  controller: _tabs,
                  tabs: const <Widget>[
                    Tab(icon: Icon(Icons.extension_outlined), text: 'Plugins'),
                    Tab(
                      icon: Icon(Icons.auto_awesome_outlined),
                      text: 'Skills',
                    ),
                  ],
                ),
              ),
              Expanded(
                child: TabBarView(
                  controller: _tabs,
                  children: <Widget>[
                    _pluginsPane(repository, colors),
                    _skillsPane(repository, colors),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _pluginsPane(CustomizeRepository repository, OcColors colors) {
    final bool searching = _pluginQuery.trim().isNotEmpty;
    final List<CustomizePlugin> rows = searching
        ? repository.searchResults
        : repository.plugins;
    return Column(
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(
            OcSpace.lg,
            OcSpace.md,
            OcSpace.lg,
            OcSpace.sm,
          ),
          child: TextField(
            controller: _pluginSearch,
            onChanged: _onPluginQuery,
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search_rounded),
              hintText: 'Pesquisar plugins',
              suffixIcon: _pluginQuery.isEmpty
                  ? null
                  : IconButton(
                      onPressed: () {
                        _pluginSearch.clear();
                        _onPluginQuery('');
                      },
                      icon: const Icon(Icons.close_rounded),
                    ),
            ),
          ),
        ),
        if (_busy || _searching) const LinearProgressIndicator(minHeight: 2),
        Expanded(
          child: rows.isEmpty
              ? _EmptyState(
                  icon: Icons.extension_outlined,
                  title: searching
                      ? 'Nenhum plugin encontrado'
                      : 'Catálogo vazio',
                  message: searching
                      ? 'Tente outro termo ou confira sua conexão com o Codex.'
                      : 'Atualize a lista ou pesquise plugins do catálogo remoto.',
                  color: colors,
                )
              : ListView.separated(
                  padding: const EdgeInsets.all(OcSpace.lg),
                  itemCount: rows.length,
                  separatorBuilder: (_, _) =>
                      const SizedBox(height: OcSpace.sm),
                  itemBuilder: (BuildContext context, int index) {
                    final CustomizePlugin plugin = rows[index];
                    return _PluginCard(
                      plugin: plugin,
                      busy: _busy,
                      colors: colors,
                      onInstall: () => _install(plugin),
                      onUninstall: () => _uninstall(plugin),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _skillsPane(CustomizeRepository repository, OcColors colors) {
    final String query = _skillQuery.toLowerCase().trim();
    final List<CustomizeSkill> rows = repository.skills.where((
      CustomizeSkill skill,
    ) {
      return query.isEmpty ||
          '${skill.title} ${skill.description} ${skill.name}'
              .toLowerCase()
              .contains(query);
    }).toList();
    return Column(
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(
            OcSpace.lg,
            OcSpace.md,
            OcSpace.lg,
            OcSpace.sm,
          ),
          child: TextField(
            controller: _skillSearch,
            onChanged: (String value) => setState(() => _skillQuery = value),
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search_rounded),
              hintText: 'Pesquisar skills instaladas',
            ),
          ),
        ),
        if (repository.skillsFromDisk)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: OcSpace.lg),
            child: _Notice(
              message: 'Lista lida do disco. Este Codex não oferece skills/config/write; os controles ficam somente para leitura.',
              color: colors,
            ),
          ),
        if (_busy || _searching) const LinearProgressIndicator(minHeight: 2),
        Expanded(
          child: rows.isEmpty
              ? _EmptyState(
                  icon: Icons.auto_awesome_outlined,
                  title: query.isEmpty
                      ? 'Nenhuma skill instalada'
                      : 'Nenhuma skill encontrada',
                  message: 'Skills podem vir de plugins ou de arquivos SKILL.md no ambiente.',
                  color: colors,
                )
              : ListView.separated(
                  padding: const EdgeInsets.all(OcSpace.lg),
                  itemCount: rows.length,
                  separatorBuilder: (_, _) =>
                      const SizedBox(height: OcSpace.sm),
                  itemBuilder: (BuildContext context, int index) {
                    final CustomizeSkill skill = rows[index];
                    return _SkillCard(
                      skill: skill,
                      readOnly: repository.skillsFromDisk || skill.path == null,
                      busy: _busy,
                      colors: colors,
                      onChanged: (bool value) => _toggleSkill(skill, value),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

class _PluginCard extends StatelessWidget {
  const _PluginCard({
    required this.plugin,
    required this.busy,
    required this.colors,
    required this.onInstall,
    required this.onUninstall,
  });

  final CustomizePlugin plugin;
  final bool busy;
  final OcColors colors;
  final VoidCallback onInstall;
  final VoidCallback onUninstall;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(OcSpace.md),
    decoration: BoxDecoration(
      color: colors.surface,
      borderRadius: BorderRadius.circular(OcRadius.lg),
      border: Border.all(color: colors.border),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            Icon(Icons.extension_rounded, color: colors.accent, size: 20),
            const SizedBox(width: OcSpace.sm),
            Expanded(
              child: Text(
                plugin.title,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            if (plugin.installed)
              Icon(Icons.check_circle_rounded, size: 18, color: colors.success),
          ],
        ),
        if (plugin.description?.isNotEmpty == true) ...<Widget>[
          const SizedBox(height: OcSpace.sm),
          Text(
            plugin.description!,
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: colors.textSecondary),
          ),
        ],
        const SizedBox(height: OcSpace.md),
        Row(
          children: <Widget>[
            Expanded(
              child: Text(
                plugin.marketplaceName.isEmpty
                    ? 'Catálogo Codex'
                    : plugin.marketplaceName,
                style: Theme.of(context).textTheme.labelSmall
                    ?.copyWith(color: colors.textTertiary),
              ),
            ),
            if (plugin.installed)
              OutlinedButton.icon(
                onPressed: busy ? null : onUninstall,
                icon: const Icon(Icons.delete_outline_rounded, size: 17),
                label: const Text('Remover'),
              )
            else if (plugin.canInstall)
              FilledButton.icon(
                onPressed: busy ? null : onInstall,
                icon: const Icon(Icons.download_rounded, size: 17),
                label: const Text('Instalar'),
              )
            else
              const Chip(label: Text('Indisponível')),
          ],
        ),
      ],
    ),
  );
}

class _SkillCard extends StatelessWidget {
  const _SkillCard({
    required this.skill,
    required this.readOnly,
    required this.busy,
    required this.colors,
    required this.onChanged,
  });

  final CustomizeSkill skill;
  final bool readOnly;
  final bool busy;
  final OcColors colors;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(
      OcSpace.md,
      OcSpace.md,
      OcSpace.sm,
      OcSpace.md,
    ),
    decoration: BoxDecoration(
      color: colors.surface,
      borderRadius: BorderRadius.circular(OcRadius.lg),
      border: Border.all(color: colors.border),
    ),
    child: Row(
      children: <Widget>[
        Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            color: colors.accentContainer,
            borderRadius: BorderRadius.circular(OcRadius.md),
          ),
          child: Icon(
            Icons.auto_awesome_rounded,
            color: colors.accent,
            size: 19,
          ),
        ),
        const SizedBox(width: OcSpace.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Flexible(
                    child: Text(
                      skill.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                  ),
                  const SizedBox(width: OcSpace.xs),
                  _ScopeChip(scope: skill.scope, color: colors),
                ],
              ),
              if (skill.description.isNotEmpty) ...<Widget>[
                const SizedBox(height: OcSpace.xs),
                Text(
                  skill.description,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: colors.textSecondary),
                ),
              ],
            ],
          ),
        ),
        Switch.adaptive(
          value: skill.enabled,
          onChanged: readOnly || busy ? null : onChanged,
        ),
      ],
    ),
  );
}

class _ScopeChip extends StatelessWidget {
  const _ScopeChip({required this.scope, required this.color});
  final String scope;
  final OcColors color;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
    decoration: BoxDecoration(
      color: color.surfaceHigh,
      borderRadius: BorderRadius.circular(OcRadius.full),
    ),
    child: Text(
      scope.toUpperCase(),
      style: Theme.of(context).textTheme.labelSmall
          ?.copyWith(color: color.textTertiary, fontSize: 9),
    ),
  );
}

class _Notice extends StatelessWidget {
  const _Notice({required this.message, required this.color});
  final String message;
  final OcColors color;
  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    margin: const EdgeInsets.only(top: OcSpace.sm),
    padding: const EdgeInsets.all(OcSpace.md),
    decoration: BoxDecoration(
      color: color.warning.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(OcRadius.md),
      border: Border.all(color: color.warning.withValues(alpha: 0.35)),
    ),
    child: Text(
      message,
      style: Theme.of(context).textTheme.bodySmall
          ?.copyWith(color: color.textPrimary),
    ),
  );
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({
    required this.icon,
    required this.title,
    required this.message,
    required this.color,
  });
  final IconData icon;
  final String title;
  final String message;
  final OcColors color;
  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(OcSpace.xl),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(icon, size: 40, color: color.textTertiary),
          const SizedBox(height: OcSpace.md),
          Text(
            title,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: OcSpace.xs),
          Text(
            message,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: color.textSecondary),
          ),
        ],
      ),
    ),
  );
}
