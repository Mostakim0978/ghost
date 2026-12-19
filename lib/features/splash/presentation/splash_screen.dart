// Copyright (c) 2026 Mostakim. All Rights Reserved.
// Proprietary and confidential.

import 'package:billmaster_pro/core/branding/app_brand.dart';
import 'package:billmaster_pro/shared/themes/app_theme.dart';
import 'package:material_ui/material_ui.dart';

/// Custom crisp geometric Ghost emblem rendered natively across Splash, Auth, and About screens.
class GhostLogoMark extends StatelessWidget {
  const GhostLogoMark({super.key, this.size = 56});

  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [AppColors.navy800, AppColors.bluePrimary, AppColors.cyanAccent],
        ),
        borderRadius: BorderRadius.circular(size * 0.28),
        boxShadow: [
          BoxShadow(
            color: AppColors.cyanAccent.withValues(alpha: 0.28),
            blurRadius: size * 0.35,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Center(
        child: Icon(
          Icons.shield_moon_rounded,
          color: Colors.white,
          size: size * 0.56,
        ),
      ),
    );
  }
}

/// Branded Ghost Splash Screen displayed while restoring encrypted local session & SQLite state.
class GhostSplashScreen extends StatelessWidget {
  const GhostSplashScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        width: double.infinity,
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [AppColors.navy950, AppColors.navy900, AppColors.navy800],
          ),
        ),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              children: [
                const Spacer(),
                const GhostLogoMark(size: 84),
                const SizedBox(height: 20),
                const Text(
                  AppBrand.appName,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 32,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.4,
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  AppBrand.tagline,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: AppColors.darkMutedText,
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 28),
                const SizedBox(
                  width: 28,
                  height: 28,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.5,
                    color: AppColors.cyanAccent,
                  ),
                ),
                const Spacer(),
                const Text(
                  AppBrand.copyrightNotice,
                  style: TextStyle(
                    color: AppColors.darkMutedText,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
