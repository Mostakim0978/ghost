# Ghost — Production Deployment Guide

## 1. Android APK & Play Store AAB

### Production Signing Setup
1. Generate an upload keystore (keep offline & encrypted; NEVER commit to git):
   ```bash
   keytool -genkey -v -keystore ~/billmaster-upload-keystore.jks \
     -keyalg RSA -keysize 2048 -validity 10000 -alias billmaster_release
   ```
2. Copy `android/key.properties.example` to `android/key.properties` and fill in your keystore path and passwords.

### Build Release APK
```bash
flutter build apk --release \
  --dart-define=SUPABASE_URL=https://<project>.supabase.co \
  --dart-define=SUPABASE_ANON_KEY=<anon_key>
```
Output: `build/app/outputs/flutter-apk/app-release.apk`

### Build Google Play App Bundle (AAB)
```bash
flutter build appbundle --release \
  --dart-define=SUPABASE_URL=https://<project>.supabase.co \
  --dart-define=SUPABASE_ANON_KEY=<anon_key>
```
Output: `build/app/outputs/bundle/release/app-release.aab`

---

## 2. iOS IPA & Apple TestFlight

> **Platform Note**: Compiling and code-signing `.ipa` archives requires macOS with Xcode 16+ (or GitHub Actions `macos-15` runner included in `.github/workflows/release_builds.yml`).

### Local macOS Build
1. Open `ios/Runner.xcworkspace` in Xcode, set your Apple Developer **Team** and unique **Bundle Identifier**.
2. Set `APPLE_TEAM_ID` in `ios/ExportOptions.plist` (or export via environment variable).
3. Build signed IPA:
   ```bash
   flutter build ipa --release \
     --export-options-plist=ios/ExportOptions.plist \
     --dart-define=SUPABASE_URL=https://<project>.supabase.co \
     --dart-define=SUPABASE_ANON_KEY=<anon_key>
   ```
   Output: `build/ios/ipa/Ghost.ipa`

### Automated TestFlight Upload (Fastlane)
```bash
cd ios
export ASC_KEY_ID=<AppStoreConnectKeyId>
export ASC_ISSUER_ID=<IssuerUUID>
export ASC_KEY_P8=<Base64EncodedAuthKeyP8>
export APPLE_TEAM_ID=<AppleTeamId>
bundle exec fastlane beta
```

### CI/CD via GitHub Actions
Configure repository secrets (`SUPABASE_URL`, `SUPABASE_ANON_KEY`, `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_P8`, `APPLE_TEAM_ID`) and push a tag `v1.0.0` or trigger `.github/workflows/release_builds.yml` manually.


---
© 2026 Mostakim. All Rights Reserved.
