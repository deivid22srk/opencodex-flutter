/// Feature panel — port of the original `FeaturePanelSheet` ("Recursos do
/// Codex"): models, security (approval/sandbox), threads, files and status
/// tabs over the REAL app-server methods (model/list, config/read,
/// config/batchWrite, thread/*, fuzzyFileSearch, account/rateLimits/read).
library;

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../application/providers.dart';
import '../../core/codex/codex_client.dart';
import '../../core/codex/wire_types.dart';
import '../../design_system/oc_dimens.dart';
import '../../design_system/oc_palette.dart';
import '../../l10n/app_strings.dart';
import '../../router.dart';
import '../../design_system/theme.dart';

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
                        tooltip: 'Fechar',
                        icon: const Icon(Icons.close_rounded, size: 20),
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                    ],
                  ),
                  Text(
                    'app-server · config real',
                    style: Theme.of(context).textTheme.labelSmall
                        ?.copyWith(color: c.textSecondary),
                  ),
                  const SizedBox(height: OcSpace.sm),
                  TabBar(
                    controller: _tabs,
                    isScrollable: true,
                    tabAlignment: TabAlignment.start,
                    tabs: const <Tab>[
                      Tab(text: 'Modelos'),
                      Tab(text: 'Segurança'),
                      Tab(text: 'Conversas'),
                      Tab(text: 'Arquivos'),
                      Tab(text: 'Status'),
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
            OutlinedButton(
              onPressed: onRetry,
              child: const Text('Tentar novamente'),
            ),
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

class _ModelsTab extends ConsumerStatefulWidget {
  const _ModelsTab({required this.ensureClient});
  final Future<CodexClient?> Function() ensureClient;

  @override
  ConsumerState<_ModelsTab> createState() => _ModelsTabState();
}

class _ModelsTabState extends ConsumerState<_ModelsTab> {
  List<_ModelInfo>? _models;
  String? _error;
  String? _activeModel;
  String? _activeEffort;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _error = null;
      _models = null;
    });
    try {
      final CodexClient? client = await widget.ensureClient();
      if (client == null) throw StateError('Runtime indisponível');
      final List<Map<String, dynamic>> raw = await client.listModels();
      final Map<String, dynamic> config = await client.configRead();
      if (!mounted) return;
      setState(() {
        _models = raw.map(_ModelInfo.fromJson).toList();
        _activeModel =
            (config['model'] as String?) ??
            _firstDefault()?.id ??
            'gpt-5-codex';
        _activeEffort = config['model_reasoning_effort'] as String?;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'model/list · config/read: $e');
    }
  }

  _ModelInfo? _firstDefault() =>
      _models?.where((_ModelInfo m) => m.isDefault).firstOrNull ??
      _models?.firstOrNull;

  Future<void> _save(Map<String, String> edits) async {
    setState(() => _saving = true);
    try {
      final CodexClient? client = await widget.ensureClient();
      await client?.configBatchWrite(edits);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Falha ao salvar: $e')));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final OcColors c = context.oc;
    if (_error != null) {
      return _PanelError(message: _error!, onRetry: _load);
    }
    if (_models == null) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_models!.isEmpty) {
      return const _Empty('Nenhum modelo anunciado pelo app-server.');
    }

    return ListView.separated(
      padding: const EdgeInsets.all(OcSpace.lg),
      itemCount: _models!.length,
      separatorBuilder: (_, _) => const SizedBox(height: OcSpace.sm),
      itemBuilder: (BuildContext context, int index) {
        final _ModelInfo m = _models![index];
        final bool isActive = m.id == _activeModel;
        return Container(
          padding: const EdgeInsets.all(OcSpace.md),
          decoration: BoxDecoration(
            color: c.surface,
            borderRadius: BorderRadius.circular(OcRadius.md),
            border: Border.all(color: isActive ? c.accent : c.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              InkWell(
                onTap: _saving
                    ? null
                    : () {
                        setState(() {
                          _activeModel = m.id;
                          if (m.efforts.isNotEmpty &&
                              !m.efforts.contains(_activeEffort)) {
                            _activeEffort = m.defaultEffort ?? m.efforts.first;
                          }
                        });
                        _save(<String, String>{'model': m.id});
                      },
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            m.displayName,
                            style: Theme.of(context).textTheme.titleSmall,
                          ),
                          Text(
                            m.id,
                            style: Theme.of(context).textTheme.labelSmall
                                ?.copyWith(color: c.textSecondary),
                          ),
                        ],
                      ),
                    ),
                    if (m.isDefault)
                      Chip(
                        label: Text(
                          context.s.defaultModel,
                          style: const TextStyle(fontSize: 11),
                        ),
                        visualDensity: VisualDensity.compact,
                      ),
                    if (isActive)
                      Chip(
                        label: Text(
                          context.s.active,
                          style: const TextStyle(fontSize: 11),
                        ),
                        backgroundColor: c.accentContainer,
                        visualDensity: VisualDensity.compact,
                      ),
                  ],
                ),
              ),
              if (isActive && m.efforts.isNotEmpty) ...<Widget>[
                const SizedBox(height: OcSpace.sm),
                Wrap(
                  spacing: OcSpace.xs,
                  children: <Widget>[
                    for (final String e in m.efforts)
                      ChoiceChip(
                        label: Text(e),
                        selected: _activeEffort == e,
                        onSelected: _saving
                            ? null
                            : (bool v) {
                                if (!v) return;
                                setState(() => _activeEffort = e);
                                _save(<String, String>{
                                  'model_reasoning_effort': e,
                                });
                              },
                      ),
                  ],
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

// ---------------------------------------------------------------------------
// Security tab (approval_policy + sandbox_mode with proot risk warning)
// ---------------------------------------------------------------------------

class _SecurityTab extends ConsumerStatefulWidget {
  const _SecurityTab({required this.ensureClient});
  final Future<CodexClient?> Function() ensureClient;

  @override
  ConsumerState<_SecurityTab> createState() => _SecurityTabState();
}

class _SecurityTabState extends ConsumerState<_SecurityTab> {
  String? _approval;
  String? _sandbox;
  bool _loading = true;
  bool _saving = false;
  String? _error;

  static const List<String> _approvals = <String>['on-request', 'never'];
  static const List<String> _sandboxes = <String>[
    'danger-full-access',
    'workspace-write',
    'read-only',
  ];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final CodexClient? client = await widget.ensureClient();
      if (client == null) throw StateError('Runtime indisponível');
      final Map<String, dynamic> config = await client.configRead();
      if (!mounted) return;
      setState(() {
        _approval = config['approval_policy'] as String?;
        _sandbox = config['sandbox_mode'] as String?;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'config/read: $e';
        _loading = false;
      });
    }
  }

  String? get _riskWarning {
    if (_approval == 'never' && _sandbox == 'danger-full-access') {
      return 'Aprovações desativadas + acesso total: o agente executa qualquer '
          'comando sem confirmar. Use só se souber o que está fazendo.';
    }
    if (_approval == 'never') {
      return 'Aprovações desativadas: nenhum comando pedirá confirmação.';
    }
    if (_sandbox != null && _sandbox != 'danger-full-access') {
      return 'O sandbox "$_sandbox" não funciona sob proot/Android — não cria '
          'isolamento real. A barreira real é a aprovação na UI.';
    }
    return null;
  }

  Future<void> _save(String key, String value) async {
    setState(() => _saving = true);
    try {
      final CodexClient? client = await widget.ensureClient();
      await client?.configBatchWrite(<String, String>{key: value});
      if (key == 'approval_policy') _approval = value;
      if (key == 'sandbox_mode') _sandbox = value;
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Falha ao salvar: $e')));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final OcColors c = context.oc;
    if (_error != null) return _PanelError(message: _error!, onRetry: _load);
    if (_loading) return const Center(child: CircularProgressIndicator());

    return ListView(
      padding: const EdgeInsets.all(OcSpace.lg),
      children: <Widget>[
        Text(
          'Aprovação (approval_policy)',
          style: Theme.of(context).textTheme.titleSmall,
        ),
        const SizedBox(height: OcSpace.sm),
        RadioGroup<String>(
          groupValue: _approval,
          onChanged: (String? v) {
            if (_saving) return;
            if (v != null) _save('approval_policy', v);
          },
          child: Column(
            children: <Widget>[
              for (final String a in _approvals)
                RadioListTile<String>(
                  value: a,
                  dense: true,
                  title: Text(a),
                  subtitle: Text(
                    a == 'on-request'
                        ? 'Perguntar antes de comandos e alterações'
                        : 'Nunca perguntar (risco)',
                    style: Theme.of(context).textTheme.labelSmall
                        ?.copyWith(color: c.textSecondary),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: OcSpace.lg),
        Text(
          'Sandbox (sandbox_mode)',
          style: Theme.of(context).textTheme.titleSmall,
        ),
        const SizedBox(height: OcSpace.sm),
        RadioGroup<String>(
          groupValue: _sandbox,
          onChanged: (String? v) {
            if (_saving) return;
            if (v != null) _save('sandbox_mode', v);
          },
          child: Column(
            children: <Widget>[
              for (final String m in _sandboxes)
                RadioListTile<String>(
                  value: m,
                  dense: true,
                  title: Text(m),
                  subtitle: Text(
                    m == 'danger-full-access'
                        ? 'Acesso total (recomendado sob proot — a UI aprova tudo)'
                        : 'Sem isolamento real no Android',
                    style: Theme.of(context).textTheme.labelSmall
                        ?.copyWith(color: c.textSecondary),
                  ),
                  secondary: m != 'danger-full-access'
                      ? Icon(
                          Icons.warning_amber_rounded,
                          size: 18,
                          color: c.warning,
                        )
                      : null,
                ),
            ],
          ),
        ),
        if (_riskWarning != null) ...<Widget>[
          const SizedBox(height: OcSpace.md),
          Container(
            padding: const EdgeInsets.all(OcSpace.md),
            decoration: BoxDecoration(
              color: c.warning.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(OcRadius.md),
              border: Border.all(color: c.warning.withValues(alpha: 0.4)),
            ),
            child: Row(
              children: <Widget>[
                Icon(Icons.warning_amber_rounded, size: 18, color: c.warning),
                const SizedBox(width: OcSpace.sm),
                Expanded(
                  child: Text(
                    _riskWarning!,
                    style: Theme.of(context).textTheme.labelSmall,
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Threads tab (rename / archive / fork / delete / open)
// ---------------------------------------------------------------------------

class _ThreadsTab extends ConsumerStatefulWidget {
  const _ThreadsTab({required this.ensureClient});
  final Future<CodexClient?> Function() ensureClient;

  @override
  ConsumerState<_ThreadsTab> createState() => _ThreadsTabState();
}

class _ThreadsTabState extends ConsumerState<_ThreadsTab> {
  List<ThreadSummary>? _threads;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _error = null;
      _threads = null;
    });
    try {
      final CodexClient? client = await widget.ensureClient();
      if (client == null) throw StateError('Runtime indisponível');
      final List<ThreadSummary> threads = await client.listThreads();
      if (!mounted) return;
      setState(() => _threads = threads);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'thread/list: $e');
    }
  }

  Future<void> _open(ThreadSummary t) async {
    Navigator.of(context).pop();
    await ref.read(sessionProvider.notifier).openThread(t.id);
    // State.mounted guards State.context (the unrelated context.mounted
    // check tripped use_build_context_synchronously).
    if (mounted) context.go('${Routes.chatThread}/${t.id}');
  }

  Future<void> _rename(ThreadSummary t) async {
    final TextEditingController ctrl = TextEditingController(text: t.title);
    final String? name = await showDialog<String>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('Renomear'),
        content: TextField(controller: ctrl, autofocus: true),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
            child: const Text('Salvar'),
          ),
        ],
      ),
    );
    if (name == null || name.isEmpty) return;
    try {
      final CodexClient? client = await widget.ensureClient();
      await client?.setName(t.id, name);
      await _load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('thread/name/set: $e')));
      }
    }
  }

  Future<void> _fork(ThreadSummary t) async {
    try {
      final CodexClient? client = await widget.ensureClient();
      if (client == null) return;
      final String newId = await client.fork(t.id);
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Conversa bifurcada')));
      }
      await _open(ThreadSummary(id: newId, name: t.title, preview: null));
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('thread/fork: $e')));
      }
    }
  }

  Future<void> _archive(ThreadSummary t) async {
    try {
      final CodexClient? client = await widget.ensureClient();
      await client?.archive(t.id);
      await _load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('thread/archive: $e')));
      }
    }
  }

  Future<void> _delete(ThreadSummary t) async {
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('Apagar conversa?'),
        content: Text('"${t.title}" será apagada no app-server.'),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Apagar'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      final CodexClient? client = await widget.ensureClient();
      await client?.delete(t.id);
      await _load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('thread/delete: $e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) return _PanelError(message: _error!, onRetry: _load);
    if (_threads == null) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_threads!.isEmpty) {
      return const _Empty('Nenhuma conversa ainda no app-server.');
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView.builder(
        padding: const EdgeInsets.all(OcSpace.lg),
        itemCount: _threads!.length,
        itemBuilder: (BuildContext context, int index) {
          final ThreadSummary t = _threads![index];
          return ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.chat_bubble_outline_rounded, size: 20),
            title: Text(t.title, maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: t.preview == null
                ? null
                : Text(
                    t.preview!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
            onTap: () => _open(t),
            trailing: PopupMenuButton<String>(
              itemBuilder: (BuildContext ctx) => <PopupMenuEntry<String>>[
                const PopupMenuItem<String>(
                  value: 'rename',
                  child: Text('Renomear'),
                ),
                const PopupMenuItem<String>(
                  value: 'fork',
                  child: Text('Bifurcar'),
                ),
                const PopupMenuItem<String>(
                  value: 'archive',
                  child: Text('Arquivar'),
                ),
                PopupMenuItem<String>(
                  value: 'delete',
                  child: Text(
                    'Apagar',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              ],
              onSelected: (String action) => switch (action) {
                'rename' => _rename(t),
                'fork' => _fork(t),
                'archive' => _archive(t),
                'delete' => _delete(t),
                _ => null,
              },
            ),
          );
        },
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Files tab (fuzzy search + @ mention insertion)
// ---------------------------------------------------------------------------

class _FilesTab extends ConsumerStatefulWidget {
  const _FilesTab({required this.ensureClient, this.composerController});
  final Future<CodexClient?> Function() ensureClient;
  final TextEditingController? composerController;

  @override
  ConsumerState<_FilesTab> createState() => _FilesTabState();
}

class _FilesTabState extends ConsumerState<_FilesTab> {
  final TextEditingController _query = TextEditingController();
  List<String>? _results;
  Timer? _debounce;
  bool _searching = false;

  @override
  void initState() {
    super.initState();
    _query.addListener(_onQueryChanged);
    _search('');
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _query.dispose();
    super.dispose();
  }

  void _onQueryChanged() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 250), () {
      _search(_query.text);
    });
  }

  Future<void> _search(String q) async {
    setState(() => _searching = true);
    try {
      final CodexClient? client = await widget.ensureClient();
      final List<String> results =
          await client?.fuzzyFileSearch(q) ?? const <String>[];
      if (!mounted) return;
      setState(() {
        _results = results.take(12).toList();
        _searching = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _results = const <String>[];
        _searching = false;
      });
    }
  }

  void _pick(String path) {
    final TextEditingController? ctrl = widget.composerController;
    if (ctrl != null) {
      ctrl.text = '${ctrl.text}@${path.trim()} ';
      ctrl.selection = TextSelection.collapsed(offset: ctrl.text.length);
    }
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final OcColors c = context.oc;
    return Column(
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(
            OcSpace.lg,
            OcSpace.sm,
            OcSpace.lg,
            0,
          ),
          child: TextField(
            controller: _query,
            decoration: InputDecoration(
              hintText: 'Buscar arquivo no workspace…',
              prefixIcon: const Icon(Icons.search_rounded, size: 18),
              isDense: true,
            ),
          ),
        ),
        Expanded(
          child: _searching && _results == null
              ? const Center(child: CircularProgressIndicator())
              : (_results?.isEmpty ?? true)
              ? const _Empty('Nenhum arquivo encontrado.')
              : ListView.builder(
                  padding: const EdgeInsets.all(OcSpace.lg),
                  itemCount: _results!.length,
                  itemBuilder: (BuildContext context, int index) {
                    final String path = _results![index];
                    return ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        Icons.description_outlined,
                        size: 18,
                        color: c.textSecondary,
                      ),
                      title: Text(
                        path,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 13,
                        ),
                      ),
                      onTap: () => _pick(path),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Status tab (config summary + usage limits)
// ---------------------------------------------------------------------------

class _StatusTab extends ConsumerStatefulWidget {
  const _StatusTab({required this.ensureClient});
  final Future<CodexClient?> Function() ensureClient;

  @override
  ConsumerState<_StatusTab> createState() => _StatusTabState();
}

class _StatusTabState extends ConsumerState<_StatusTab> {
  Map<String, dynamic>? _config;
  double? _usedPercent;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _error = null;
      _config = null;
      _usedPercent = null;
    });
    try {
      final CodexClient? client = await widget.ensureClient();
      if (client == null) throw StateError('Runtime indisponível');
      final Map<String, dynamic> config = await client.configRead();
      final double? used = await client.rateLimitUsedPercent();
      if (!mounted) return;
      setState(() {
        _config = config;
        _usedPercent = used;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'config/read: $e');
    }
  }

  Color _tone(OcColors c) {
    final double p = _usedPercent ?? 0;
    if (p >= 80) return c.danger;
    if (p >= 60) return c.warning;
    return c.success;
  }

  @override
  Widget build(BuildContext context) {
    final OcColors c = context.oc;
    final AppStrings s = context.s;
    if (_error != null) return _PanelError(message: _error!, onRetry: _load);
    if (_config == null) {
      return const Center(child: CircularProgressIndicator());
    }

    final String model =
        (_config!['model'] as String?) ?? 'padrão do config.toml';
    final String effort =
        (_config!['model_reasoning_effort'] as String?) ?? '—';
    final String approval = (_config!['approval_policy'] as String?) ?? '—';
    final String sandbox = (_config!['sandbox_mode'] as String?) ?? '—';

    return ListView(
      padding: const EdgeInsets.all(OcSpace.lg),
      children: <Widget>[
        Text('Sessão', style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: OcSpace.sm),
        _kv('Modelo · esforço', '$model · $effort', c),
        _kv('Aprovação', approval, c),
        _kv('Sandbox', sandbox, c),
        if (sandbox != 'danger-full-access')
          _kv('Aviso', 'sandbox sem efeito sob proot', c),
        const SizedBox(height: OcSpace.lg),
        Text(s.usageLimits, style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: OcSpace.sm),
        Container(
          padding: const EdgeInsets.all(OcSpace.md),
          decoration: BoxDecoration(
            color: c.surface,
            borderRadius: BorderRadius.circular(OcRadius.md),
            border: Border.all(color: c.border),
          ),
          child: _usedPercent == null
              ? Text(
                  s.requiresChatgpt,
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: c.textSecondary),
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      '${_usedPercent!.toStringAsFixed(0)}% da janela atual',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: OcSpace.sm),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(999),
                      child: LinearProgressIndicator(
                        value: _usedPercent! / 100,
                        minHeight: 6,
                        backgroundColor: c.surfaceOverlay,
                        valueColor: AlwaysStoppedAnimation<Color>(_tone(c)),
                      ),
                    ),
                  ],
                ),
        ),
      ],
    );
  }

  Widget _kv(String k, String v, OcColors c) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SizedBox(
            width: 140,
            child: Text(
              k,
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: c.textSecondary),
            ),
          ),
          Expanded(
            child: Text(v, style: Theme.of(context).textTheme.bodySmall),
          ),
        ],
      ),
    );
  }
}
