// Copyright (c) 2026 Mostakim. All Rights Reserved.
// Proprietary and confidential.

/// Compile-time environment configuration supplied via --dart-define.
/// NEVER embed or ship SUPABASE_SERVICE_ROLE_KEY in mobile binaries.
class EnvConfig {
  EnvConfig._();

  static const String supabaseUrl = String.fromEnvironment(
    'SUPABASE_URL',
    defaultValue: '',
  );

  static const String supabaseAnonKey = String.fromEnvironment(
    'SUPABASE_ANON_KEY',
    defaultValue: '',
  );

  static const String appEnv = String.fromEnvironment(
    'APP_ENV',
    defaultValue: 'production',
  );

  static bool get isSupabaseConfigured =>
      supabaseUrl.trim().isNotEmpty && supabaseAnonKey.trim().isNotEmpty;

  /// Defensive check ensuring no service-role JWT is accidentally bundled.
  static bool get isClientKeySafe {
    if (!isSupabaseConfigured) return true;
    return !supabaseAnonKey.contains('service_role');
  }
}
