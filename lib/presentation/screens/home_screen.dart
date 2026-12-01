/// Home: recent threads + search + new thread + one-shot task (exec).
library;

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../application/providers.dart';
import '../../application/session_controller.dart';
import '../../core/codex/codex_client.dart';
import '../../core/codex/wire_types.dart';
import '../../design_system/oc_dimens.dart';
import '../../design_system/oc_palette.dart';
import '../../l10n/app_strings.dart';
import '../widgets/app_logo.dart';
import '../widgets/feature_panel.dart';
import '../../design_system/theme.dart';
import '../widgets/common.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  String _query = '';
  Timer? _debounce;
  List<ThreadSearchHit> _serverHits = const <ThreadSearchHit>[];
  bool _searching = false;

  @override
  void initState() {
    super.initState();
    Future<void>.microtask(() async {
      await ref.read(sessionProvider.notifier).loadThreads();
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  /// Debounced full-text search; only runs when the runtime is already
  /// connected (never starts it from a search keystroke).
  void _onQueryChanged(String value) {
    setState(() => _query = value);
    _debounce?.cancel();
    final String term = value.trim();
    if (term.isEmpty) {
      setState(() => _serverHits = const <ThreadSearchHit>[]);
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 350), () async {
      final CodexClient? client = ref.read(runtimeProvider.notifier).client;
      if (client == null || !client.connected) return;
      setState(() => _searching = true);
      final List<ThreadSearchHit> hits = await ref
          .read(sessionProvider.notifier)
          .searchThreads(term);
      if (!mounted) return;
      setState(() {
        _serverHits = hits;
        _searching = false;
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final OcColors c = context.oc;
    final SessionState session = ref.watch(sessionProvider);
    final AppStrings s = context.s;
    final String lowerQuery = _query.toLowerCase();
    final List<ThreadSummary> filtered = session.threads
        .where(
          (ThreadSummary t) =>
              _query.isEmpty ||
              t.title.toLowerCase().contains(lowerQuery) ||
              (t.preview ?? '').toLowerCase().contains(lowerQuery),
        )
        .toList();
    // When the local title filter finds nothing but the server search does,
    // show the server hits (title/preview come from the search thread object).
    final bool useServerHits = filtered.isEmpty && _serverHits.isNotEmpty;
    final List<ThreadSummary> threads = useServerHits
        ? _serverHits.map((ThreadSearchHit h) => h.thread).toList()
        : filtered;

    return Scaffold(
      backgroundColor: c.background,
      // SafeArea: on the wide shell (no AppBar) the header must not render
      // under the status bar; inside the compact shell's AppBar it is a no-op.
      body: SafeArea(
        bottom: false,
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: MediaQuery.sizeOf(context).width > 1000
                ? OcSpace.xxl
                : OcSpace.lg,
          ),
          child: CustomScrollView(
            slivers: <Widget>[
              SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    const SizedBox(height: OcSpace.xl),
                    // Header: the title is Expanded (ellipsis) and, at
                    // compact widths, the secondary actions collapse into an
                    // overflow menu so the title keeps real width (the golden
                    // harness checks 320dp and 411dp strictly).
                    LayoutBuilder(
                      builder: (BuildContext context, BoxConstraints box) {
                        final bool compact = box.maxWidth < 460;
                        final List<Widget> actions = compact
                            ? <Widget>[
                                IconButton(
                                  tooltip: context.s.workspaceTooltip,
                                  icon: const Icon(
                                    Icons.workspaces_outline,
                                    size: 22,
                                  ),
                                  onPressed: () =>
                                      _showWorkspaces(context, ref),
                                ),
                                PopupMenuButton<String>(
                                  tooltip: context.s.moreOptions,
                                  icon: const Icon(
                                    Icons.more_vert_rounded,
                                    size: 22,
                                  ),
                                  onSelected: (String action) =>
                                      switch (action) {
                                        'panel' => showFeaturePanel(
                                          context,
                                          initialTab: 0,
                                        ),
                                        'archive' => _showArchived(
                                          context,
                                          ref,
                                        ),
                                        _ => null,
                                      },
                                  itemBuilder: (BuildContext ctx) =>
                                      <PopupMenuEntry<String>>[
                                        PopupMenuItem<String>(
                                          height: 48,
                                          value: 'panel',
                                          child: Row(
                                            children: <Widget>[
                                              const Icon(
                                                Icons.tune_rounded,
                                                size: 20,
                                              ),
                                              const SizedBox(width: OcSpace.md),
                                              Expanded(
                                                child: Text(
                                                  context.s.featurePanelTitle,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        PopupMenuItem<String>(
                                          height: 48,
                                          value: 'archive',
                                          child: Row(
                                            children: <Widget>[
                                              const Icon(
                                                Icons.archive_outlined,
                                                size: 20,
                                              ),
                                              const SizedBox(width: OcSpace.md),
                                              Expanded(
                                                child: Text(
                                                  context.s.archivedThreads,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                ),
                                IconButton(
                                  tooltip: s.newThread,
                                  style: IconButton.styleFrom(
                                    backgroundColor: c.accent,
                                    foregroundColor: c.onAccent,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(
                                        OcRadius.md,
                                      ),
                                    ),
                                  ),
                                  icon: const Icon(Icons.add_rounded, size: 22),
                                  onPressed: () => _newThread(context, ref),
                                ),
                              ]
                            : <Widget>[
                                IconButton(
                                  tooltip: context.s.workspaceTooltip,
                                  icon: const Icon(
                                    Icons.workspaces_outline,
                                    size: 22,
                                  ),
                                  onPressed: () =>
                                      _showWorkspaces(context, ref),
                                ),
                                IconButton(
                                  tooltip: context.s.featurePanelTitle,
                                  icon: const Icon(
                                    Icons.tune_rounded,
                                    size: 22,
                                  ),
                                  onPressed: () =>
                                      showFeaturePanel(context, initialTab: 0),
                                ),
                                IconButton(
                                  tooltip: context.s.archivedThreads,
                                  icon: const Icon(
                                    Icons.archive_outlined,
                                    size: 22,
                                  ),
                                  onPressed: () => _showArchived(context, ref),
                                ),
                                FilledButton.icon(
                                  icon: const Icon(Icons.add_rounded, size: 20),
                                  label: Text(s.newThread),
                                  onPressed: () => _newThread(context, ref),
                                ),
                              ];
                        return Row(
                          children: <Widget>[
                            const AppLogo(size: 44),
                            const SizedBox(width: OcSpace.md),
                            Expanded(
                              child: Text(
                                s.appName,
                                style: Theme.of(context)
                                    .textTheme
                                    .headlineMedium,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            ...actions,
                          ],
                        );
                      },
                    ),
                    const SizedBox(height: OcSpace.lg),
                    TextField(
                      onChanged: _onQueryChanged,
                      decoration: InputDecoration(
                        prefixIcon: const Icon(Icons.search_rounded, size: 20),
                        hintText: s.search,
                        prefixIconConstraints: const BoxConstraints(
                          minWidth: 44,
                          minHeight: 44,
                        ),
                      ),
                    ),
                    const SizedBox(height: OcSpace.md),
                  ],
                ),
              ),
              SliverToBoxAdapter(child: SectionHeader(title: s.recentThreads)),
              if (session.lastError != null)
                SliverToBoxAdapter(
                  child: _ErrorBanner(
                    message: session.lastError!,
                    onRetry: () {
                      ref.read(sessionProvider.notifier).loadThreads();
                    },
                  ),
                ),
              if (threads.isEmpty && !session.busy && !_searching)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: EmptyState(
                    icon: const AppLogo(size: 64, showBackground: false),
                    title: s.emptyThreadsTitle,
                    body: session.lastError != null
                        ? 'Não foi possível listar as conversas. O ambiente precisa estar ligado — veja Ambiente no menu.'
                        : (_query.trim().isNotEmpty
                              ? 'Nenhuma conversa encontrada para “${_query.trim()}”.'
                              : s.emptyThreadsBody),
                    action: FilledButton.icon(
                      icon: const Icon(Icons.add_rounded),
                      label: Text(s.newThread),
                      onPressed: () => _newThread(context, ref),
                    ),
                  ),
                )
              else if (threads.isEmpty && session.busy)
                const SliverToBoxAdapter(
                  child: SizedBox(height: 320, child: SkeletonThreadList()),
                )
              else
                SliverList.builder(
                  itemCount: threads.length,
                  itemBuilder: (BuildContext context, int index) {
                    final ThreadSummary t = threads[index];
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: ThreadTile(
                        title: t.title,
                        subtitle: _relative(t.updatedAt),
                        onTap: () => context.go('/chat/${t.id}'),
                        onLongPress: () => _threadActions(context, ref, t),
                      ),
                    );
                  },
                ),
              const SliverToBoxAdapter(child: SizedBox(height: OcSpace.xxxl)),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _newThread(BuildContext context, WidgetRef ref) async {
    final SessionController controller = ref.read(sessionProvider.notifier);
    await controller.newThread(controller.workspace);
    final String? id = ref.read(sessionProvider).activeThreadId;
    if (id != null && context.mounted) context.go('/chat/$id');
  }

  /// Workspace/project switcher (parity with the CLI's `-C` / project cwd):
  /// pick an existing subdir of the workspace or create a new project folder.
  Future<void> _showWorkspaces(BuildContext context, WidgetRef ref) async {
    final SessionController controller = ref.read(sessionProvider.notifier);
    final List<String> projects = await controller.listProjects();
    if (!context.mounted) return;
    final String active = controller.workspace;
    showModalBottomSheet<void>(
      context: context,
      builder: (BuildContext ctx) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.all(OcSpace.lg),
                child: Row(
                  children: <Widget>[
                    const Icon(Icons.workspaces_outline, size: 20),
                    const SizedBox(width: OcSpace.sm),
                    Text(
                      'Workspace / projeto',
                      style: Theme.of(ctx).textTheme.titleMedium,
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.folder_outlined),
                title: const Text('Workspace raiz'),
                subtitle: Text(CodexClient.workspaceRoot),
                trailing: active == CodexClient.workspaceRoot
                    ? Icon(Icons.check_rounded, color: ctx.oc.accent)
                    : null,
                onTap: () {
                  controller.selectWorkspace(CodexClient.workspaceRoot);
                  Navigator.of(ctx).pop();
                },
              ),
              for (final String name in projects)
                ListTile(
                  leading: const Icon(Icons.folder_copy_outlined),
                  title: Text(name),
                  subtitle: Text('${CodexClient.workspaceRoot}/$name'),
                  trailing: active == '${CodexClient.workspaceRoot}/$name'
                      ? Icon(Icons.check_rounded, color: ctx.oc.accent)
                      : null,
                  onTap: () {
                    controller.selectWorkspace(
                      '${CodexClient.workspaceRoot}/$name',
                    );
                    Navigator.of(ctx).pop();
                  },
                ),
              ListTile(
                leading: Icon(
                  Icons.create_new_folder_outlined,
                  color: ctx.oc.accent,
                ),
                title: const Text('Novo projeto…'),
                onTap: () async {
                  Navigator.of(ctx).pop();
                  final String? name = await _askText(
                    context,
                    'Novo projeto',
                    '',
                  );
                  if (name != null) await controller.newProject(name);
                },
              ),
            ],
          ),
        );
      },
    );
  }

  /// Archived threads sheet (CLI `codex unarchive`): list + restore.
  Future<void> _showArchived(BuildContext context, WidgetRef ref) async {
    await ref.read(sessionProvider.notifier).loadArchivedThreads();
    if (!context.mounted) return;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (BuildContext ctx) {
        return Consumer(
          builder: (BuildContext ctx, WidgetRef ref2, Widget? _) {
            final SessionState session = ref2.watch(sessionProvider);
            final List<ThreadSummary> archived = session.archivedThreads;
            return SafeArea(
              child: SizedBox(
                height: MediaQuery.sizeOf(ctx).height * 0.6,
                child: Column(
                  children: <Widget>[
                    Padding(
                      padding: const EdgeInsets.all(OcSpace.lg),
                      child: Row(
                        children: <Widget>[
                          const Icon(Icons.archive_outlined, size: 20),
                          const SizedBox(width: OcSpace.sm),
                          Text(
                            ctx.s.archivedThreads,
                            style: Theme.of(ctx).textTheme.titleMedium,
                          ),
                        ],
                      ),
                    ),
                    const Divider(height: 1),
                    Expanded(
                      child: archived.isEmpty
                          ? Center(child: Text(ctx.s.noArchivedThreads))
                          : ListView.builder(
                              itemCount: archived.length,
                              itemBuilder: (BuildContext context, int index) {
                                final ThreadSummary t = archived[index];
                                return ListTile(
                                  title: Text(
                                    t.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  subtitle: Text(_relative(t.updatedAt)),
                                  trailing: TextButton.icon(
                                    icon: const Icon(
                                      Icons.unarchive_outlined,
                                      size: 18,
                                    ),
                                    label: Text(ctx.s.unarchive),
                                    onPressed: () async {
                                      await ref2
                                          .read(sessionProvider.notifier)
                                          .unarchiveThread(t.id);
                                    },
                                  ),
                                );
                              },
                            ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _threadActions(BuildContext context, WidgetRef ref, ThreadSummary t) {
    showModalBottomSheet<void>(
      context: context,
      builder: (BuildContext ctx) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              ListTile(
                leading: const Icon(Icons.copy_rounded),
                title: Text(context.s.fork),
                onTap: () async {
                  Navigator.of(ctx).pop();
                  await ref.read(sessionProvider.notifier).openThread(t.id);
                  await ref.read(sessionProvider.notifier).forkThread();
                },
              ),
              ListTile(
                leading: const Icon(Icons.drive_file_rename_outline_rounded),
                title: Text(context.s.rename),
                onTap: () async {
                  Navigator.of(ctx).pop();
                  final String? name = await _askText(
                    context,
                    context.s.rename,
                    t.title,
                  );
                  if (name != null) {
                    await ref.read(sessionProvider.notifier).openThread(t.id);
                    await ref.read(sessionProvider.notifier).renameThread(name);
                  }
                },
              ),
              ListTile(
                leading: const Icon(Icons.archive_outlined),
                title: Text(context.s.archive),
                onTap: () async {
                  Navigator.of(ctx).pop();
                  await ref.read(sessionProvider.notifier).archiveThread(t.id);
                },
              ),
              ListTile(
                leading: Icon(
                  Icons.delete_outline_rounded,
                  color: context.oc.danger,
                ),
                title: Text(
                  context.s.delete,
                  style: TextStyle(color: context.oc.danger),
                ),
                onTap: () async {
                  Navigator.of(ctx).pop();
                  final bool? confirmed = await showDialog<bool>(
                    context: context,
                    builder: (BuildContext dlgCtx) => AlertDialog(
                      title: Text(context.s.deleteThreadTitle),
                      content: Text(context.s.deleteThreadBody),
                      actions: <Widget>[
                        TextButton(
                          onPressed: () => Navigator.of(dlgCtx).pop(false),
                          child: Text(context.s.cancel),
                        ),
                        FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: context.oc.danger,
                            foregroundColor: context.oc.onAccent,
                          ),
                          onPressed: () => Navigator.of(dlgCtx).pop(true),
                          child: Text(context.s.delete),
                        ),
                      ],
                    ),
                  );
                  if (confirmed != true) return;
                  await ref.read(sessionProvider.notifier).deleteThread(t.id);
                },
              ),
            ],
          ),
        );
      },
    );
  }
}

Future<String?> _askText(
  BuildContext context,
  String title,
  String initial,
) async {
  final TextEditingController ctrl = TextEditingController(text: initial);
  final String? result = await showDialog<String>(
    context: context,
    builder: (BuildContext ctx) => AlertDialog(
      title: Text(title),
      content: TextField(controller: ctrl, autofocus: true),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: Text(context.s.cancel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
          child: Text(context.s.confirm),
        ),
      ],
    ),
  );
  return (result != null && result.isNotEmpty) ? result : null;
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final OcColors c = context.oc;
    return Container(
      margin: const EdgeInsets.symmetric(vertical: OcSpace.md),
      padding: const EdgeInsets.all(OcSpace.md),
      decoration: BoxDecoration(
        color: c.danger.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(OcRadius.md),
        border: Border.all(color: c.danger.withValues(alpha: 0.4)),
      ),
      child: Row(
        children: <Widget>[
          Icon(Icons.error_outline_rounded, size: 18, color: c.danger),
          const SizedBox(width: OcSpace.sm),
          Expanded(
            child: Text(
              message,
              style: Theme.of(context).textTheme.bodySmall,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          TextButton(onPressed: onRetry, child: Text(context.s.retry)),
        ],
      ),
    );
  }
}

String _relative(int epochMs) {
  if (epochMs <= 0) return '';
  final DateTime dt = DateTime.fromMillisecondsSinceEpoch(epochMs);
  final Duration diff = DateTime.now().difference(dt);
  if (diff.inMinutes < 1) return 'agora';
  if (diff.inHours < 1) return '${diff.inMinutes} min';
  if (diff.inDays < 1) return '${diff.inHours} h';
  if (diff.inDays < 30) return '${diff.inDays} d';
  return '${dt.day}/${dt.month}';
}
