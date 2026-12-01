/// Onboarding: welcome → runtime setup (real progress) → login
/// (ChatGPT device-code primary, API key secondary) — ports the original
/// SetupScreen + LoginScreen flows.
library;

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../application/providers.dart';
import '../../core/runtime/runtime_config.dart';
import '../../design_system/oc_dimens.dart';

import '../../core/config/app_settings.dart';
import '../../design_system/oc_palette.dart';
import '../../design_system/oc_typography.dart';
import '../../design_system/theme.dart';
import '../../l10n/app_strings.dart';
import '../widgets/app_logo.dart';

class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  int _page = 0;

  void _finish() {
    // Clone before mutating: the provider listener in OpenCodexApp persists on
    // state changes, and a fresh instance guarantees the change is observed.
    final AppSettings current = ref.read(settingsProvider);
    final AppSettings settings = AppSettings.fromJson(current.toJson())
      ..compatApiKey = current.compatApiKey
      ..externalProviderKey = current.externalProviderKey
      ..githubToken = current.githubToken;
    settings.onboarded = true;
    ref.read(settingsProvider.notifier).state = settings;
    // Belt-and-suspenders: even if the app-level listener is not mounted yet
    // (e.g. the user finishes onboarding during the first frame), persist now.
    unawaited(SettingsStore(ref.read(prefsProvider)).save(settings));
    if (mounted) {
      Navigator.of(
        context,
        rootNavigator: true,
      ).popUntil((Route<dynamic> r) => r.isFirst);
      context.go('/');
    }
  }

  @override
  Widget build(BuildContext context) {
    final OcColors c = context.oc;
    final AppStrings s = context.s;
    return PopScope(
      canPop: false,
      child: Scaffold(
        backgroundColor: c.background,
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Padding(
                padding: const EdgeInsets.all(OcSpace.xxl),
                child: Column(
                  children: <Widget>[
                    Expanded(
                      child: switch (_page) {
                        0 => _WelcomePage(s: s, colors: c),
                        1 => _SetupPage(s: s, colors: c),
                        _ => _LoginPage(s: s, colors: c, onDone: _finish),
                      },
                    ),
                    Row(
                      children: <Widget>[
                        TextButton(onPressed: _finish, child: Text(s.skip)),
                        const Spacer(),
                        if (_page > 0)
                          TextButton(
                            onPressed: () => setState(() => _page--),
                            child: const Text('Voltar'),
                          ),
                        const SizedBox(width: OcSpace.sm),
                        FilledButton(
                          onPressed: () =>
                              setState(() => _page = (_page + 1).clamp(0, 2)),
                          child: Text(_page < 2 ? s.onboardingNext : s.start),
                        ),
                      ],
                    ),
                    const SizedBox(height: OcSpace.md),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: <Widget>[
                        for (int i = 0; i < 3; i++)
                          Container(
                            width: 8,
                            height: 8,
                            margin: const EdgeInsets.symmetric(horizontal: 4),
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: i == _page ? c.accent : c.surfaceOverlay,
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _WelcomePage extends StatelessWidget {
  const _WelcomePage({required this.s, required this.colors});
  final AppStrings s;
  final OcColors colors;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: <Widget>[
        const AppLogo(size: 88),
        const SizedBox(height: OcSpace.xl),
        Text(
          s.onboardWelcomeTitle,
          style: Theme.of(context).textTheme.headlineMedium,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: OcSpace.md),
        Text(
          s.onboardWelcomeBody,
          style: Theme.of(context).textTheme.bodyLarge
              ?.copyWith(color: colors.textSecondary),
          textAlign: TextAlign.center,
        ),
      ],
    );
  }
}

/// Setup page with REAL determinate progress driven by `runtimeProvider`
/// (fixes the missing download progress), including per-step label, MB detail,
/// percent and retry on error.
class _SetupPage extends ConsumerWidget {
  const _SetupPage({required this.s, required this.colors});
  final AppStrings s;
  final OcColors colors;

  Future<void> _install(WidgetRef ref) async {
    await ref.read(runtimeProvider.notifier).install();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final RuntimeState runtime =
        ref.watch(runtimeProvider).value ?? const RuntimeState();
    final bool installing = runtime.status is RuntimeInstalling;
    final bool failed = runtime.status is RuntimeError;
    // Success states: the environment is ready (or even running). Showing the
    // install button again after a completed download made it LOOK like the
    // app wanted to install everything a second time ("instalar novamente").
    final bool ready =
        runtime.status is RuntimeReady || runtime.status is RuntimeRunning;

    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Icon(
            failed
                ? Icons.error_outline_rounded
                : ready
                ? Icons.check_circle_rounded
                : Icons.cloud_download_outlined,
            size: 64,
            color: failed
                ? colors.danger
                : ready
                ? colors.success
                : colors.accent,
          ),
          const SizedBox(height: OcSpace.lg),
          Text(
            failed
                ? s.error
                : ready
                ? s.onboardSetupDone
                : s.onboardSetup,
            style: Theme.of(context).textTheme.headlineSmall,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: OcSpace.sm),
          if (installing) ...<Widget>[
            _ProgressCard(runtime: runtime, colors: colors),
          ] else if (failed) ...<Widget>[
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: OcSpace.md),
              child: Text(
                (runtime.status as RuntimeError).message,
                style: Theme.of(context).textTheme.bodyMedium
                    ?.copyWith(color: colors.textSecondary),
                textAlign: TextAlign.center,
              ),
            ),
            const SizedBox(height: OcSpace.lg),
            FilledButton.icon(
              icon: const Icon(Icons.refresh_rounded),
              label: Text(s.retry),
              onPressed: () => _install(ref),
            ),
          ] else if (ready) ...<Widget>[
            Text(
              runtime.status is RuntimeRunning
                  ? s.onboardSetupRunningBody
                  : s.onboardSetupDoneBody,
              style: Theme.of(context).textTheme.bodyMedium
                  ?.copyWith(color: colors.textSecondary),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: OcSpace.lg),
            Text(
              'Rootfs: ${OcRuntimeConfig.rootfsUrl.split('/').last}',
              style: Theme.of(context).textTheme.bodySmall,
              textAlign: TextAlign.center,
            ),
            Text(
              'Codex: v${OcRuntimeConfig.codexVersion} (arm64)',
              style: Theme.of(context).textTheme.bodySmall,
              textAlign: TextAlign.center,
            ),
          ] else ...<Widget>[
            Text(
              s.onboardSetupBody,
              style: Theme.of(context).textTheme.bodyMedium
                  ?.copyWith(color: colors.textSecondary),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: OcSpace.lg),
            Text(
              'Rootfs: ${OcRuntimeConfig.rootfsUrl.split('/').last}',
              style: Theme.of(context).textTheme.bodySmall,
              textAlign: TextAlign.center,
            ),
            Text(
              'Codex: v${OcRuntimeConfig.codexVersion} (arm64)',
              style: Theme.of(context).textTheme.bodySmall,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: OcSpace.xl),
            OutlinedButton.icon(
              icon: const Icon(Icons.download_rounded),
              label: Text(s.installRuntime),
              onPressed: () => _install(ref),
            ),
            const SizedBox(height: OcSpace.sm),
            Text(
              'Você também pode instalar depois, na tela Ambiente.',
              style: Theme.of(context).textTheme.labelSmall,
              textAlign: TextAlign.center,
            ),
          ],
        ],
      ),
    );
  }
}

class _ProgressCard extends StatelessWidget {
  const _ProgressCard({required this.runtime, required this.colors});
  final RuntimeState runtime;
  final OcColors colors;

  @override
  Widget build(BuildContext context) {
    final RuntimeInstalling st = runtime.status as RuntimeInstalling;
    final double pct = st.fraction * 100;
    return Container(
      padding: const EdgeInsets.all(OcSpace.lg),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(OcRadius.lg),
        border: Border.all(color: colors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              const SizedBox(width: OcSpace.md),
              Expanded(
                child: Text(
                  st.stepLabel.isEmpty ? 'Instalando…' : st.stepLabel,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ),
              Text(
                '${pct.toStringAsFixed(0)}%',
                style: Theme.of(context).textTheme.labelLarge?.copyWith(
                  color: colors.accent,
                  fontFeatures: const <FontFeature>[
                    FontFeature.tabularFigures(),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: OcSpace.md),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: st.fraction,
              minHeight: 6,
              backgroundColor: colors.surfaceOverlay,
              valueColor: AlwaysStoppedAnimation<Color>(colors.accent),
            ),
          ),
          if (runtime.logs.isNotEmpty) ...<Widget>[
            const SizedBox(height: OcSpace.sm),
            Text(
              runtime.logs.last,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: OcType.mono(
                brightness: colors.brightness,
                size: 10.5,
                color: colors.textSecondary,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Login page: ChatGPT device-code (primary) with the waiting card
/// (code + verification URL + copy + browser + cancel), API key secondary —
/// the real `account/login/start` flow from the original app.
class _LoginPage extends ConsumerStatefulWidget {
  const _LoginPage({
    required this.s,
    required this.colors,
    required this.onDone,
  });
  final AppStrings s;
  final OcColors colors;
  final VoidCallback onDone;

  @override
  ConsumerState<_LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends ConsumerState<_LoginPage> {
  final TextEditingController _keyCtrl = TextEditingController();
  bool _apiKeyMode = false;

  @override
  Widget build(BuildContext context) {
    final AppStrings s = widget.s;
    final AccountUiState account = ref.watch(accountProvider);
    final bool loggedIn = account.loggedIn || account.account != null;

    return Center(
      child: SingleChildScrollView(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Icon(
              loggedIn
                  ? Icons.check_circle_rounded
                  : Icons.person_outline_rounded,
              size: 64,
              color: loggedIn ? widget.colors.success : widget.colors.accent,
            ),
            const SizedBox(height: OcSpace.lg),
            Text(
              loggedIn ? s.loginDone : s.onboardKeyTitle,
              style: Theme.of(context).textTheme.headlineSmall,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: OcSpace.sm),
            Text(
              s.onboardKeyBody,
              style: Theme.of(context).textTheme.bodyMedium
                  ?.copyWith(color: widget.colors.textSecondary),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: OcSpace.xl),
            if (account.pendingLogin != null)
              _DeviceLoginCard(
                pending: account.pendingLogin!,
                colors: widget.colors,
                onCancel: () =>
                    ref.read(accountProvider.notifier).cancelPendingLogin(),
              )
            else if (loggedIn)
              FilledButton.icon(
                icon: const Icon(Icons.arrow_forward_rounded),
                label: Text(s.start),
                onPressed: widget.onDone,
              )
            else if (!account.busy) ...<Widget>[
              FilledButton.icon(
                icon: const Icon(Icons.chat_bubble_outline_rounded),
                label: Text(s.loginContinueChatgpt),
                onPressed: () =>
                    ref.read(accountProvider.notifier).startChatgptLogin(),
              ),
              const SizedBox(height: OcSpace.sm),
              TextButton(
                onPressed: () => setState(() => _apiKeyMode = !_apiKeyMode),
                child: Text(s.loginUseApiKey),
              ),
              if (_apiKeyMode) ...<Widget>[
                const SizedBox(height: OcSpace.sm),
                TextField(
                  controller: _keyCtrl,
                  obscureText: true,
                  decoration: InputDecoration(
                    hintText: s.apiKeyHint,
                    prefixIcon: const Icon(Icons.key_rounded, size: 18),
                  ),
                ),
                const SizedBox(height: OcSpace.sm),
                ValueListenableBuilder<TextEditingValue>(
                  valueListenable: _keyCtrl,
                  builder: (BuildContext ctx, TextEditingValue value, _) =>
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          OutlinedButton(
                            onPressed: value.text.trim().isEmpty
                                ? null
                                : () => ref
                                      .read(accountProvider.notifier)
                                      .loginWithApiKey(_keyCtrl.text.trim()),
                            child: Text(s.save),
                          ),
                          if (value.text.trim().isEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: OcSpace.xs),
                              child: Text(
                                context.s.apiKeyEmpty,
                                style: Theme.of(ctx).textTheme.labelSmall
                                    ?.copyWith(
                                      color: widget.colors.textSecondary,
                                    ),
                                textAlign: TextAlign.center,
                              ),
                            ),
                        ],
                      ),
                ),
              ],
            ] else
              const Center(child: CircularProgressIndicator()),
            if (account.lastError != null) ...<Widget>[
              const SizedBox(height: OcSpace.md),
              Text(
                account.lastError!,
                style: TextStyle(color: widget.colors.danger, fontSize: 12),
                textAlign: TextAlign.center,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _DeviceLoginCard extends StatelessWidget {
  const _DeviceLoginCard({
    required this.pending,
    required this.colors,
    required this.onCancel,
  });
  final DeviceLoginUi pending;
  final OcColors colors;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final AppStrings s = context.s;
    return Container(
      padding: const EdgeInsets.all(OcSpace.lg),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(OcRadius.lg),
        border: Border.all(color: colors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              const _PulsingDot(),
              const SizedBox(width: OcSpace.sm),
              Expanded(child: Text(s.loginWaiting)),
            ],
          ),
          if (pending.code != null) ...<Widget>[
            const SizedBox(height: OcSpace.lg),
            Text(
              pending.code!,
              style: Theme.of(context).textTheme.displaySmall?.copyWith(
                color: colors.accent,
                letterSpacing: 6,
                fontWeight: FontWeight.w700,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: OcSpace.sm),
            OutlinedButton.icon(
              icon: const Icon(Icons.copy_rounded, size: 16),
              label: Text(s.loginCopyCode),
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: pending.code!));
                if (context.mounted) {
                  ScaffoldMessenger.of(context)
                      .showSnackBar(SnackBar(content: Text(s.loginCopyCode)));
                }
              },
            ),
          ],
          const SizedBox(height: OcSpace.md),
          Text(pending.url, textAlign: TextAlign.center),
          const SizedBox(height: OcSpace.sm),
          FilledButton.icon(
            icon: const Icon(Icons.open_in_new_rounded, size: 16),
            label: Text(s.loginOpenBrowser),
            onPressed: () async {
              final Uri uri = Uri.tryParse(pending.url) ?? Uri();
              if (await canLaunchUrl(uri)) {
                await launchUrl(uri, mode: LaunchMode.externalApplication);
              }
            },
          ),
          const SizedBox(height: OcSpace.md),
          Text(
            s.loginAutoAdvance,
            style: Theme.of(context).textTheme.labelSmall
                ?.copyWith(color: colors.textSecondary),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: OcSpace.sm),
          TextButton(onPressed: onCancel, child: Text(s.cancel)),
        ],
      ),
    );
  }
}

class _PulsingDot extends StatefulWidget {
  const _PulsingDot();

  @override
  State<_PulsingDot> createState() => _PulsingDotState();
}

class _PulsingDotState extends State<_PulsingDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 1),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: Tween<double>(begin: 0.3, end: 1.0).animate(_ctrl),
      child: Container(
        width: 10,
        height: 10,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: context.oc.warning,
        ),
      ),
    );
  }
}
