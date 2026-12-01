/// Chat screen: agent timeline + floating composer + contextual panels
/// (Diff / Terminal / Files) + approval sheet + slash command dispatch.
library;

import 'package:logger/logger.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:file_picker/file_picker.dart';
import 'package:go_router/go_router.dart';
import 'package:share_plus/share_plus.dart';

import '../../application/providers.dart';
import '../../application/session_controller.dart';
import '../../core/codex/codex_client.dart';
import '../../core/codex/review_target.dart';
import '../../core/config/app_settings.dart';
import '../../core/config/conversation_export.dart';
import '../../core/codex/wire_types.dart';
import '../../core/openai_compat/unified_diff.dart';
import '../../design_system/oc_dimens.dart';
import '../../design_system/oc_palette.dart';
import '../../l10n/app_strings.dart';
import '../../design_system/theme.dart';
import '../widgets/approval_sheet.dart';
import '../widgets/composer.dart';
import '../widgets/diff_view.dart';
import '../widgets/feature_panel.dart';
import '../widgets/message_bubble.dart';
import '../widgets/model_picker.dart';

/// Compact token count (1.2k, 3.4M) used by the status dialog.
String _formatTokens(int n) {
  if (n < 1000) return '$n';
  if (n < 1000000) return '${(n / 1000).toStringAsFixed(1)}k';
  return '${(n / 1000000).toStringAsFixed(1)}M';
}

class ChatScreen extends ConsumerStatefulWidget {
  const ChatScreen({super.key, this.threadId});

  final String? threadId;

  @override
  ConsumerState<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends ConsumerState<ChatScreen> {
  bool _opened = false;
  final ScrollController _scroll = ScrollController();
  final TextEditingController _composerCtrl = TextEditingController();

  /// Guest paths of images attached to the next message (`localImage`).
  final List<String> _pendingImages = <String>[];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_opened && widget.threadId != null) {
      _opened = true;
      final SessionController controller = ref.read(sessionProvider.notifier);
      Future<void>.microtask(() => controller.openThread(widget.threadId!));
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    _composerCtrl.dispose();
    super.dispose();
  }

  void _scrollDown() {
    if (_scroll.hasClients) {
      _scroll.animateTo(
        _scroll.position.maxScrollExtent,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      );
    }
  }

  Future<void> _dispatchSlash(String command) async {
    final SessionController session = ref.read(sessionProvider.notifier);
    final CodexClient? client = ref.read(runtimeProvider.notifier).client;
    switch (command) {
      case '/new':
        await session.newThread(session.workspace);
        final String? id = ref.read(sessionProvider).activeThreadId;
        if (id != null && mounted) context.go('/chat/$id');
      case '/model':
        _showModelPicker();
      case '/approvals':
        _showApprovals();
      case '/diff':
        _showPanel(0);
      case '/review':
        await session.startReview();
      case '/init':
        await client?.initAgentsMd();
        session.notify('AGENTS.md gerado no workspace');
      case '/compact':
        await session.compact();
      case '/status':
        _showStatus();
      case '/fork':
        await session.forkThread();
      case '/archive':
        final String? active = ref.read(sessionProvider).activeThreadId;
        if (active != null) {
          await session.archiveThread(active);
          if (mounted) context.go('/');
        }
      case '/clear':
        ref.read(sessionProvider.notifier).clearEntries();
      case '/theme':
        context.go('/settings');
      case '/env':
        context.go('/runtime');
      case '/x11':
        context.go('/x11');
      case '/mcp':
        context.go('/mcp');
      case '/help':
        _showHelp();
      case '/quit':
        await ref.read(runtimeProvider.notifier).stop();
      case '/resume':
        context.go('/');
      default:
        session.notify('Comando desconhecido: $command');
    }
  }

  @override
  Widget build(BuildContext context) {
    final OcColors c = context.oc;
    final SessionState session = ref.watch(sessionProvider);
    final AppStrings s = context.s;

    ref.listen<SessionState>(sessionProvider, (
      SessionState? prev,
      SessionState next,
    ) {
      if (next.pendingApproval != null && prev?.pendingApproval == null) {
        _showApproval(next.pendingApproval!);
      }
      _scrollDown();
    });

    final bool wide = MediaQuery.sizeOf(context).width >= 1100;
    final String modelChipLabel =
        '${ref.watch(settingsProvider.select((AppSettings st) => st.defaultModel))}'
        ' · '
        '${ref.watch(settingsProvider.select((AppSettings st) => st.reasoningEffort))}';

    return PopScope<Object?>(
      canPop: false,
      onPopInvokedWithResult: (bool didPop, Object? result) {
        if (!didPop && mounted) context.go('/');
      },
      child: Scaffold(
        backgroundColor: c.background,
        appBar: AppBar(
          title: Row(
            children: <Widget>[
              Flexible(
                child: Text(
                  session.threads
                          .where((t) => t.id == session.activeThreadId)
                          .firstOrNull
                          ?.title ??
                      s.newThread,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          actions: <Widget>[
            IconButton(
              tooltip: s.x11Title,
              icon: const Icon(Icons.desktop_windows_outlined, size: 20),
              onPressed: () => context.go('/x11'),
            ),
            IconButton(
              tooltip: s.featurePanelTitle,
              icon: const Icon(Icons.tune_rounded, size: 20),
              onPressed: () =>
                  showFeaturePanel(context, composerController: _composerCtrl),
            ),
            IconButton(
              tooltip: s.shareConversation,
              icon: const Icon(Icons.ios_share_rounded, size: 20),
              onPressed: _exportConversation,
            ),
            // Secondary actions live in the overflow menu: six side-by-side
            // IconButtons clipped the title (and overflowed) on 320dp phones.
            PopupMenuButton<String>(
              tooltip: context.s.moreOptions,
              icon: const Icon(Icons.more_vert_rounded, size: 20),
              onSelected: (String action) => switch (action) {
                'help' => _showHelp(),
                'fork' => ref.read(sessionProvider.notifier).forkThread(),
                'review' => _showReviewPicker(),
                _ => null,
              },
              itemBuilder: (BuildContext ctx) => <PopupMenuEntry<String>>[
                PopupMenuItem<String>(
                  height: 48,
                  value: 'help',
                  child: Row(
                    children: <Widget>[
                      const Icon(Icons.terminal_rounded, size: 20),
                      const SizedBox(width: OcSpace.md),
                      Expanded(child: Text(s.commandPalette)),
                    ],
                  ),
                ),
                PopupMenuItem<String>(
                  height: 48,
                  value: 'fork',
                  child: Row(
                    children: <Widget>[
                      const Icon(Icons.copy_rounded, size: 20),
                      const SizedBox(width: OcSpace.md),
                      Expanded(child: Text(s.fork)),
                    ],
                  ),
                ),
                PopupMenuItem<String>(
                  height: 48,
                  value: 'review',
                  child: Row(
                    children: <Widget>[
                      const Icon(Icons.rate_review_outlined, size: 20),
                      const SizedBox(width: OcSpace.md),
                      Expanded(child: Text(s.review)),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
        body: Column(
          children: <Widget>[
            Expanded(
              child: wide
                  ? Row(
                      children: <Widget>[
                        Expanded(
                          flex: 3,
                          child: _Timeline(
                            entries: session.entries,
                            controller: _scroll,
                          ),
                        ),
                        VerticalDivider(width: 1, color: c.border),
                        SizedBox(
                          width: 400,
                          child: _ContextPanel(initialTab: 0),
                        ),
                      ],
                    )
                  : _Timeline(entries: session.entries, controller: _scroll),
            ),
            if (session.turnActive)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  OcSpace.lg,
                  OcSpace.sm,
                  OcSpace.lg,
                  OcSpace.sm,
                ),
                child: Row(
                  children: <Widget>[
                    SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: c.accent,
                      ),
                    ),
                    const SizedBox(width: OcSpace.sm),
                    Text(
                      s.turnWorking,
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        color: c.accent,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            Divider(height: 1, color: c.border),
            if (!wide) _ContextTabsRow(onPick: _showPanel, labels: s),
            Composer(
              controller: _composerCtrl,
              turnActive: session.turnActive,
              pendingImages: _pendingImages,
              onRemoveImage: (String path) =>
                  setState(() => _pendingImages.remove(path)),
              onAttachImage: _pickImage,
              onSend: (String text) {
                ref
                    .read(sessionProvider.notifier)
                    .send(text, imagePaths: List<String>.of(_pendingImages));
                if (_pendingImages.isNotEmpty) {
                  setState(_pendingImages.clear);
                }
                _scrollDown();
              },
              onStop: () => ref.read(sessionProvider.notifier).interrupt(),
              onSlashCommand: _dispatchSlash,
              queuedHint: session.turnActive ? s.queuedMessage : null,
              fileSearch: (String query) async {
                final CodexClient? client = ref
                    .read(runtimeProvider.notifier)
                    .client;
                if (client != null) return client.fuzzyFileSearch(query);
                return const <String>[];
              },
              trailingChips: <Widget>[
                _ModelChip(label: modelChipLabel, onTap: _showModelPicker),
                if (session.tokenUsage != null &&
                    session.tokenUsage!.total.totalTokens > 0)
                  Padding(
                    padding: const EdgeInsets.only(left: 6),
                    child: Tooltip(
                      message: 'Tokens usados nesta conversa',
                      child: ActionChip(
                        label: Text(
                          '${_formatTokens(session.tokenUsage!.total.totalTokens)} tok',
                          style: TextStyle(
                            fontSize: 12,
                            color: c.textSecondary,
                          ),
                        ),
                        backgroundColor: c.surfaceHigh,
                        side: BorderSide(color: c.border),
                        onPressed: () => _showStatus(),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// Exports the current thread as Markdown through the OS share sheet.
  Future<void> _exportConversation() async {
    final SessionState session = ref.read(sessionProvider);
    if (session.entries.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(context.s.emptyChatBody)));
      return;
    }
    final String? activeId = session.activeThreadId;
    final String title =
        session.threads.where((t) => t.id == activeId).firstOrNull?.title ??
        context.s.appName;
    final String markdown = exportConversationMarkdown(
      session.entries,
      threadTitle: title,
    );
    try {
      await SharePlus.instance.share(
        ShareParams(text: markdown, subject: title),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Falha ao exportar: $e')));
    }
  }

  /// Picks an image from the device and copies it into the rootfs workspace so
  /// the app-server can read it (`localImage` needs a guest path).
  Future<void> _pickImage() async {
    final CodexClient? client = ref.read(runtimeProvider.notifier).client;
    if (client == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Ligue o ambiente para anexar imagens')),
      );
      return;
    }
    try {
      final List<PlatformFile> files = await FilePicker.pickFiles(
        type: FileType.image,
      );
      if (files.isEmpty || files.single.path == null) return;
      final String? guestPath = await client.importImageToWorkspace(
        files.single.path!,
      );
      if (guestPath == null || !mounted) return;
      setState(() => _pendingImages.add(guestPath));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Falha ao anexar imagem: $e')));
    }
  }

  void _showPanel(int tab) {
    // The panel watches sessionProvider itself (OC-020): a snapshot here
    // froze Diff/Terminal/Files tabs during streaming turns.
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (BuildContext ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.75,
        builder: (BuildContext context, ScrollController controller) =>
            _ContextPanel(initialTab: tab, scrollController: controller),
      ),
    );
  }

  void _showApproval(ApprovalRequest request) {
    showModalBottomSheet<void>(
      context: context,
      isDismissible: false,
      enableDrag: false,
      // useSafeArea keeps the Approve/Decline buttons above the gesture bar.
      useSafeArea: true,
      builder: (BuildContext ctx) => ApprovalSheet(
        request: request,
        onDecision: (String decision, {bool forSession = false}) {
          Navigator.of(ctx).pop();
          ref
              .read(sessionProvider.notifier)
              .answerApproval(
                request.requestId,
                decision,
                forSession: forSession,
              );
        },
      ),
    );
  }

  /// Review target picker (CLI parity: working tree, base branch, commit,
  /// custom instructions).
  Future<void> _showReviewPicker() async {
    final SessionController session = ref.read(sessionProvider.notifier);
    final ReviewTargetKind? kind = await showModalBottomSheet<ReviewTargetKind>(
      context: context,
      builder: (BuildContext ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.all(OcSpace.lg),
              child: Row(
                children: <Widget>[
                  const Icon(Icons.rate_review_outlined, size: 20),
                  const SizedBox(width: OcSpace.sm),
                  Text(
                    context.s.review,
                    style: Theme.of(ctx).textTheme.titleMedium,
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            ListTile(
              leading: const Icon(Icons.pending_actions_rounded),
              title: const Text('Alterações não commitadas'),
              onTap: () =>
                  Navigator.of(ctx).pop(ReviewTargetKind.uncommittedChanges),
            ),
            ListTile(
              leading: const Icon(Icons.alt_route_rounded),
              title: const Text('Comparar com uma branch base'),
              onTap: () => Navigator.of(ctx).pop(ReviewTargetKind.baseBranch),
            ),
            ListTile(
              leading: const Icon(Icons.commit_rounded),
              title: const Text('Revisar um commit'),
              onTap: () => Navigator.of(ctx).pop(ReviewTargetKind.commit),
            ),
            ListTile(
              leading: const Icon(Icons.edit_note_rounded),
              title: const Text('Instruções personalizadas'),
              onTap: () => Navigator.of(ctx).pop(ReviewTargetKind.custom),
            ),
          ],
        ),
      ),
    );
    if (kind == null || !mounted) return;
    switch (kind) {
      case ReviewTargetKind.uncommittedChanges:
        await session.startReview(const ReviewTarget.uncommittedChanges());
      case ReviewTargetKind.baseBranch:
        final String? branch = await _askText('Branch base', 'main');
        if (branch != null) {
          await session.startReview(ReviewTarget.baseBranch(branch));
        }
      case ReviewTargetKind.commit:
        final String? sha = await _askText('SHA do commit', '');
        if (sha != null) await session.startReview(ReviewTarget.commit(sha));
      case ReviewTargetKind.custom:
        final String? instructions = await _askText('Instruções do review', '');
        if (instructions != null) {
          await session.startReview(ReviewTarget.custom(instructions));
        }
    }
  }

  Future<String?> _askText(String title, String initial) async {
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

  void _showModelPicker() {
    final RuntimeController runtime = ref.read(runtimeProvider.notifier);
    final AppSettingsLike settings = _SettingsAdapter(ref);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (BuildContext ctx) => ModelPickerSheet(
        client: runtime.client,
        currentModel: settings.model,
        currentEffort: settings.effort,
        onSelect: (String model, String effort) async {
          Navigator.of(ctx).pop();
          settings.apply(model, effort);
          final CodexClient? client = runtime.client;
          if (client != null) {
            try {
              await client.configBatchWrite(<String, String>{
                'model': model,
                'model_reasoning_effort': effort,
              });
            } catch (e) {
              // Persist to the local settings even when the server write
              // fails — but never silently (OC-031).
              Logger().d('configBatchWrite model: $e');
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(context.s.configWriteFailed)),
                );
              }
            }
          }
        },
      ),
    );
  }

  void _showApprovals() {
    final RuntimeController runtime = ref.read(runtimeProvider.notifier);
    final AppSettingsLike settings = _SettingsAdapter(ref);
    showModalBottomSheet<void>(
      context: context,
      builder: (BuildContext ctx) => ApprovalsSandboxSheet(
        client: runtime.client,
        approvalPolicy: settings.approvalPolicy,
        sandboxMode: settings.sandboxMode,
        onSave: (String policy, String sandbox) async {
          Navigator.of(ctx).pop();
          settings.applyPolicy(policy, sandbox);
          final CodexClient? client = runtime.client;
          if (client != null) {
            try {
              await client.configBatchWrite(<String, String>{
                'approval_policy': policy,
                'sandbox_mode': sandbox,
              });
            } catch (e) {
              // Applied locally; surface the server-write failure (OC-031).
              Logger().d('configBatchWrite policy: $e');
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(context.s.configWriteFailed)),
                );
              }
            }
          }
        },
      ),
    );
  }

  Future<void> _showStatus() async {
    final OcColors c = context.oc;
    final RuntimeController runtime = ref.read(runtimeProvider.notifier);
    final SessionState session = ref.read(sessionProvider);
    double? rateLimit;
    try {
      rateLimit = await runtime.client?.rateLimitUsedPercent();
    } catch (_) {}
    if (!mounted) return;
    showDialog<void>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: Text(context.s.status),
        // Scrollable: with large text scale or landscape the ~10 rows exceed
        // the dialog's max height.
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              _StatusRow('Modelo', ref.read(settingsProvider).defaultModel),
              _StatusRow('Esforço', ref.read(settingsProvider).reasoningEffort),
              _StatusRow(
                'Aprovação',
                ref.read(settingsProvider).approvalPolicy,
              ),
              _StatusRow('Sandbox', ref.read(settingsProvider).sandboxMode),
              _StatusRow('Thread', session.activeThreadId ?? '—'),
              _StatusRow(
                'Runtime',
                runtime.client?.connected == true ? 'ligado' : 'desligado',
              ),
              if (rateLimit != null)
                _StatusRow('Uso', '${rateLimit.toStringAsFixed(0)}%'),
              if (session.tokenUsage != null) ...<Widget>[
                _StatusRow(
                  'Tokens (total)',
                  _formatTokens(session.tokenUsage!.total.totalTokens),
                ),
                if (session.tokenUsage!.modelContextWindow != null)
                  _StatusRow(
                    'Contexto',
                    '${_formatTokens(session.tokenUsage!.last.totalTokens)} / '
                        '${_formatTokens(session.tokenUsage!.modelContextWindow!)}',
                  ),
              ],
            ],
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(context.s.close, style: TextStyle(color: c.accent)),
          ),
        ],
      ),
    );
  }

  void _showHelp() {
    final OcColors c = context.oc;
    showDialog<void>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: Text(context.s.commandPalette),
        content: const Text(
          '/new /model /approvals /diff /review /init /compact /status '
          '/fork /archive /clear /theme /env /x11 /mcp /help /quit\n\n'
          'Digite @ no composer para mencionar arquivos do workspace.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(context.s.close, style: TextStyle(color: c.accent)),
          ),
        ],
      ),
    );
  }
}

class _Timeline extends StatelessWidget {
  const _Timeline({required this.entries, required this.controller});
  final List<ChatEntry> entries;
  final ScrollController controller;

  @override
  Widget build(BuildContext context) {
    final OcColors c = context.oc;
    if (entries.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            Text(
              context.s.emptyChatTitle,
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: OcSpace.sm),
            Text(
              context.s.emptyChatBody,
              style: Theme.of(context).textTheme.bodyMedium
                  ?.copyWith(color: c.textSecondary),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      );
    }
    return ListView.builder(
      controller: controller,
      padding: const EdgeInsets.symmetric(
        horizontal: OcSpace.lg,
        vertical: OcSpace.lg,
      ),
      itemCount: entries.length,
      // RepaintBoundary isolates each bubble so the animated streaming cursor
      // does not repaint the whole timeline on every frame.
      itemBuilder: (BuildContext context, int index) => RepaintBoundary(
        key: ValueKey<String>(entries[index].id),
        child: MessageBubble(entry: entries[index]),
      ),
    );
  }
}

class _ContextPanel extends ConsumerStatefulWidget {
  const _ContextPanel({required this.initialTab, this.scrollController});
  final int initialTab;
  final ScrollController? scrollController;

  @override
  ConsumerState<_ContextPanel> createState() => _ContextPanelState();
}

class _ContextPanelState extends ConsumerState<_ContextPanel>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(
    length: 3,
    vsync: this,
    initialIndex: widget.initialTab.clamp(0, 2),
  );

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final OcColors c = context.oc;
    // Watch (not snapshot): tabs stay live during streaming turns (OC-020).
    final SessionState session = ref.watch(sessionProvider);
    return Column(
      children: <Widget>[
        TabBar(
          controller: _tabs,
          tabs: const <Tab>[
            Tab(text: 'Diff'),
            Tab(text: 'Terminal'),
            Tab(text: 'Arquivos'),
          ],
        ),
        Expanded(
          child: TabBarView(
            controller: _tabs,
            children: <Widget>[
              _DiffTab(entries: session.entries, colors: c),
              _TerminalTab(entries: session.entries, colors: c),
              _FilesTab(client: null, colors: c),
            ],
          ),
        ),
      ],
    );
  }
}

class _DiffTab extends StatelessWidget {
  const _DiffTab({required this.entries, required this.colors});
  final List<ChatEntry> entries;
  final OcColors colors;

  @override
  Widget build(BuildContext context) {
    final List<FileDiff> allDiffs = <FileDiff>[];
    for (final ChatEntry e in entries) {
      for (final FileChangeEntry change in e.changes) {
        final String diff = change.diff ?? '';
        if (diff.isNotEmpty) allDiffs.addAll(parseUnifiedDiff(diff));
      }
    }
    if (allDiffs.isEmpty) {
      return const Center(child: Text('Sem alterações ainda'));
    }
    return ListView(
      padding: const EdgeInsets.all(OcSpace.md),
      children: <Widget>[DiffView(diffs: allDiffs, readOnly: true)],
    );
  }
}

class _TerminalTab extends StatelessWidget {
  const _TerminalTab({required this.entries, required this.colors});
  final List<ChatEntry> entries;
  final OcColors colors;

  @override
  Widget build(BuildContext context) {
    final List<ChatEntry> commands = entries
        .where((ChatEntry e) => e.kind == ChatEntryKind.command)
        .toList();
    if (commands.isEmpty) {
      return const Center(child: Text('Nenhum comando executado'));
    }
    return ListView.builder(
      padding: const EdgeInsets.all(OcSpace.md),
      itemCount: commands.length,
      itemBuilder: (BuildContext context, int index) =>
          CommandCard(entry: commands[index]),
    );
  }
}

class _FilesTab extends StatelessWidget {
  const _FilesTab({required this.client, required this.colors});
  final CodexClient? client;
  final OcColors colors;

  @override
  Widget build(BuildContext context) {
    return const Center(child: Text('Use @ no composer para buscar arquivos'));
  }
}

class _ModelChip extends StatelessWidget {
  const _ModelChip({required this.label, required this.onTap});
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final OcColors c = context.oc;
    return ActionChip(
      label: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 180),
        child: Text(
          label,
          style: TextStyle(fontSize: 12, color: c.textPrimary),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      backgroundColor: c.surfaceHigh,
      side: BorderSide(color: c.border),
      onPressed: onTap,
    );
  }
}

class _StatusRow extends StatelessWidget {
  const _StatusRow(this.k, this.v);
  final String k;
  final String v;

  @override
  Widget build(BuildContext context) {
    final OcColors c = context.oc;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: <Widget>[
          SizedBox(
            width: 110,
            child: Text(k, style: Theme.of(context).textTheme.labelMedium),
          ),
          Expanded(
            child: Text(
              v,
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: c.textPrimary),
            ),
          ),
        ],
      ),
    );
  }
}

/// Settings bridge so the chat can read/write provider values without dragging
/// the whole settings store into this file.
class _SettingsAdapter implements AppSettingsLike {
  _SettingsAdapter(this._ref);
  final WidgetRef _ref;

  @override
  String get model => _ref.read(settingsProvider).defaultModel;
  @override
  String get effort => _ref.read(settingsProvider).reasoningEffort;
  @override
  String get approvalPolicy => _ref.read(settingsProvider).approvalPolicy;
  @override
  String get sandboxMode => _ref.read(settingsProvider).sandboxMode;

  @override
  void apply(String model, String effort) {
    // Clone before mutating: assigning the mutated live instance back never
    // notifies listeners (identical check), so the change did not propagate
    // to other widgets nor reach the app-level persistence listener.
    final AppSettings next = _ref.read(settingsProvider).copy()
      ..defaultModel = model
      ..reasoningEffort = effort;
    _ref.read(settingsProvider.notifier).state = next;
  }

  @override
  void applyPolicy(String policy, String sandbox) {
    final AppSettings next = _ref.read(settingsProvider).copy()
      ..approvalPolicy = policy
      ..sandboxMode = sandbox;
    _ref.read(settingsProvider.notifier).state = next;
  }
}

abstract class AppSettingsLike {
  String get model;
  String get effort;
  String get approvalPolicy;
  String get sandboxMode;
  void apply(String model, String effort);
  void applyPolicy(String policy, String sandbox);
}

/// Compact-mode context tabs (Diff/Terminal/Arquivos) extracted from the chat
/// build (OC-036).
class _ContextTabsRow extends StatelessWidget {
  const _ContextTabsRow({required this.onPick, required this.labels});
  final ValueChanged<int> onPick;
  final AppStrings labels;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: <Widget>[
        for (final (int, String) tab in <(int, String)>[
          (0, labels.diff),
          (1, labels.terminal),
          (2, labels.files),
        ])
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: ActionChip(
              label: Text(tab.$2),
              onPressed: () => onPick(tab.$1),
            ),
          ),
      ],
    );
  }
}
