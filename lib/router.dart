/// App routes (go_router).
library;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'presentation/screens/chat_screen.dart';
import 'presentation/screens/files_screen.dart';
import 'presentation/screens/home_screen.dart';
import 'presentation/screens/mcp_screen.dart';
import 'presentation/screens/onboarding_screen.dart';
import 'presentation/screens/runtime_screen.dart';
import 'presentation/screens/settings_screen.dart';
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
  static const String settings = '/settings';
}

GoRouter buildRouter({bool onboarded = true}) {
  return GoRouter(
    initialLocation: onboarded ? Routes.home : Routes.onboarding,
    routes: <RouteBase>[
      GoRoute(
        path: Routes.onboarding,
        builder: (_, __) => const OnboardingScreen(),
      ),
      ShellRoute(
        builder: (BuildContext context, GoRouterState state, Widget child) =>
            AppShell(child: child),
        routes: <RouteBase>[
          GoRoute(path: Routes.home, builder: (_, __) => const HomeScreen()),
          GoRoute(
            path: Routes.chatThread,
            builder: (BuildContext context, GoRouterState state) =>
                ChatScreen(threadId: state.pathParameters['threadId']),
          ),
          GoRoute(
            path: Routes.runtime,
            builder: (_, __) => const RuntimeScreen(),
          ),
          GoRoute(path: Routes.files, builder: (_, __) => const FilesScreen()),
          GoRoute(path: Routes.mcp, builder: (_, __) => const McpScreen()),
          GoRoute(
            path: Routes.settings,
            builder: (_, __) => const SettingsScreen(),
          ),
        ],
      ),
    ],
  );
}
