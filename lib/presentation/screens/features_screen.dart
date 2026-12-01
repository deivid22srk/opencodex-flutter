/// Experimental features panel — parity with `codex features list` /
/// `--enable` / `--disable`. Lists process-wide feature flags and lets the user
/// toggle them (applies to the running app-server process).
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../application/providers.dart';
import '../../core/codex/wire_types.dart';
import '../../design_system/oc_dimens.dart';
import '../../design_system/oc_palette.dart';
import '../../design_system/theme.dart';
import '../widgets/common.dart';

class FeaturesScreen extends ConsumerStatefulWidget {
  const FeaturesScreen({super.key});

  @override
  ConsumerState<FeaturesScreen> createState() => _FeaturesScreenState();
}

class _FeaturesScreenState extends ConsumerState<FeaturesScreen> {
  @override
  void initState() {
    super.initState();
    Future<void>.microtask(() => ref.read(featuresProvider.notifier).load());
  }

  @override
  Widget build(BuildContext context) {
    final OcColors c = context.oc;
    final AsyncValue<FeaturesState> async = ref.watch(featuresProvider);
    final FeaturesState state = async.value ?? const FeaturesState();

    return Scaffold(
      backgroundColor: c.background,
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
                  Icon(Icons.science_outlined, size: 22, color: c.accent),
                  const SizedBox(width: OcSpace.sm),
                  Expanded(
                    child: Text(
                      'Features experimentais',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Recarregar',
                    icon: const Icon(Icons.refresh_rounded),
                    onPressed: () => ref.read(featuresProvider.notifier).load(),
                  ),
                ],
              ),
            ),
            if (state.error != null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: OcSpace.lg),
                child: Container(
                  padding: const EdgeInsets.all(OcSpace.md),
                  decoration: BoxDecoration(
                    color: c.danger.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(OcRadius.md),
                    border: Border.all(color: c.danger.withValues(alpha: 0.4)),
                  ),
                  child: Row(
                    children: <Widget>[
                      Icon(
                        Icons.error_outline_rounded,
                        size: 18,
                        color: c.danger,
                      ),
                      const SizedBox(width: OcSpace.sm),
                      Expanded(child: Text(state.error!)),
                    ],
                  ),
                ),
              ),
            Expanded(
              child: state.busy && state.features.isEmpty
                  ? const Center(child: CircularProgressIndicator())
                  : state.features.isEmpty
                  ? EmptyState(
                      icon: Icon(
                        Icons.science_outlined,
                        size: 48,
                        color: c.textTertiary,
                      ),
                      title: 'Sem features',
                      body:
                          'Ligue o ambiente e recarregue para listar as features '
                          'experimentais do Codex.',
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.all(OcSpace.lg),
                      itemCount: state.features.length,
                      separatorBuilder: (_, _) =>
                          Divider(height: 1, color: c.border),
                      itemBuilder: (BuildContext context, int index) {
                        final ExperimentalFeature f = state.features[index];
                        return SwitchListTile(
                          value: f.enabled,
                          onChanged: (bool v) => ref
                              .read(featuresProvider.notifier)
                              .toggle(f.name, v),
                          title: Text(f.label),
                          subtitle: Text(
                            [
                              if (f.stage.isNotEmpty) f.stage,
                              if (f.description != null &&
                                  f.description!.trim().isNotEmpty)
                                f.description!.trim(),
                            ].join(' · '),
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                          secondary: Icon(
                            f.enabled
                                ? Icons.toggle_on_rounded
                                : Icons.toggle_off_outlined,
                            color: f.enabled ? c.accent : c.textTertiary,
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
