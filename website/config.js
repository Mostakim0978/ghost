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
      sha256_checksum: "b5396fdff9229f14684f6a1d0f648d0f88bd8154de3339d85b3f9f21c92c551f",
      availability_status: "available",
      release_notes:
        "Production R8 & Dart-obfuscated Android release for BDT offline-first billing.",
    },
    ios: {
      version_name: "1.0.0",
      file_size_mb: 10.9,
      availability_status: "coming_soon",
      download_url: "https://github.com/Mostakim0978/ghost/releases/download/v1.0.0/Ghost-v1.0.0-unsigned.ipa",
      sha256_checksum: "a9f0a9318d612f0111268c29976438c31f8d4e67ca79361934e7150832a01c4c",
      release_notes:
        "Unsigned obfuscated iOS IPA (AltStore / SideStore / Sideloadly) ahead of official Apple App Store release.",
    },
  },
});
