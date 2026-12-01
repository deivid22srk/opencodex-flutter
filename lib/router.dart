/// App routes (go_router).
library;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'presentation/screens/chat_screen.dart';
import 'presentation/screens/customize_screen.dart';
import 'presentation/screens/features_screen.dart';
import 'presentation/screens/files_screen.dart';
import 'presentation/screens/home_screen.dart';
import 'presentation/screens/mcp_screen.dart';
import 'presentation/screens/onboarding_screen.dart';
import 'presentation/screens/runtime_screen.dart';
import 'presentation/screens/settings_screen.dart';
import 'presentation/screens/x11_screen.dart';
import 'presentation/shell/app_shell.dart';

class Routes {
  Routes._();
  static const String home = '/';
  static const String onboarding = '/onboarding';
  static const String chat = '/chat';
  static const String chatThread = '/chat/:threadId';
  static const String runtime = '/runtime';
  static const String files = '/files';
  static const String mcp = '/mcp';
  static const String x11 = '/x11';
  static const String settings = '/settings';
  static const String customize = '/customize';
  static const String features = '/features';
}

GoRouter buildRouter({bool onboarded = true}) {
  return GoRouter(
    initialLocation: onboarded ? Routes.home : Routes.onboarding,
    routes: buildAppRoutes(),
  );
}

/// Route table shared by [buildRouter] and the UI screenshot harness
/// (test/goldens), which builds a router with a custom initialLocation.
List<RouteBase> buildAppRoutes() => <RouteBase>[
  GoRoute(
    path: Routes.onboarding,
    builder: (_, _) => const OnboardingScreen(),
  ),
  ShellRoute(
    builder: (BuildContext context, GoRouterState state, Widget child) =>
        AppShell(child: child),
    routes: <RouteBase>[
      GoRoute(path: Routes.home, builder: (_, _) => const HomeScreen()),
      GoRoute(
        path: Routes.chatThread,
        builder: (BuildContext context, GoRouterState state) =>
            ChatScreen(threadId: state.pathParameters['threadId']),
      ),
      GoRoute(
        path: Routes.runtime,
        builder: (_, _) => const RuntimeScreen(),
      ),
      GoRoute(path: Routes.files, builder: (_, _) => const FilesScreen()),
      GoRoute(path: Routes.mcp, builder: (_, _) => const McpScreen()),
      GoRoute(path: Routes.x11, builder: (_, _) => const X11Screen()),
      GoRoute(
        path: Routes.settings,
        builder: (_, _) => const SettingsScreen(),
      ),
      GoRoute(
        path: Routes.customize,
        builder: (_, _) => const CustomizeScreen(),
      ),
      GoRoute(
        path: Routes.features,
        builder: (_, _) => const FeaturesScreen(),
      ),
    ],
  ),
];
