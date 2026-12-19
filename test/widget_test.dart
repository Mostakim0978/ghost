import 'package:billmaster_pro/core/database/app_database.dart';
import 'package:billmaster_pro/core/network/connectivity_service.dart';
import 'package:billmaster_pro/core/security/secure_session_store.dart';
import 'package:billmaster_pro/main.dart';
import 'package:billmaster_pro/shared/providers/app_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
    'BILLMASTER PRO renders AuthScreen and supports full workspace creation & 5-tab navigation',
    (tester) async {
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
            child: const BillmasterProApp(),
          ),
        );

        await tester.pumpAndSettle();

        // AuthScreen rendered
        expect(find.text('BILLMASTER PRO'), findsOneWidget);
        expect(find.text('Create Account & Workspace'), findsOneWidget);

        // Fill onboarding form & create real offline organization
        final fields = find.byType(TextFormField);
        await tester.enterText(fields.at(0), 'Dhaka Metro ISP');
        await tester.enterText(fields.at(1), 'Kamrul Hasan');
        await tester.enterText(fields.at(2), '01712345678');
        await tester.enterText(fields.at(3), 'Dhanmondi, Dhaka');
        await tester.enterText(fields.at(4), 'kamrul@dhakametro.bd');
        await tester.enterText(fields.at(5), 'securePass2026');

        await tester.ensureVisible(find.text('Create Account & Workspace'));
        await tester.tap(find.text('Create Account & Workspace'));

        // Allow PBKDF2 + SQLite transaction to complete on real event loop
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(seconds: 2)),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));

        // Verify 5-tab AppShell & Dashboard rendered with organization name
        expect(find.text('Dhaka Metro ISP'), findsOneWidget);
        expect(find.text('Dashboard'), findsOneWidget);
        expect(find.text('Customers'), findsOneWidget);
        expect(find.text('Bills'), findsOneWidget);
        expect(find.text('Payments'), findsOneWidget);
        expect(find.text('More'), findsOneWidget);

        // Navigate through all 5 bottom navigation tabs cleanly
        await tester.tap(find.text('Customers'));
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text('No customers found'), findsOneWidget);

        await tester.tap(find.text('Bills'));
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text('All Invoices'), findsOneWidget);

        await tester.tap(find.text('Payments'));
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text('No payments recorded'), findsOneWidget);

        await tester.tap(find.text('More'));
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text('Financial Reports'), findsOneWidget);
        await tester.drag(find.text('Financial Reports'), const Offset(0, -600));
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text('Backup & Restore'), findsOneWidget);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 1));
        await tester.runAsync(() async {
          await db.close();
          await connectivity.dispose();
        });
      }
    },
  );
}
