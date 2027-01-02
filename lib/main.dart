import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart';

import 'app/app_shell.dart';
import 'app/theme.dart';
import 'core/providers/session_provider.dart';
import 'features/auth/login_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  if (!Platform.isAndroid) {
    MediaKit.ensureInitialized();
  }
  runApp(const ProviderScope(child: NatPlayerApp()));
}

class NatPlayerApp extends ConsumerWidget {
  const NatPlayerApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sessionAsync = ref.watch(sessionProvider);

    return MaterialApp(
      title: 'NAT Player',
      debugShowCheckedModeBanner: false,
      theme: buildNatTheme(),
      shortcuts: <ShortcutActivator, Intent>{
        ...WidgetsApp.defaultShortcuts,
        const SingleActivator(LogicalKeyboardKey.select): const ActivateIntent(),
        const SingleActivator(LogicalKeyboardKey.gameButtonA):
            const ActivateIntent(),
      },
      home: sessionAsync.when(
        loading: () => const Scaffold(
          body: Center(child: CircularProgressIndicator()),
        ),
        error: (_, _) => const LoginScreen(),
        data: (config) {
          if (config == null || !config.isJellyfinConnected) {
            return const LoginScreen();
          }
          return const AppShell();
        },
      ),
    );
  }
}
