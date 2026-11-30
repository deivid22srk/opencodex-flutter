/// App root: themes + router + localization.
library;

import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'application/providers.dart';
import 'core/config/app_settings.dart';
import 'design_system/oc_palette.dart';
import 'design_system/theme.dart';
import 'router.dart';

class OpenCodexApp extends ConsumerStatefulWidget {
  const OpenCodexApp({super.key});

  @override
  ConsumerState<OpenCodexApp> createState() => _OpenCodexAppState();
}

class _OpenCodexAppState extends ConsumerState<OpenCodexApp> {
  GoRouter? _router;
  bool _routerOnboarded = true;

  GoRouter _buildRouter(bool onboarded) => buildRouter(onboarded: onboarded);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final bool onboarded = ref.watch(
      settingsProvider.select((AppSettings s) => s.onboarded),
    );
    if (onboarded != _routerOnboarded || _router == null) {
      setState(() {
        _routerOnboarded = onboarded;
        _router = _buildRouter(onboarded);
      });
    }
  }

  Locale _resolveLocale(AppSettings settings, Brightness platform) {
    switch (settings.language) {
      case 'en':
        return const Locale('en');
      case 'pt':
        return const Locale('pt', 'BR');
      default:
        // system: pick from device locales
        final Locale device = platform == Brightness.dark
            ? const Locale('pt', 'BR')
            : const Locale('pt', 'BR');
        return device;
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppSettings settings = ref.watch(settingsProvider);
    final OcColors colors = ref.watch(ocColorsProvider);

    // Resolve system theme for the `system` mode.
    final Brightness platformBrightness = MediaQuery.platformBrightnessOf(
      context,
    );
    final OcColors effective;
    if (settings.themeMode == OcThemeMode.system) {
      effective = ocWithAccent(
        platformBrightness == Brightness.dark ? ocDarkColors : ocLightColors,
        ocAccentChoices
            .firstWhere(
              ((String, Color) e) => e.$1 == settings.accentKey,
              orElse: () => ocAccentChoices.first,
            )
            .$2,
      );
    } else {
      effective = colors;
    }

    return MaterialApp.router(
      title: 'OpenCodex',
      debugShowCheckedModeBanner: false,
      routerConfig: _router ?? _buildRouter(_routerOnboarded),
      theme: buildOcTheme(effective),
      locale: _resolveLocale(settings, platformBrightness),
      supportedLocales: const <Locale>[Locale('pt', 'BR'), Locale('en')],
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
    );
  }
}
