part of '../feature_panel.dart';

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

  late AppStrings _strings;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _strings = context.s;
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final CodexClient? client = await widget.ensureClient();
      if (client == null) throw StateError(_strings.panelUnavailable);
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

  // Strings resolved from the didChangeDependencies cache (no context after
  // async gaps).
  String? get _riskWarning {
    if (_approval == 'never' && _sandbox == 'danger-full-access') {
      return _strings.riskFullFull;
    }
    if (_approval == 'never') {
      return _strings.riskOffFull;
    }
    if (_sandbox != null && _sandbox != 'danger-full-access') {
      return _strings.sandboxWarning(_sandbox!);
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
            .showSnackBar(SnackBar(content: Text(_strings.saveFailed)));
        Logger().d('security_tab save: $e');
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
          _strings.approvalLabel,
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
                        ? _strings.approvalOnRequestHint
                        : _strings.approvalNeverHint,
                    style: Theme.of(context).textTheme.labelSmall
                        ?.copyWith(color: c.textSecondary),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: OcSpace.lg),
        Text(
          _strings.sandboxLabel,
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
                        ? _strings.riskFull
                        : _strings.sandboxNoIsolation,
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
