part of '../feature_panel.dart';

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

  late AppStrings _strings;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _strings = context.s;
  }

  Future<void> _load() async {
    setState(() {
      _error = null;
      _models = null;
    });
    try {
      final CodexClient? client = await widget.ensureClient();
      if (client == null) throw StateError(_strings.panelUnavailable);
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
      // Friendly message in the UI; raw detail goes to the log (OC-032).
      Logger().d('model/list · config/read: $e');
      setState(() => _error = _strings.panelLoadError);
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
            .showSnackBar(SnackBar(content: Text(_strings.saveFailed)));
        Logger().d('models_tab save: $e');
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
      return _Empty(context.s.noModels);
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
