// Copyright (c) 2026 Mostakim. All Rights Reserved.
// Proprietary and confidential.

import 'package:billmaster_pro/core/branding/app_brand.dart';
import 'package:billmaster_pro/core/security/env_config.dart';
import 'package:billmaster_pro/core/utils/billing_clock.dart';
import 'package:billmaster_pro/features/authentication/presentation/auth_screen.dart';
import 'package:billmaster_pro/features/splash/presentation/splash_screen.dart';
import 'package:billmaster_pro/shared/providers/app_providers.dart';
import 'package:billmaster_pro/shared/routing/app_shell.dart';
import 'package:billmaster_pro/shared/themes/app_theme.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Initialize IANA timezone database for Asia/Dhaka billing precision
  BillingClock.ensureInitialized();

  // Initialize Supabase when configured via --dart-define (never bundles service-role key)
  if (EnvConfig.isSupabaseConfigured && EnvConfig.isClientKeySafe) {
    try {
      await Supabase.initialize(
        url: EnvConfig.supabaseUrl,
        anonKey: EnvConfig.supabaseAnonKey, // ignore: deprecated_member_use
      );
    } catch (_) {
      // Offline startup remains 100% functional using local SQLite/Drift
    }
  }

  // Initialize Firebase Cloud Messaging if native config files are present
  try {
    await Firebase.initializeApp();
  } catch (_) {
    // Gracefully continue when google-services.json / GoogleService-Info.plist is not attached yet
  }

  runApp(const ProviderScope(child: GhostApp()));
}

class GhostApp extends ConsumerWidget {
  const GhostApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeMode = ref.watch(themeModeProvider);
    final locale = ref.watch(appLocaleProvider);
    final sessionAsync = ref.watch(sessionControllerProvider);

    return MaterialApp(
      title: AppBrand.appName,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: themeMode,
      locale: locale,
      supportedLocales: const [Locale('en'), Locale('bn')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ],
      home: sessionAsync.when(
        loading: () => const GhostSplashScreen(),
        error: (_, _) => const AuthScreen(),
        data: (session) => session == null ? const AuthScreen() : const AppShell(),
      ),
    );
  }
}
