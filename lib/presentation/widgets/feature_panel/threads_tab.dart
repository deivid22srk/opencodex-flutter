part of '../feature_panel.dart';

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

  late AppStrings _strings;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _strings = context.s;
  }

  Future<void> _load() async {
    setState(() {
      _error = null;
      _threads = null;
    });
    try {
      final CodexClient? client = await widget.ensureClient();
      if (client == null) throw StateError(_strings.panelUnavailable);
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
    if (_error != null)
      return _PanelError(
        message: _error!,
        onRetry: _load,
      ); // raw wire detail intentionally kept for threads (dev panel)
    if (_threads == null) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_threads!.isEmpty) {
      return _Empty(context.s.noThreads);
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
                PopupMenuItem<String>(
                  value: 'fork',
                  child: Text(context.s.fork),
                ),
                PopupMenuItem<String>(
                  value: 'archive',
                  child: Text(context.s.archive),
                ),
                PopupMenuItem<String>(
                  value: 'delete',
                  child: Text(
                    context.s.delete,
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
