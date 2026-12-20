/*
 * Copyright (c) 2026 Mostakim. All Rights Reserved.
 * Proprietary and confidential.
 *
 * Ghost Public Website Runtime Configuration
 * SECURITY NOTICE:
 * - Only public SUPABASE_URL and SUPABASE_ANON_KEY may ever be placed here.
 * - NEVER place SUPABASE_SERVICE_ROLE_KEY or any private secret in website files.
 * - All database access is strictly gated by PostgreSQL Row Level Security (RLS)
 *   and server-side validated RPCs (submit_website_inquiry, app_releases read-only).
 */
window.GHOST_CONFIG = Object.freeze({
  appName: "Ghost",
  owner: "Mostakim",
  copyright: "© 2026 Mostakim. All Rights Reserved.",
  // Populate with your live Supabase project URL and public anon key on deploy:
  supabaseUrl: "",
  supabaseAnonKey: "",
  fallbackReleases: {
    android: {
      version_name: "1.0.0",
      file_size_mb: 67.5,
      download_url: "https://github.com/Mostakim0978/ghost/releases/download/v1.0.0/Ghost-v1.0.0-release.apk",
      sha256_checksum: "5d82083c5c2645f0132aed821965970efa7beb3d23ebfa8bffbd6c4db6d49f23",
      availability_status: "available",
      release_notes:
        "Production R8 & Dart-obfuscated Android release for BDT offline-first billing.",
    },
    ios: {
      version_name: "1.0.0",
      availability_status: "testflight",
      download_url: "#contact",
      release_notes:
        "Ghost for iOS is configured for Apple TestFlight & App Store Connect distribution.",
    },
  },
});
