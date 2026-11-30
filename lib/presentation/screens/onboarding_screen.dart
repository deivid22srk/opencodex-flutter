/// Onboarding: welcome → runtime setup → API key → done.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../application/providers.dart';
import '../../core/runtime/runtime_config.dart';
import '../../design_system/oc_dimens.dart';

import 'package:go_router/go_router.dart';

import '../../core/config/app_settings.dart';
import '../../design_system/oc_palette.dart';
import '../../design_system/theme.dart';
import '../../l10n/app_strings.dart';
import '../widgets/app_logo.dart';

class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  final TextEditingController _keyCtrl = TextEditingController();
  int _page = 0;
  bool _installing = false;

  @override
  void dispose() {
    _keyCtrl.dispose();
    super.dispose();
  }

  Future<void> _finish() async {
    final AppSettings settings = ref.read(settingsProvider);
    settings
      ..onboarded = true
      ..externalProviderKey = _keyCtrl.text.trim().isEmpty
          ? null
          : _keyCtrl.text.trim();
    ref.read(settingsProvider.notifier).state = settings;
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
    return Scaffold(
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
                      1 => _SetupPage(
                        s: s,
                        colors: c,
                        installing: _installing,
                        onInstall: _install,
                      ),
                      _ => _KeyPage(s: s, colors: c, keyCtrl: _keyCtrl),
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
                        onPressed: () {
                          if (_page < 2) {
                            setState(() => _page++);
                          } else {
                            _finish();
                          }
                        },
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
    );
  }

  Future<void> _install() async {
    setState(() => _installing = true);
    try {
      await ref.read(runtimeProvider.notifier).install();
    } finally {
      if (mounted) setState(() => _installing = false);
    }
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

class _SetupPage extends StatelessWidget {
  const _SetupPage({
    required this.s,
    required this.colors,
    required this.installing,
    required this.onInstall,
  });

  final AppStrings s;
  final OcColors colors;
  final bool installing;
  final VoidCallback onInstall;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Icon(Icons.cloud_download_outlined, size: 64, color: colors.accent),
        const SizedBox(height: OcSpace.lg),
        Text(
          s.onboardSetup,
          style: Theme.of(context).textTheme.headlineSmall,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: OcSpace.sm),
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
        if (installing)
          const LinearProgressIndicator()
        else
          OutlinedButton.icon(
            icon: const Icon(Icons.download_rounded),
            label: Text(s.installRuntime),
            onPressed: onInstall,
          ),
        const SizedBox(height: OcSpace.sm),
        Text(
          'Você também pode instalar depois, na tela Ambiente.',
          style: Theme.of(context).textTheme.labelSmall,
          textAlign: TextAlign.center,
        ),
      ],
    );
  }
}

class _KeyPage extends StatelessWidget {
  const _KeyPage({
    required this.s,
    required this.colors,
    required this.keyCtrl,
  });
  final AppStrings s;
  final OcColors colors;
  final TextEditingController keyCtrl;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Icon(Icons.vpn_key_outlined, size: 64, color: colors.accent),
        const SizedBox(height: OcSpace.lg),
        Text(
          s.onboardKeyTitle,
          style: Theme.of(context).textTheme.headlineSmall,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: OcSpace.sm),
        Text(
          s.onboardKeyBody,
          style: Theme.of(context).textTheme.bodyMedium
              ?.copyWith(color: colors.textSecondary),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: OcSpace.xl),
        TextField(
          controller: keyCtrl,
          obscureText: true,
          decoration: InputDecoration(
            hintText: s.apiKeyHint,
            prefixIcon: const Icon(Icons.key_rounded, size: 18),
          ),
        ),
      ],
    );
  }
}
