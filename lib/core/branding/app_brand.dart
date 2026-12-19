// Copyright (c) 2026 Mostakim. All Rights Reserved.
// Proprietary and confidential. Unauthorized copying, distribution, or
// modification of this file, via any medium, is strictly prohibited.

/// Single source of truth for Ghost application branding, copyright, and legal metadata.
class AppBrand {
  AppBrand._();

  static const String appName = 'Ghost';
  static const String appVersion = '1.0.0';
  static const String tagline = 'Enterprise Offline-First Billing & Subscription Platform';
  static const String copyrightOwner = 'Mostakim';
  static const String copyrightNotice = '© 2026 Mostakim. All Rights Reserved.';
  static const String asciiCopyrightNotice = '(c) 2026 Mostakim. All Rights Reserved.';

  static const String websiteUrl = String.fromEnvironment(
    'GHOST_WEBSITE_URL',
    defaultValue: 'https://mostakim0978.github.io/ghost',
  );

  static const String privacyPolicyUrl = '$websiteUrl/privacy.html';
  static const String termsUrl = '$websiteUrl/terms.html';
  static const String supportEmail = 'support@ghostbilling.app';
}
