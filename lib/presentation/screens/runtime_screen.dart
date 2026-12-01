/// Runtime screen: the virtual environment (rootfs + proot + Codex) —
/// install, power on/off, packages (versions) and logs.
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../application/providers.dart';
import '../../core/runtime/runtime_config.dart';
import '../../design_system/oc_dimens.dart';
import '../../design_system/oc_palette.dart';
import '../../design_system/oc_typography.dart';
import '../../design_system/theme.dart';
import '../../l10n/app_strings.dart';
import '../widgets/oc_page_header.dart';

class RuntimeScreen extends ConsumerWidget {
  const RuntimeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final OcColors c = context.oc;
    final AppStrings s = context.s;
    final RuntimeState runtime =
        ref.watch(runtimeProvider).value ?? const RuntimeState();

    return Scaffold(
      backgroundColor: c.background,
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.only(bottom: OcSpace.lg),
          children: <Widget>[
            OcPageHeader(
              title: s.runtime,
              subtitle:
                  'Ambiente Debian arm64 em proot com o binário oficial do Codex '
                  '(${OcRuntimeConfig.codexVersion}). Isolamento: rootfs próprio; '
                  'as barreiras humanas são as aprovações na UI.',
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: OcSpace.lg),
              child: _StatusCard(runtime: runtime, colors: c),
            ),
            const SizedBox(height: OcSpace.lg),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: OcSpace.lg),
              child: _PackagesCard(colors: c),
            ),
            const SizedBox(height: OcSpace.lg),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: OcSpace.lg),
              child: _LogsCard(runtime: runtime, colors: c),
            ),
            const SizedBox(height: OcSpace.xxxl),
          ],
        ),
      ),
    );
  }
}

class _StatusCard extends ConsumerWidget {
  const _StatusCard({required this.runtime, required this.colors});
  final RuntimeState runtime;
  final OcColors colors;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppStrings s = context.s;
    final RuntimeStatus status = runtime.status;
    final RuntimeInstalling? inst = status is RuntimeInstalling ? status : null;
    final RuntimeError? err = status is RuntimeError ? status : null;
    final bool running = status is RuntimeRunning;
    final bool installing = inst != null;
    final bool notInstalled = status is RuntimeNotInstalled;
    final bool errored = err != null;

    return Container(
      padding: const EdgeInsets.all(OcSpace.lg),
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
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: running
                      ? colors.success
                      : errored
                      ? colors.danger
                      : installing
                      ? colors.info
                      : colors.textTertiary,
                ),
              ),
              const SizedBox(width: 8),
              // Expanded: the error message can now include the stderr tail
              // and must wrap instead of overflowing the Row.
              Expanded(
                child: Text(
                  running
                      ? s.runtimeRunning
                      : installing
                      ? '${s.installing} ${(inst.fraction * 100).toStringAsFixed(0)}%'
                      : notInstalled
                      ? s.runtimeNotInstalled
                      : errored
                      ? err.message
                      : s.runtimeReady,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
            ],
          ),
          // Action buttons live on their own Wrap: side-by-side with the
          // status text they overflowed 320dp exactly on the error state.
          if (running || (!installing)) ...<Widget>[
            const SizedBox(height: OcSpace.md),
            Wrap(
              spacing: OcSpace.sm,
              runSpacing: OcSpace.sm,
              children: <Widget>[
                if (running)
                  OutlinedButton.icon(
                    icon: const Icon(
                      Icons.power_settings_new_rounded,
                      size: 18,
                    ),
                    label: Text(s.stopRuntime),
                    onPressed: () => ref.read(runtimeProvider.notifier).stop(),
                  ),
                if (!installing)
                  FilledButton.icon(
                    icon: const Icon(Icons.play_arrow_rounded, size: 18),
                    label: Text(
                      notInstalled ? s.installRuntime : s.startRuntime,
                    ),
                    onPressed: () async {
                      final RuntimeController controller = ref.read(
                        runtimeProvider.notifier,
                      );
                      if (notInstalled) {
                        await controller.install();
                      }
                      try {
                        await controller.start();
                      } catch (e) {
                        // state updated by controller
                      }
                    },
                  ),
                // After a failure (e.g. the runtime exited right after the
                // spawn), offer an explicit heal path: reinstall fills any
                // gap left by a broken/aborted install without re-downloading
                // cached pieces.
                if (errored)
                  OutlinedButton.icon(
                    icon: const Icon(Icons.build_circle_outlined, size: 18),
                    label: Text(context.s.reinstall),
                    onPressed: () =>
                        ref.read(runtimeProvider.notifier).install(),
                  ),
              ],
            ),
          ],
          if (installing) ...<Widget>[
            const SizedBox(height: OcSpace.md),
            LinearProgressIndicator(
              value: inst.fraction,
              backgroundColor: colors.surfaceOverlay,
            ),
            const SizedBox(height: OcSpace.xs),
            Text(inst.stepLabel, style: Theme.of(context).textTheme.labelSmall),
          ],
        ],
      ),
    );
  }
}

class _PackagesCard extends StatelessWidget {
  const _PackagesCard({required this.colors});
  final OcColors colors;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(OcSpace.lg),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(OcRadius.lg),
        border: Border.all(color: colors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text('Pacotes', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: OcSpace.sm),
          _PackageRow(
            name: 'rootfs-debian-arm64',
            version: 'rootfs-v1 (trixie minbase)',
            colors: colors,
          ),
          _PackageRow(
            name: 'proot',
            version: 'Termux bundle (libproot.so + loader)',
            colors: colors,
          ),
          _PackageRow(
            name: 'codex app-server',
            version: 'rust-v${OcRuntimeConfig.codexVersion} (musl aarch64)',
            colors: colors,
          ),
          _PackageRow(
            name: 'codex-code-mode-host',
            version: 'rust-v${OcRuntimeConfig.codexVersion}',
            colors: colors,
          ),
        ],
      ),
    );
  }
}

class _PackageRow extends StatelessWidget {
  const _PackageRow({
    required this.name,
    required this.version,
    required this.colors,
  });
  final String name;
  final String version;
  final OcColors colors;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: <Widget>[
          Icon(
            Icons.inventory_2_outlined,
            size: 15,
            color: colors.textTertiary,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              name,
              style: OcType.monoChip(brightness: colors.brightness, size: 12.5),
            ),
          ),
          Expanded(
            child: Text(
              version,
              style: Theme.of(context).textTheme.bodySmall,
              textAlign: TextAlign.right,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}

class _LogsCard extends StatelessWidget {
  const _LogsCard({required this.runtime, required this.colors});
  final RuntimeState runtime;
  final OcColors colors;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(OcSpace.md),
      decoration: BoxDecoration(
        color: colors.codeBackground,
        borderRadius: BorderRadius.circular(OcRadius.lg),
        border: Border.all(color: colors.border),
      ),
      constraints: const BoxConstraints(minHeight: 160, maxHeight: 320),
      child: runtime.logs.isEmpty
          ? Center(
              child: Text(
                'Sem logs ainda — os stderr do proot aparecem aqui.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            )
          : ListView.builder(
              itemCount: runtime.logs.length,
              itemBuilder: (BuildContext context, int index) => Text(
                runtime.logs[index],
                style: OcType.mono(
                  brightness: colors.brightness,
                  size: 11,
                  color: colors.textSecondary,
                ),
              ),
            ),
    );
  }
}
