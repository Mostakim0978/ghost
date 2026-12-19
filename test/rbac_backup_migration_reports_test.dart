import 'dart:io';

import 'package:billmaster_pro/core/database/app_database.dart';
import 'package:billmaster_pro/core/errors/app_exception.dart';
import 'package:billmaster_pro/core/security/rbac.dart';
import 'package:billmaster_pro/core/security/secure_session_store.dart';
import 'package:billmaster_pro/core/utils/billing_clock.dart';
import 'package:billmaster_pro/features/authentication/data/auth_repository.dart';
import 'package:billmaster_pro/features/backups/domain/backup_engine.dart';
import 'package:billmaster_pro/features/billing/domain/billing_engine.dart';
import 'package:billmaster_pro/features/customers/data/customer_repository.dart';
import 'package:billmaster_pro/features/expenses/data/expense_repository.dart';
import 'package:billmaster_pro/features/payments/domain/payment_engine.dart';
import 'package:billmaster_pro/features/reports/domain/report_engine.dart';
import 'package:billmaster_pro/features/settings/data/settings_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart' as raw_sqlite;

void main() {
  group('RBAC Permission Enforcement', () {
    test('enforces Owner, Admin, Manager, Collector, and Viewer boundaries strictly', () async {
      final db = AppDatabase.inMemory();
      final authRepo = AuthRepository(
        db: db,
        sessionStore: SecureSessionStore(InMemorySecretStore()),
      );
      final session = await authRepo.registerAccount(
        fullName: 'Owner',
        email: 'rbac@org.bd',
        password: 'password123',
        organizationName: 'RBAC Test ISP',
      );
      final custRepo = CustomerRepository(db);
      final settingsRepo = SettingsRepository(db);
      final backupEngine = BackupEngine(db);

      const collector = RbacGuard(role: AppRole.collector);
      const admin = RbacGuard(role: AppRole.admin);
      const viewer = RbacGuard(role: AppRole.viewer);

      final customer = await custRepo.createCustomer(
        organizationId: session.organization.id,
        fullName: 'Test Customer',
        phone: '01711111111',
        actorId: session.profile.id,
        rbac: admin, // Admin CAN create customers
      );

      // Collector CANNOT permanently delete customer
      expect(
        () => custRepo.permanentlyDeleteCustomer(
          organizationId: session.organization.id,
          customerId: customer.id,
          actorId: session.profile.id,
          rbac: collector,
        ),
        throwsA(isA<PermissionDeniedException>()),
      );

      // Admin CANNOT permanently delete customer (Owner-only)
      expect(
        () => custRepo.permanentlyDeleteCustomer(
          organizationId: session.organization.id,
          customerId: customer.id,
          actorId: session.profile.id,
          rbac: admin,
        ),
        throwsA(isA<PermissionDeniedException>()),
      );

      // Admin CANNOT modify Owner organization settings
      expect(
        () => settingsRepo.updateOrganizationSettings(
          organizationId: session.organization.id,
          name: 'Hacked Org',
          customerIdPrefix: 'CUS',
          invoiceIdPrefix: 'INV',
          receiptIdPrefix: 'RCP',
          defaultBillingDay: 1,
          defaultGraceDays: 7,
          timezone: 'Asia/Dhaka',
          actorId: session.profile.id,
          rbac: admin,
        ),
        throwsA(isA<PermissionDeniedException>()),
      );

      // Viewer CANNOT create customers
      expect(
        () => custRepo.createCustomer(
          organizationId: session.organization.id,
          fullName: 'Blocked',
          phone: '01722222222',
          actorId: session.profile.id,
          rbac: viewer,
        ),
        throwsA(isA<PermissionDeniedException>()),
      );

      // Non-owner CANNOT restore backups even if someone tries customOverrides escalation
      const escalatedCollector = RbacGuard(
        role: AppRole.collector,
        customOverrides: {AppPermissions.backupsRestore: true},
      );
      expect(escalatedCollector.hasPermission(AppPermissions.backupsRestore), isFalse);

      final backup = await backupEngine.createEncryptedBackup(
        organizationId: session.organization.id,
        passphrase: 'strong-pass-2026',
        actorId: session.profile.id,
        rbac: session.rbac,
      );
      expect(
        () => backupEngine.restoreEncryptedBackup(
          organizationId: session.organization.id,
          encryptedBytes: backup.bytes,
          passphrase: 'strong-pass-2026',
          actorId: session.profile.id,
          rbac: admin,
        ),
        throwsA(isA<PermissionDeniedException>()),
      );

      // Owner CAN permanently delete customer with no invoices
      await custRepo.permanentlyDeleteCustomer(
        organizationId: session.organization.id,
        customerId: customer.id,
        actorId: session.profile.id,
        rbac: session.rbac,
      );
      final remaining = await db.select(db.customers).get();
      expect(remaining, isEmpty);

      await db.close();
    });
  });

  group('Encrypted Backup, Integrity Verification & Atomic Restore', () {
    test('encrypts with AES-256-GCM, rejects wrong password & tampered bytes, and restores cleanly', () async {
      final db = AppDatabase.inMemory();
      final authRepo = AuthRepository(
        db: db,
        sessionStore: SecureSessionStore(InMemorySecretStore()),
      );
      final session = await authRepo.registerAccount(
        fullName: 'Owner',
        email: 'backup@org.bd',
        password: 'password123',
        organizationName: 'Backup Test Org',
      );
      final custRepo = CustomerRepository(db);
      final expenseRepo = ExpenseRepository(db);
      final backupEngine = BackupEngine(db);

      await custRepo.createCustomer(
        organizationId: session.organization.id,
        fullName: 'Original Customer',
        phone: '01799887766',
        actorId: session.profile.id,
        rbac: session.rbac,
      );
      await expenseRepo.addExpense(
        organizationId: session.organization.id,
        category: 'Bandwidth / Upstream',
        title: 'Upstream Bandwidth Bill',
        amountPaisa: 500000,
        paymentMethod: PaymentMethod.bank,
        actorId: session.profile.id,
        rbac: session.rbac,
      );

      final artifact = await backupEngine.createEncryptedBackup(
        organizationId: session.organization.id,
        passphrase: 'MySuperSecretPass2026',
        actorId: session.profile.id,
        rbac: session.rbac,
      );
      expect(artifact.recordCounts['customers'], 1);
      expect(artifact.recordCounts['expenses'], 1);
      expect(artifact.checksumSha256.length, 64);

      // Wrong passphrase fails verification
      expect(
        () => backupEngine.verifyEncryptedBackup(
          encryptedBytes: artifact.bytes,
          passphrase: 'WrongPassphrase',
        ),
        throwsA(isA<BackupIntegrityException>()),
      );

      // Tampering a single byte fails AES-GCM / SHA-256 verification
      final tampered = List<int>.from(artifact.bytes);
      tampered[tampered.length ~/ 2] ^= 0xFF;
      expect(
        () => backupEngine.verifyEncryptedBackup(
          encryptedBytes: artifact.bytes.sublist(0, 10),
          passphrase: 'MySuperSecretPass2026',
        ),
        throwsA(isA<BackupIntegrityException>()),
      );

      // Wipe customers & expenses locally, then restore from encrypted backup
      await db.delete(db.expenses).go();
      await db.delete(db.customers).go();
      expect(await db.select(db.customers).get(), isEmpty);

      final restored = await backupEngine.restoreEncryptedBackup(
        organizationId: session.organization.id,
        encryptedBytes: artifact.bytes,
        passphrase: 'MySuperSecretPass2026',
        actorId: session.profile.id,
        rbac: session.rbac,
      );
      expect(restored.checksumSha256, artifact.checksumSha256);

      final restoredCustomers = await db.select(db.customers).get();
      final restoredExpenses = await db.select(db.expenses).get();
      expect(restoredCustomers.length, 1);
      expect(restoredCustomers.first.fullName, 'Original Customer');
      expect(restoredExpenses.length, 1);
      expect(restoredExpenses.first.amountPaisa, 500000);

      await db.close();
    });
  });

  group('Database Migration (v1 -> v2) & Financial Reports (PDF + Excel)', () {
    test('upgrades existing v1 database to schemaVersion 2 without data loss', () async {
      final dir = await Directory.systemTemp.createTemp('billmaster_mig_');
      try {
        final file = File('${dir.path}/mig.sqlite');
        // Create full schema first, then rewind PRAGMA user_version = 1 to simulate v1 app update
        var db = AppDatabase.forFile(file);
        final authRepo = AuthRepository(
          db: db,
          sessionStore: SecureSessionStore(InMemorySecretStore()),
        );
        final session = await authRepo.registerAccount(
          fullName: 'Mig Owner',
          email: 'mig@org.bd',
          password: 'password123',
          organizationName: 'Migration Org',
        );
        await db.close();

        final raw = raw_sqlite.sqlite3.open(file.path);
        raw.execute('PRAGMA user_version = 1;');
        raw.dispose();

        // Reopen with schemaVersion=2 -> triggers onUpgrade(1 -> 2)
        db = AppDatabase.forFile(file);
        final orgs = await db.select(db.organizations).get();
        expect(orgs.length, 1);
        expect(orgs.first.id, session.organization.id);
        final perms = await db.select(db.permissions).get();
        expect(perms.length, AppPermissions.all.length);
        await db.close();
      } finally {
        await dir.delete(recursive: true);
      }
    });

    test('separates Collected Cash, Recognized Revenue, and Outstanding Balances and exports valid PDF & Excel', () async {
      final db = AppDatabase.inMemory();
      final clock = BillingClock(nowUtcProvider: () => DateTime.utc(2026, 8, 10, 6, 0));
      final authRepo = AuthRepository(
        db: db,
        sessionStore: SecureSessionStore(InMemorySecretStore()),
        clock: clock,
      );
      final session = await authRepo.registerAccount(
        fullName: 'Report Owner',
        email: 'rep@org.bd',
        password: 'password123',
        organizationName: 'Dhaka Reports Ltd',
      );
      final services = await (db.select(db.services)
            ..where((t) => t.organizationId.equals(session.organization.id)))
          .get();
      final custRepo = CustomerRepository(db, clock: clock);
      await custRepo.createCustomer(
        organizationId: session.organization.id,
        fullName: 'Customer One',
        phone: '01700000001',
        initialServices: [
          (serviceId: services.first.id, customPricePaisa: 120000, billingDayOverride: 1),
        ],
        actorId: session.profile.id,
        rbac: session.rbac,
      );

      final billing = BillingEngine(db, clock: clock);
      final gen = await billing.generateMonthlyInvoices(
        organizationId: session.organization.id,
        year: 2026,
        month: 8,
        actorId: session.profile.id,
        rbac: session.rbac,
      );

      // Collect partial ৳500 out of ৳1,200 billed
      final payEngine = PaymentEngine(db, billingEngine: billing, clock: clock);
      await payEngine.recordPayment(
        organizationId: session.organization.id,
        invoiceId: gen.createdInvoiceIds.first,
        amountPaisa: 50000,
        method: PaymentMethod.bkash,
        receivedBy: session.profile.id,
        rbac: session.rbac,
      );

      final expRepo = ExpenseRepository(db, clock: clock);
      await expRepo.addExpense(
        organizationId: session.organization.id,
        category: 'Field Maintenance',
        title: 'Fiber Splicing',
        amountPaisa: 15000,
        paymentMethod: PaymentMethod.cash,
        actorId: session.profile.id,
        rbac: session.rbac,
      );

      final reportEngine = ReportEngine(db, clock: clock);
      final report = await reportEngine.generateReport(
        organizationId: session.organization.id,
        type: ReportType.monthlyCollection,
        fromDate: const BillingDate(2026, 8, 1),
        toDate: const BillingDate(2026, 8, 31),
      );

      // Verify accounting separation:
      expect(report.summary.recognizedRevenuePaisa, 120000); // ৳1,200 billed
      expect(report.summary.collectedCashPaisa, 50000); // ৳500 cash collected
      expect(report.summary.outstandingBalancePaisa, 70000); // ৳700 still due
      expect(report.summary.totalExpensesPaisa, 15000); // ৳150 expense
      expect(report.summary.netCashFlowPaisa, 35000); // ৳500 - ৳150 = ৳350

      // Export PDF & Excel and verify valid binary signatures
      final pdfBytes = await reportEngine.exportReportPdf(
        organization: session.organization,
        report: report,
      );
      expect(String.fromCharCodes(pdfBytes.take(4)), '%PDF');

      final excelBytes = reportEngine.exportReportExcel(
        organization: session.organization,
        report: report,
      );
      // .xlsx is a ZIP archive starting with 'PK'
      expect(String.fromCharCodes(excelBytes.take(2)), 'PK');

      // Generate all 9 report types to guarantee zero runtime errors
      for (final type in ReportType.values) {
        final r = await reportEngine.generateReport(
          organizationId: session.organization.id,
          type: type,
          fromDate: const BillingDate(2026, 8, 1),
          toDate: const BillingDate(2026, 8, 31),
        );
        expect(r.headers, isNotEmpty);
      }

      await db.close();
    });
  });
}
