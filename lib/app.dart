/// App root: themes + router + localization + event-driven notifications.
library;

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    hide GlobalMaterialLocalizations, GlobalCupertinoLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'application/providers.dart';
import 'core/codex/wire_types.dart';
import 'core/config/app_settings.dart';
import 'core/notifications/oc_notifications.dart';
import 'core/runtime/foreground_service.dart';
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
  StreamSubscription<dynamic>? _eventsSub;

  @override
  void initState() {
    super.initState();
    // Persist EVERY settings mutation (not just the Settings screen's save
    // button). Without this, onboarding's `onboarded = true` (and the model /
    // effort changes from the chat chip) lived only in memory, so a cold start
    // always fell back to AppSettings(onboarded: false) → setup screen again.
    ref.listen<AppSettings>(settingsProvider, (
      AppSettings? previous,
      AppSettings next,
    ) {
      // No identity check: most call sites mutate AppSettings IN PLACE and
      // assign it back, so `previous` and `next` are the same object even
      // though the values changed.
      unawaited(SettingsStore(ref.read(prefsProvider)).save(next));
    });
    Future<void>.microtask(() async {
      await OcNotifications.init();
      await RuntimeForegroundService.requestNotificationPermission();
      _eventsSub = ref.read(runtimeProvider.notifier).events.listen((
        event,
      ) async {
        final AppSettings settings = ref.read(settingsProvider);
        if (!settings.notifyOnTurnComplete) return;
        if (event is TurnCompletedEvent) {
          await OcNotifications.showTurnCompleted(event.status);
        } else if (event is ApprovalEvent) {
          await OcNotifications.showApprovalPending(
            event.request.titleKind == ApprovalTitleKind.command
                ? 'executar comando'
                : 'revisar alterações',
          );
        }
      });
    });
  }

  @override
  void dispose() {
    _eventsSub?.cancel();
    super.dispose();
  }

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
