part of '../feature_panel.dart';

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

  late AppStrings _strings;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _strings = context.s;
  }

  Future<void> _load() async {
    setState(() {
      _error = null;
      _config = null;
      _usedPercent = null;
    });
    try {
      final CodexClient? client = await widget.ensureClient();
      if (client == null) throw StateError(_strings.panelUnavailable);
      final Map<String, dynamic> config = await client.configRead();
      final double? used = await client.rateLimitUsedPercent();
      if (!mounted) return;
      setState(() {
        _config = config;
        _usedPercent = used;
      });
    } catch (e) {
      if (!mounted) return;
      Logger().d('config/read: $e');
      setState(() => _error = _strings.panelLoadError);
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
        (_config!['model'] as String?) ?? _strings.configDefault;
    final String effort =
        (_config!['model_reasoning_effort'] as String?) ?? '—';
    final String approval = (_config!['approval_policy'] as String?) ?? '—';
    final String sandbox = (_config!['sandbox_mode'] as String?) ?? '—';

    return ListView(
      padding: const EdgeInsets.all(OcSpace.lg),
      children: <Widget>[
        Text(
          _strings.sessionLabel,
          style: Theme.of(context).textTheme.titleSmall,
        ),
        const SizedBox(height: OcSpace.sm),
        _kv(_strings.model, '$model · $effort', c),
        _kv(_strings.approvalPolicy, approval, c),
        _kv(_strings.sandboxMode, sandbox, c),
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
                      '${_usedPercent!.toStringAsFixed(0)} ${_strings.windowUsage}',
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
