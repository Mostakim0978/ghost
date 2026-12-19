// Copyright (c) 2026 Mostakim. All Rights Reserved.

import 'package:billmaster_pro/core/database/app_database.dart';
import 'package:billmaster_pro/core/network/connectivity_service.dart';
import 'package:billmaster_pro/core/security/secure_session_store.dart';
import 'package:billmaster_pro/main.dart';
import 'package:billmaster_pro/shared/providers/app_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Ghost app launches cleanly in offline mode', (tester) async {
    final db = AppDatabase.inMemory();
    final connectivity = ControllableNetworkConnectivity(initialOnline: false);

    try {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            networkConnectivityProvider.overrideWithValue(connectivity),
            secureSessionStoreProvider.overrideWithValue(
              SecureSessionStore(InMemorySecretStore()),
            ),
          ],
          child: const GhostApp(),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Ghost'), findsOneWidget);
    } finally {
      await tester.runAsync(() async {
        await db.close();
        await connectivity.dispose();
      });
    }
  });
}
