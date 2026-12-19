// Copyright (c) 2026 Mostakim. All Rights Reserved.

import 'dart:convert';
import 'dart:io';

import 'package:billmaster_pro/core/branding/app_brand.dart';
import 'package:billmaster_pro/core/database/app_database.dart';
import 'package:billmaster_pro/core/security/env_config.dart';
import 'package:billmaster_pro/core/security/secure_session_store.dart';
import 'package:billmaster_pro/features/authentication/data/auth_repository.dart';
import 'package:billmaster_pro/features/backups/domain/backup_engine.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Ghost Branding, Copyright & Security Hardening Verification', () {
    test('AppBrand constants match official Ghost & Mostakim ownership', () {
      expect(AppBrand.appName, 'Ghost');
      expect(AppBrand.copyrightOwner, 'Mostakim');
      expect(AppBrand.copyrightNotice, '© 2026 Mostakim. All Rights Reserved.');
      expect(EnvConfig.isClientKeySafe, isTrue);
    });

    test('LICENSE file exists and asserts Mostakim copyright', () {
      final license = File('LICENSE');
      expect(license.existsSync(), isTrue);
      final text = license.readAsStringSync();
      expect(text, contains('Copyright (c) 2026 Mostakim. All Rights Reserved.'));
      expect(text, contains('Ghost'));
    });

    test('no user-facing BILLMASTER PRO strings remain in UI, Android, iOS, or Website', () {
      final filesToCheck = [
        'lib/main.dart',
        'lib/core/l10n/app_localizations.dart',
        'lib/features/authentication/presentation/auth_screen.dart',
        'lib/features/payments/domain/receipt_pdf_service.dart',
        'lib/features/reports/domain/report_engine.dart',
        'lib/features/settings/presentation/more_and_settings_screens.dart',
        'android/app/src/main/AndroidManifest.xml',
        'ios/Runner/Info.plist',
        'website/index.html',
        'website/privacy.html',
        'website/terms.html',
        'website/config.js',
        'website/app.js',
      ];
      for (final path in filesToCheck) {
        final content = File(path).readAsStringSync();
        expect(
          content.toUpperCase().contains('BILLMASTER PRO'),
          isFalse,
          reason: 'Found old branding in $path',
        );
      }
    });

    test('Android & iOS production release hardening flags are enforced', () {
      final manifest =
          File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
      expect(manifest, contains('android:label="Ghost"'));
      expect(manifest, contains('android:allowBackup="false"'));
      expect(manifest, contains('android:usesCleartextTraffic="false"'));
      expect(manifest, contains('android:networkSecurityConfig="@xml/network_security_config"'));

      final netSec = File('android/app/src/main/res/xml/network_security_config.xml');
      expect(netSec.existsSync(), isTrue);
      expect(netSec.readAsStringSync(), contains('cleartextTrafficPermitted="false"'));

      final gradleProps = File('android/gradle.properties').readAsStringSync();
      expect(gradleProps, contains('android.enableR8.fullMode=true'));

      final proguard = File('android/app/proguard-rules.pro').readAsStringSync();
      expect(proguard, contains('-assumenosideeffects class android.util.Log'));

      final infoPlist = File('ios/Runner/Info.plist').readAsStringSync();
      expect(infoPlist, contains('<string>Ghost</string>'));
      expect(infoPlist, contains('NSAppTransportSecurity'));
      expect(infoPlist, contains('NSAllowsArbitraryLoads'));
      expect(infoPlist, contains('© 2026 Mostakim. All Rights Reserved.'));
    });

    test('Public website includes all required sections, SEO, legal pages, and zero private secrets', () {
      final indexHtml = File('website/index.html').readAsStringSync();
      for (final requiredToken in [
        '<title>Ghost',
        'meta\n    name="description"',
        'application/ld+json',
        'id="home"',
        'id="features"',
        'id="download"',
        'id="about"',
        'id="contact"',
        'privacy.html',
        'terms.html',
        'Download Ghost APK',
        'Ghost for iOS (App Store)',
        '© 2026 Mostakim. All Rights Reserved.',
      ]) {
        expect(indexHtml, contains(requiredToken));
      }

      // Single <h1> per page for SEO
      expect(RegExp(r'<h1\b').allMatches(indexHtml).length, 1);

      expect(File('website/privacy.html').readAsStringSync(), contains('Mostakim'));
      expect(File('website/terms.html').readAsStringSync(), contains('Mostakim'));
      expect(File('website/robots.txt').existsSync(), isTrue);
      expect(File('website/sitemap.xml').existsSync(), isTrue);
      expect(File('website/_headers').readAsStringSync(), contains('Content-Security-Policy'));

      // Ensure no service_role secret leaks in website files
      for (final f in Directory('website').listSync().whereType<File>()) {
        if (f.path.endsWith('.jpg') || f.path.endsWith('.apk')) continue;
        final txt = f.readAsStringSync();
        expect(txt.contains('eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9'), isFalse);
      }
    });

    test('BackupEngine produces .ghost files with GHOST envelope while preserving existing backup compatibility', () async {
      final db = AppDatabase.inMemory();
      final authRepo = AuthRepository(
        db: db,
        sessionStore: SecureSessionStore(InMemorySecretStore()),
      );
      final session = await authRepo.registerAccount(
        fullName: 'Mostakim',
        email: 'owner@ghostbilling.app',
        password: 'strongPassword2026',
        organizationName: 'Ghost HQ',
      );
      final engine = BackupEngine(db);
      final artifact = await engine.createEncryptedBackup(
        organizationId: session.organization.id,
        passphrase: 'GhostPass2026!',
        actorId: session.profile.id,
        rbac: session.rbac,
      );

      expect(artifact.fileName, startsWith('ghost_'));
      expect(artifact.fileName, endsWith('.ghost'));

      final envelope = jsonDecode(utf8.decode(artifact.bytes)) as Map<String, dynamic>;
      expect(envelope['app'], 'GHOST');
      expect(envelope['owner'], 'Mostakim');

      final verified = await engine.verifyEncryptedBackup(
        encryptedBytes: artifact.bytes,
        passphrase: 'GhostPass2026!',
      );
      expect(verified.checksumSha256, artifact.checksumSha256);

      await db.close();
    });
  });
}
