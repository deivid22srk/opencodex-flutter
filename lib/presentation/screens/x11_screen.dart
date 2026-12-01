/// X11 / Ambiente gráfico: start Xvfb + x11vnc inside the Debian rootfs, watch
/// the live framebuffer and send pointer/keyboard input back to the agent's
/// desktop. Opened from the chat screen (button or `/x11`).
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/x11/rfb_client.dart';
import '../../core/x11/rfb_protocol.dart';
import '../../core/x11/x11_provider.dart';
import '../../core/x11/x11_server.dart';
import '../../core/runtime/gpu_acceleration.dart';
import '../../design_system/oc_dimens.dart';
import '../../design_system/oc_palette.dart';
import '../../design_system/oc_typography.dart';
import '../../design_system/theme.dart';
import '../../l10n/app_strings.dart';
import '../widgets/x11_frame_view.dart';

class X11Screen extends ConsumerStatefulWidget {
  const X11Screen({super.key});

  @override
  ConsumerState<X11Screen> createState() => _X11ScreenState();
}

class _X11ScreenState extends ConsumerState<X11Screen> {
  int _buttonMask = 1;
  final TextEditingController _hostCtrl = TextEditingController(
    text: '127.0.0.1',
  );
  final TextEditingController _portCtrl = TextEditingController(text: '5900');
  final TextEditingController _keyCtrl = TextEditingController();

  @override
  void dispose() {
    _hostCtrl.dispose();
    _portCtrl.dispose();
    _keyCtrl.dispose();
    super.dispose();
  }

  void _applyEndpoint() {
    final int? port = int.tryParse(_portCtrl.text.trim());
    ref
        .read(x11Provider.notifier)
        .setEndpoint(host: _hostCtrl.text.trim(), port: port ?? 5900);
  }

  @override
  Widget build(BuildContext context) {
    final OcColors c = context.oc;
    final AppStrings s = context.s;
    final X11State state = ref.watch(x11Provider).value ?? const X11State();
    final X11Controller controller = ref.read(x11Provider.notifier);

    return Scaffold(
      backgroundColor: c.background,
      appBar: AppBar(
        title: Text(s.x11Title),
        actions: <Widget>[
          IconButton(
            tooltip: s.status,
            icon: const Icon(Icons.help_outline_rounded, size: 20),
            onPressed: () => _showHelp(s, c),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(OcSpace.lg),
        children: <Widget>[
          Text(s.x11Title, style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: OcSpace.sm),
          Text(
            s.x11AgentHint,
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: c.textSecondary),
          ),
          const SizedBox(height: OcSpace.lg),
          _ServerCard(state: state, colors: c, strings: s),
          const SizedBox(height: OcSpace.md),
          _GpuCard(state: state, colors: c, strings: s),
          const SizedBox(height: OcSpace.md),
          _ConnectionCard(
            state: state,
            colors: c,
            strings: s,
            hostController: _hostCtrl,
            portController: _portCtrl,
            onEndpointChanged: _applyEndpoint,
          ),
          const SizedBox(height: OcSpace.lg),
          _ViewerCard(
            state: state,
            colors: c,
            strings: s,
            buttonMask: _buttonMask,
            onButtonChanged: (int mask) => setState(() => _buttonMask = mask),
            onPointer: (int x, int y, int mask) =>
                controller.sendPointer(x: x, y: y, mask: mask),
          ),
          const SizedBox(height: OcSpace.md),
          _KeyboardCard(
            colors: c,
            strings: s,
            controller: controller,
            textController: _keyCtrl,
          ),
          const SizedBox(height: OcSpace.lg),
          _LogsCard(state: state, colors: c, strings: s),
          const SizedBox(height: OcSpace.md),
          _InfoCard(colors: c, strings: s),
          const SizedBox(height: OcSpace.xxxl),
        ],
      ),
    );
  }

  void _showHelp(AppStrings s, OcColors c) {
    showDialog<void>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: Text(s.x11Title),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(s.x11AgentHint),
              const SizedBox(height: OcSpace.md),
              SelectableText(
                'DISPLAY=:99 xterm &\n'
                'DISPLAY=:99 firefox --no-sandbox &\n'
                'DISPLAY=:99 python3 app.py',
                style: OcType.mono(brightness: c.brightness, size: 12),
              ),
              const SizedBox(height: OcSpace.md),
              Text(s.x11Limitations),
            ],
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(s.close, style: TextStyle(color: c.accent)),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Cards
// ---------------------------------------------------------------------------

Widget _card({required OcColors colors, required Widget child}) {
  return Container(
    padding: const EdgeInsets.all(OcSpace.lg),
    decoration: BoxDecoration(
      color: colors.surface,
      borderRadius: BorderRadius.circular(OcRadius.lg),
      border: Border.all(color: colors.border),
    ),
    child: child,
  );
}

class _ServerCard extends ConsumerWidget {
  const _ServerCard({
    required this.state,
    required this.colors,
    required this.strings,
  });

  final X11State state;
  final OcColors colors;
  final AppStrings strings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final X11Controller controller = ref.read(x11Provider.notifier);
    final bool running = state.serverRunning;
    final bool busy =
        state.serverState == X11ServerState.starting || state.installing;
    final Color dot = running
        ? colors.success
        : state.serverState == X11ServerState.failed || state.error != null
        ? colors.danger
        : busy
        ? colors.info
        : colors.textTertiary;
    final String label = switch (state.serverState) {
      X11ServerState.running => strings.x11ServerRunning,
      X11ServerState.starting => strings.x11ServerStarting,
      X11ServerState.failed => strings.x11ServerFailed,
      X11ServerState.stopped => strings.x11ServerStopped,
    };

    return _card(
      colors: colors,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(shape: BoxShape.circle, color: dot),
              ),
              const SizedBox(width: OcSpace.sm),
              Expanded(
                child: Text(
                  label,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
            ],
          ),
          const SizedBox(height: OcSpace.md),
          Wrap(
            spacing: OcSpace.sm,
            runSpacing: OcSpace.sm,
            children: <Widget>[
              if (!running && !busy)
                FilledButton.icon(
                  icon: const Icon(Icons.play_arrow_rounded, size: 18),
                  label: Text(strings.x11StartServer),
                  onPressed: () => controller.startServer(),
                ),
              if (running)
                OutlinedButton.icon(
                  icon: const Icon(Icons.power_settings_new_rounded, size: 18),
                  label: Text(strings.x11StopServer),
                  onPressed: () => controller.stopServer(),
                ),
              if (!state.packagesReady && !busy)
                OutlinedButton.icon(
                  icon: const Icon(Icons.download_rounded, size: 18),
                  label: Text(strings.x11InstallPackages),
                  onPressed: () => controller.installPackages(),
                ),
              if (busy)
                SizedBox(
                  width: 180,
                  child: LinearProgressIndicator(
                    backgroundColor: colors.surfaceOverlay,
                  ),
                ),
            ],
          ),
          if (!state.packagesReady) ...<Widget>[
            const SizedBox(height: OcSpace.sm),
            Text(
              strings.x11PackagesMissing,
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: colors.warning),
            ),
          ],
          if (state.error != null) ...<Widget>[
            const SizedBox(height: OcSpace.sm),
            Text(
              state.error!,
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: colors.danger),
            ),
            TextButton(
              onPressed: controller.clearError,
              child: Text(strings.close),
            ),
          ],
        ],
      ),
    );
  }
}

/// GPU card: shows whether the guest reached hardware Turnip via Zink (the
/// same mechanism Termux uses) or fell back to software rendering.
class _GpuCard extends ConsumerWidget {
  const _GpuCard({
    required this.state,
    required this.colors,
    required this.strings,
  });

  final X11State state;
  final OcColors colors;
  final AppStrings strings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final GpuStatus gpu = state.gpu;
    final bool ready = gpu.hardwareReady;
    final bool vulkanOnly = !ready && gpu.vulkanReady;
    final Color tone = ready
        ? colors.success
        : vulkanOnly
        ? colors.warning
        : colors.textTertiary;

    return _card(
      colors: colors,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(
                ready
                    ? Icons.memory_rounded
                    : vulkanOnly
                    ? Icons.warning_amber_rounded
                    : Icons.developer_board_outlined,
                size: 18,
                color: tone,
              ),
              const SizedBox(width: OcSpace.sm),
              Expanded(
                child: Text(
                  strings.x11GpuTitle,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
            ],
          ),
          const SizedBox(height: OcSpace.sm),
          Text(
            gpu.summary,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(color: tone),
          ),
          if (gpu.renderer != null)
            Text(gpu.renderer!, style: Theme.of(context).textTheme.bodySmall),
          if (gpu.apiVersion != null)
            Text(
              'Vulkan ${gpu.apiVersion}',
              style: Theme.of(context).textTheme.labelSmall
                  ?.copyWith(color: colors.textSecondary),
            ),
          if (gpu.probeError != null) ...<Widget>[
            const SizedBox(height: OcSpace.sm),
            Text(
              gpu.probeError!,
              style: Theme.of(context).textTheme.labelSmall
                  ?.copyWith(color: colors.danger),
            ),
          ],
          const SizedBox(height: OcSpace.sm),
          Text(
            strings.x11GpuHint,
            style: Theme.of(context).textTheme.labelSmall
                ?.copyWith(color: colors.textSecondary),
          ),
          const SizedBox(height: OcSpace.md),
          Wrap(
            spacing: OcSpace.sm,
            runSpacing: OcSpace.sm,
            children: <Widget>[
              OutlinedButton.icon(
                icon: const Icon(Icons.speed_rounded, size: 18),
                label: Text(strings.x11GpuProbe),
                onPressed: state.probingGpu
                    ? null
                    : () => ref.read(x11Provider.notifier).probeGpu(),
              ),
              if (state.probingGpu)
                SizedBox(
                  width: 120,
                  child: LinearProgressIndicator(
                    backgroundColor: colors.surfaceOverlay,
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ConnectionCard extends StatelessWidget {
  const _ConnectionCard({
    required this.state,
    required this.colors,
    required this.strings,
    required this.hostController,
    required this.portController,
    required this.onEndpointChanged,
  });

  final X11State state;
  final OcColors colors;
  final AppStrings strings;
  final TextEditingController hostController;
  final TextEditingController portController;
  final VoidCallback onEndpointChanged;

  @override
  Widget build(BuildContext context) {
    // Consumer downstream (the viewer) rebuilds on state changes; this card
    // only needs the notifier for its actions.
    return Consumer(
      builder: (BuildContext context, WidgetRef ref, _) {
        final X11Controller controller = ref.read(x11Provider.notifier);
        final VncStatus status = state.vnc.status;
        final String label = switch (status) {
          VncStatus.connected => strings.x11Connected,
          VncStatus.connecting => strings.x11Connecting,
          VncStatus.failed => strings.x11VncFailed,
          VncStatus.disconnected => strings.x11Disconnected,
        };
        return _card(
          colors: colors,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Icon(
                    Icons.desktop_windows_outlined,
                    size: 17,
                    color: colors.textSecondary,
                  ),
                  const SizedBox(width: OcSpace.sm),
                  Text(
                    label,
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      color: status == VncStatus.connected
                          ? colors.success
                          : status == VncStatus.failed
                          ? colors.danger
                          : colors.textPrimary,
                    ),
                  ),
                ],
              ),
              if (state.vnc.message != null) ...<Widget>[
                const SizedBox(height: 4),
                Text(
                  state.vnc.message!,
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: colors.textSecondary),
                ),
              ],
              const SizedBox(height: OcSpace.md),
              Row(
                children: <Widget>[
                  Expanded(
                    flex: 3,
                    child: TextField(
                      controller: hostController,
                      onChanged: (_) => onEndpointChanged(),
                      decoration: InputDecoration(
                        labelText: 'Host',
                        border: const OutlineInputBorder(),
                        isDense: true,
                      ),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                  const SizedBox(width: OcSpace.sm),
                  Expanded(
                    flex: 2,
                    child: TextField(
                      controller: portController,
                      keyboardType: TextInputType.number,
                      onChanged: (_) => onEndpointChanged(),
                      decoration: InputDecoration(
                        labelText: 'Porta',
                        border: const OutlineInputBorder(),
                        isDense: true,
                      ),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: OcSpace.md),
              Wrap(
                spacing: OcSpace.sm,
                children: <Widget>[
                  FilledButton.icon(
                    icon: const Icon(Icons.link_rounded, size: 18),
                    label: Text(strings.x11Connect),
                    onPressed: status == VncStatus.connecting
                        ? null
                        : () => controller.connect(),
                  ),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.link_off_rounded, size: 18),
                    label: Text(strings.x11Disconnect),
                    onPressed: status == VncStatus.disconnected
                        ? null
                        : () => controller.disconnect(),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

class _ViewerCard extends StatelessWidget {
  const _ViewerCard({
    required this.state,
    required this.colors,
    required this.strings,
    required this.buttonMask,
    required this.onButtonChanged,
    required this.onPointer,
  });

  final X11State state;
  final OcColors colors;
  final AppStrings strings;
  final int buttonMask;
  final ValueChanged<int> onButtonChanged;
  final void Function(int x, int y, int mask) onPointer;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(strings.x11Mouse, style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: OcSpace.sm),
        Wrap(
          spacing: OcSpace.sm,
          children: <Widget>[
            for (final (int mask, String label) in <(int, String)>[
              (1, strings.x11Left),
              (2, strings.x11Middle),
              (4, strings.x11Right),
            ])
              ChoiceChip(
                label: Text(label),
                selected: buttonMask == mask,
                onSelected: (_) => onButtonChanged(mask),
              ),
          ],
        ),
        const SizedBox(height: OcSpace.md),
        AspectRatio(
          aspectRatio: 16 / 9,
          child: Container(
            decoration: BoxDecoration(
              color: colors.codeBackground,
              borderRadius: BorderRadius.circular(OcRadius.md),
              border: Border.all(color: colors.borderStrong),
            ),
            clipBehavior: Clip.antiAlias,
            child: state.framebuffer == null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(OcSpace.lg),
                      child: Text(
                        strings.x11NoFrame,
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodySmall
                            ?.copyWith(color: colors.textTertiary),
                      ),
                    ),
                  )
                : X11FrameView(
                    frame: state.framebuffer,
                    buttonMask: buttonMask,
                    onPointer: onPointer,
                  ),
          ),
        ),
      ],
    );
  }
}

class _KeyboardCard extends StatelessWidget {
  const _KeyboardCard({
    required this.colors,
    required this.strings,
    required this.controller,
    required this.textController,
  });

  final OcColors colors;
  final AppStrings strings;
  final X11Controller controller;
  final TextEditingController textController;

  @override
  Widget build(BuildContext context) {
    return _card(
      colors: colors,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          TextField(
            controller: textController,
            decoration: InputDecoration(
              labelText: strings.x11KeyboardHint,
              border: const OutlineInputBorder(),
              isDense: true,
              suffixIcon: IconButton(
                tooltip: strings.x11KeyboardSend,
                icon: const Icon(Icons.send_rounded, size: 18),
                onPressed: () {
                  controller.sendText(textController.text);
                  textController.clear();
                },
              ),
            ),
            onSubmitted: (String value) {
              controller.sendText(value);
              textController.clear();
            },
          ),
          const SizedBox(height: OcSpace.sm),
          Wrap(
            spacing: OcSpace.sm,
            children: <Widget>[
              for (final (String label, int keysym) in <(String, int)>[
                ('Enter', X11Keysym.enter),
                ('Tab', X11Keysym.tab),
                ('Esc', X11Keysym.escape),
                ('⌫', X11Keysym.backSpace),
              ])
                ActionChip(
                  label: Text(label),
                  onPressed: () => controller.sendSpecialKey(keysym),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _LogsCard extends StatelessWidget {
  const _LogsCard({
    required this.state,
    required this.colors,
    required this.strings,
  });

  final X11State state;
  final OcColors colors;
  final AppStrings strings;

  @override
  Widget build(BuildContext context) {
    return _card(
      colors: colors,
      child: ExpansionTile(
        tilePadding: EdgeInsets.zero,
        title: Text(
          strings.x11Logs,
          style: Theme.of(context).textTheme.titleSmall,
        ),
        children: <Widget>[
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(OcSpace.sm),
            color: colors.codeBackground,
            child: SelectableText(
              state.serverLogs.isEmpty ? '—' : state.serverLogs.join('\n'),
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: colors.textSecondary),
            ),
          ),
        ],
      ),
    );
  }
}

class _InfoCard extends StatelessWidget {
  const _InfoCard({required this.colors, required this.strings});

  final OcColors colors;
  final AppStrings strings;

  @override
  Widget build(BuildContext context) {
    return _card(
      colors: colors,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            strings.x11Limitations,
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: colors.textSecondary),
          ),
          const SizedBox(height: OcSpace.md),
          SelectableText(
            'Xvfb :99 -screen 0 1280x720x24\n'
            'x11vnc -forever -nopw -rfbport 5900 -display :99',
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: colors.info),
          ),
        ],
      ),
    );
  }
}
