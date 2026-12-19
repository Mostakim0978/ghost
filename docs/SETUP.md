# Ghost — Local Setup & Supabase Configuration

## Prerequisites
- Flutter SDK `>= 3.27.0` (tested on Flutter 3.50.0 / Dart 3.14.0)
- Android SDK (API 34/35) & JDK 17–21
- Xcode 16+ & CocoaPods (macOS only, for iOS IPA/TestFlight)
- Supabase CLI (optional, for pushing migrations & Edge Functions)

## 1. Install Dependencies & Generate Drift Code
```bash
flutter pub get
dart run build_runner build --delete-conflicting-outputs
```

## 2. Configure Supabase Cloud Backend
1. Create a new Supabase project.
2. Push migrations and seed roles/permissions:
   ```bash
   supabase link --project-ref <YOUR_PROJECT_REF>
   supabase db push
   psql "$SUPABASE_DB_URL" -f supabase/seed.sql
   psql "$SUPABASE_DB_URL" -f supabase/policies/storage_policies.sql
   ```
3. Deploy Edge Functions (server-side only — `SUPABASE_SERVICE_ROLE_KEY` stays strictly in Supabase secrets):
   ```bash
   supabase functions deploy monthly-billing-cron
   supabase functions deploy send-fcm-notification
   supabase secrets set CRON_WEBHOOK_SECRET=<STRONG_RANDOM_SECRET>
   ```
4. Schedule `monthly-billing-cron` via Supabase Scheduled Functions / `pg_cron` on the 1st of each month at `18:05 UTC` (`00:05 Asia/Dhaka`).

## 3. Configure Firebase Cloud Messaging (Optional Push)
- Place Android `google-services.json` into `android/app/google-services.json`.
- Place iOS `GoogleService-Info.plist` into `ios/Runner/GoogleService-Info.plist`.
- The app runs cleanly offline even before Firebase files are added.

## 4. Run Locally (with or without Supabase)
Offline-only run:
```bash
flutter run
```
Connected to Supabase (never pass service-role key):
```bash
flutter run \
  --dart-define=SUPABASE_URL=https://<project>.supabase.co \
  --dart-define=SUPABASE_ANON_KEY=<public_anon_key>
```

## 5. Run Quality Assurance Suite
```bash
flutter analyze
flutter test -r expanded
```


---
© 2026 Mostakim. All Rights Reserved.
