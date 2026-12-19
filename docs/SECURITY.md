# Ghost — Security, Code Protection & Realistic Threat Model

**© 2026 Mostakim. All Rights Reserved.**

This document explains every practical protection implemented in **Ghost** and transparently outlines the realistic technical limitations of client-side app protection.

---

## 1. Practical Protections Implemented

### A. Android Release Hardening
- **R8 Full-Mode Code & Resource Shrinking**: `isMinifyEnabled = true`, `isShrinkResources = true`, and `android.enableR8.fullMode=true` in `android/gradle.properties`.
- **ProGuard Obfuscation & Debug Log Stripping**: `android/app/proguard-rules.pro` repackages classes (`-repackageclasses 'g'`), enables 3 optimization passes, and strips `android.util.Log.v/d/i` calls from release binaries.
- **Dart Symbol Obfuscation**: Release APKs and AABs are compiled with `--obfuscate --split-debug-info=build/symbols/android`. Symbol maps are excluded from Git (`.gitignore`) and never shipped in binaries.
- **Transport & Backup Hardening**: `android:allowBackup="false"`, `android:usesCleartextTraffic="false"`, and `android/app/src/main/res/xml/network_security_config.xml` block unencrypted HTTP connections and ADB backup extraction.

### B. iOS Release Hardening
- **App Transport Security (ATS)**: `NSAllowsArbitraryLoads = false` enforced in `ios/Runner/Info.plist`.
- **Symbol Stripping & Dart Obfuscation**: `ios/ExportOptions.plist` sets `stripSwiftSymbols = true` and `ios/fastlane/Fastfile` builds IPAs with `--obfuscate --split-debug-info=build/symbols/ios`.
- **Encrypted Keychain Session Store**: Local session identifiers and device fingerprints are stored via `flutter_secure_storage` (`KeychainAccessibility.first_unlock` on iOS, `EncryptedSharedPreferences` on Android).

### C. Backend & Secret Protection (Defense in Depth)
- **Zero Embedded Private Secrets**: Neither the Flutter app nor the public website ever contains `SUPABASE_SERVICE_ROLE_KEY`, database passwords, or signing keystores. `EnvConfig.isClientKeySafe` rejects any accidentally passed service-role key at runtime.
- **PostgreSQL Row Level Security (RLS)**: All 23 organization tables + `website_inquiries` + `app_releases` enforce server-side RLS. Cross-organization access is blocked at the database layer.
- **Server-Side Financial Authority**: Payment recording, reversals, adjustments, and monthly billing run inside row-locked `SECURITY DEFINER` PostgreSQL RPCs with idempotency keys and immutability triggers (`trg_payments_immutable`, `trg_invoices_no_delete`, `trg_audit_logs_immutable`).
- **Website Security Headers**: `website/_headers` and `website/vercel.json` enforce HSTS, strict Content-Security-Policy, `X-Frame-Options: DENY`, and `X-Content-Type-Options: nosniff`.
- **Encrypted Backups**: PBKDF2-HMAC-SHA256 key derivation + AES-256-GCM authenticated encryption + SHA-256 payload integrity verification, with Owner-only restore authorization.

### D. Legal & Intellectual Property Protection
- Root `LICENSE` file asserting proprietary ownership by **Mostakim**.
- Copyright headers (`Copyright (c) 2026 Mostakim. All Rights Reserved.`) embedded across Dart source files, SQL migrations, website assets, PDF receipts, Excel reports, and legal pages.

---

## 2. Realistic Technical Limitations (Honest Assessment)

No encryption, obfuscation, or packing technique can make a distributed mobile application or public website **mathematically impossible** to inspect or copy:
1. **Client Binaries Execute on User-Controlled Hardware**: A determined reverse engineer with physical root/jailbreak access and tools such as Ghidra, jadx, or Frida can eventually inspect client-side machine code, UI layouts, or runtime memory—even when R8 and Dart obfuscation are enabled.
2. **Public Website HTML/CSS/JS**: By nature of web browsers, public frontend code is readable by visitors; therefore **zero business secrets or privileged logic** exist in `website/`.
3. **Why Ghost Remains Secure Despite Those Limits**:
   - **Authoritative authorization & financial invariants live on the backend** (PostgreSQL RLS + ACID RPCs + Edge Functions). Even a modified client binary cannot bypass organization isolation, alter finalized payments, escalate a Collector to Owner, or read another tenant's data.
   - **Signing keystores and Apple distribution certificates** stay private in CI secrets / offline vaults, preventing unauthorized updates under Ghost's official signature.
   - **Copyright & proprietary licensing** provide legal recourse against unauthorized redistribution or trademark cloning.
