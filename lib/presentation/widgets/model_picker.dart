/// Model picker + approval/sandbox pickers backed by the app-server's
/// `model/list` and `config/*` (with honest fallbacks).
library;

import 'package:material_ui/material_ui.dart';

import '../../core/codex/codex_client.dart';
import '../../design_system/oc_dimens.dart';
import '../../design_system/oc_palette.dart';
import '../../design_system/oc_typography.dart';
import '../../design_system/theme.dart';
import '../../l10n/app_strings.dart';

class ModelOption {
  ModelOption({
    required this.id,
    required this.display,
    this.efforts = const <String>[],
  });
  final String id;
  final String display;
  final List<String> efforts;
}

class ModelPickerSheet extends StatefulWidget {
  const ModelPickerSheet({
    super.key,
    required this.client,
    required this.currentModel,
    required this.currentEffort,
    required this.onSelect,
  });

  final CodexClient? client;
  final String currentModel;
  final String currentEffort;
  final void Function(String model, String effort) onSelect;

  @override
  State<ModelPickerSheet> createState() => _ModelPickerSheetState();
}

class _ModelPickerSheetState extends State<ModelPickerSheet> {
  List<ModelOption> _models = const <ModelOption>[];
  bool _loading = true;
  String? _error;
  String? _selected;
  String? _effort;

  @override
  void initState() {
    super.initState();
    _selected = widget.currentModel;
    _effort = widget.currentEffort;
    _load();
  }

  Future<void> _load() async {
    if (widget.client == null) {
      setState(() {
        _loading = false;
        _models = <ModelOption>[
          ModelOption(
            id: 'gpt-5-codex',
            display: 'GPT-5 Codex',
            efforts: <String>['low', 'medium', 'high'],
          ),
          ModelOption(
            id: 'gpt-5',
            display: 'GPT-5',
            efforts: <String>['low', 'medium', 'high'],
          ),
        ];
      });
      return;
    }
    try {
      final List<Map<String, dynamic>> raw = await widget.client!.listModels();
      if (!mounted) return;
      setState(() {
        _loading = false;
        _models = raw.map<ModelOption>((Map<String, dynamic> m) {
          final List<dynamic> efforts =
              m['supportedReasoningEfforts'] as List<dynamic>? ?? const [];
          return ModelOption(
            id: (m['id'] ?? m['model'] ?? '') as String,
            display:
                (m['displayName'] ?? m['display_name'] ?? m['id'] ?? '')
                    as String,
            efforts: efforts.cast<String>(),
          );
        }).toList();
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final OcColors c = context.oc;
    return Padding(
      padding: const EdgeInsets.fromLTRB(OcSpace.lg, 0, OcSpace.lg, OcSpace.lg),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(context.s.model, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: OcSpace.md),
          if (_loading)
            const Padding(
              padding: EdgeInsets.all(OcSpace.xl),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_error != null)
            Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text(
                  context.s.modelLoadError,
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: c.danger),
                ),
                const SizedBox(height: OcSpace.sm),
                OutlinedButton.icon(
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  label: Text(context.s.retry),
                  onPressed: () {
                    setState(() {
                      _error = null;
                      _loading = true;
                    });
                    _load();
                  },
                ),
              ],
            )
          else
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: _models.length,
                itemBuilder: (BuildContext context, int index) {
                  final ModelOption m = _models[index];
                  final bool selected = m.id == _selected;
                  return ListTile(
                    selected: selected,
                    leading: Icon(
                      selected
                          ? Icons.radio_button_checked_rounded
                          : Icons.radio_button_off_rounded,
                      color: selected ? c.accent : c.textTertiary,
                      size: 20,
                    ),
                    title: Text(m.display),
                    subtitle: Text(
                      m.id,
                      style: OcType.monoChip(
                        brightness: c.brightness,
                        size: 11,
                      ),
                    ),
                    onTap: () => setState(() {
                      _selected = m.id;
                      if (!m.efforts.contains(_effort)) {
                        _effort = m.efforts.isNotEmpty ? m.efforts.first : null;
                      }
                    }),
                  );
                },
              ),
            ),
          if (_effort != null) ...<Widget>[
            const SizedBox(height: OcSpace.sm),
            Text(
              context.s.reasoningEffort,
              style: Theme.of(context).textTheme.labelSmall,
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              children: <Widget>[
                for (final String effort
                    in (_models
                            .where((ModelOption m) => m.id == _selected)
                            .firstOrNull
                            ?.efforts ??
                        const <String>['low', 'medium', 'high']))
                  ChoiceChip(
                    label: Text(effort),
                    selected: _effort == effort,
                    onSelected: (bool v) => setState(() => _effort = effort),
                  ),
              ],
            ),
          ],
          const SizedBox(height: OcSpace.lg),
          FilledButton(
            onPressed: _selected == null
                ? null
                : () => widget.onSelect(_selected!, _effort ?? 'medium'),
            child: Text(context.s.confirm),
          ),
        ],
      ),
    );
  }
}

/// Approval policy + sandbox picker (writes config via the client).
class ApprovalsSandboxSheet extends StatefulWidget {
  const ApprovalsSandboxSheet({
    super.key,
    required this.client,
    required this.approvalPolicy,
    required this.sandboxMode,
    required this.onSave,
  });

  final CodexClient? client;
  final String approvalPolicy;
  final String sandboxMode;
  final void Function(String policy, String sandbox) onSave;

  @override
  State<ApprovalsSandboxSheet> createState() => _ApprovalsSandboxSheetState();
}

class _ApprovalsSandboxSheetState extends State<ApprovalsSandboxSheet> {
  late String _policy = widget.approvalPolicy;
  late String _sandbox = widget.sandboxMode;

  static const List<(String, String, String)> _policies =
      <(String, String, String)>[
        (
          'on-request',
          'Sugerir (pedir aprovação)',
          'O agente pede aprovação para comandos e edições.',
        ),
        (
          'never',
          'Totalmente automático',
          'O agente executa sem perguntar. Barreira humana desligada.',
        ),
      ];

  static const List<(String, String, String)> _sandboxes =
      <(String, String, String)>[
        (
          'read-only',
          'Somente leitura',
          'Sem escrita (isolamento real não disponível sob proot).',
        ),
        (
          'workspace-write',
          'Escrita no workspace',
          'Escrita apenas no diretório do projeto.',
        ),
        (
          'danger-full-access',
          'Acesso total',
          'Necessário sob proot no Android.',
        ),
      ];

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(OcSpace.lg, 0, OcSpace.lg, OcSpace.lg),
      // Scrollable + SafeArea: with large text scale the two radio groups
      // exceed the sheet's max height (OC-022).
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                context.s.approvalPolicy,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: OcSpace.sm),
              RadioGroup<String>(
                groupValue: _policy,
                onChanged: (String? v) =>
                    setState(() => _policy = v ?? _policy),
                child: Column(
                  children: <Widget>[
                    for (final (String, String, String) p in _policies)
                      RadioListTile<String>(
                        value: p.$1,
                        title: Text(p.$2),
                        subtitle: Text(
                          p.$3,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: OcSpace.md),
              Text(
                context.s.sandboxMode,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: OcSpace.sm),
              RadioGroup<String>(
                groupValue: _sandbox,
                onChanged: (String? v) =>
                    setState(() => _sandbox = v ?? _sandbox),
                child: Column(
                  children: <Widget>[
                    for (final (String, String, String) s in _sandboxes)
                      RadioListTile<String>(
                        value: s.$1,
                        title: Text(s.$2),
                        subtitle: Text(
                          s.$3,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: OcSpace.lg),
              FilledButton(
                onPressed: () => widget.onSave(_policy, _sandbox),
                child: Text(context.s.save),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
