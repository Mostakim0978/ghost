import 'dart:convert';
import 'dart:io';

import 'package:billmaster_pro/core/database/app_database.dart';
import 'package:billmaster_pro/core/network/connectivity_service.dart';
import 'package:billmaster_pro/core/security/rbac.dart';
import 'package:billmaster_pro/core/security/secure_session_store.dart';
import 'package:billmaster_pro/core/sync/sync_engine.dart';
import 'package:billmaster_pro/core/utils/billing_clock.dart';
import 'package:billmaster_pro/features/authentication/data/auth_repository.dart';
import 'package:billmaster_pro/features/billing/domain/billing_engine.dart';
import 'package:billmaster_pro/features/customers/data/customer_repository.dart';
import 'package:billmaster_pro/features/payments/domain/payment_engine.dart';
import 'package:billmaster_pro/features/staff/data/staff_repository.dart';
import 'package:flutter_test/flutter_test.dart';

/// In-memory simulated Supabase backend enforcing idempotent append-only payments
/// and optimistic version checks on non-financial entities.
class SimulatedCloudServer implements CloudSyncTransport {
  final Set<String> appliedIdempotencyKeys = {};
  final List<Map<String, dynamic>> serverPayments = [];
  final Map<String, int> entityVersions = {};
  bool forceFailure = false;
  int pushAttempts = 0;

  @override
  Future<SyncPushOutcome> pushOperation(SyncQueueData item) async {
    pushAttempts++;
    if (forceFailure) {
      return const SyncPushOutcome(
        type: SyncPushOutcomeType.transientFailure,
        errorMessage: '503 Service Unavailable (simulated cloud outage)',
      );
    }

    if (appliedIdempotencyKeys.contains(item.idempotencyKey)) {
      return const SyncPushOutcome(
        type: SyncPushOutcomeType.duplicateAlreadyApplied,
      );
    }

    final payload = jsonDecode(item.payloadJson) as Map<String, dynamic>;

    if (item.entityType == 'payment') {
      appliedIdempotencyKeys.add(item.idempotencyKey);
      serverPayments.add(payload);
      return const SyncPushOutcome(type: SyncPushOutcomeType.synced);
    }

    if (item.operation == 'update' && payload.containsKey('version')) {
      final localVer = payload['version'] as int;
      final serverVer = entityVersions[item.entityId] ?? 1;
      if (serverVer >= localVer) {
        return SyncPushOutcome(
          type: SyncPushOutcomeType.conflict,
          errorMessage: 'Server version $serverVer >= local $localVer',
          remoteSnapshot: {'id': item.entityId, 'version': serverVer},
        );
      }
      entityVersions[item.entityId] = localVer;
    } else if (payload.containsKey('version')) {
      entityVersions[item.entityId] = payload['version'] as int;
    }

    appliedIdempotencyKeys.add(item.idempotencyKey);
    return const SyncPushOutcome(type: SyncPushOutcomeType.synced);
  }
}

void main() {
  group('Offline Persistence, Restart Survival, Sync Backoff, Concurrency & Conflicts', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('billmaster_sync_test_');
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('persists offline writes & pending sync queue across app/device restart and syncs once reconnected', () async {
      final dbFile = File('${tempDir.path}/device_a.sqlite');
      final connectivity = ControllableNetworkConnectivity(initialOnline: false);
      final cloud = SimulatedCloudServer();
      final now = DateTime.utc(2026, 7, 1, 6, 0);
      final clock = BillingClock(nowUtcProvider: () => now);

      // Boot 1: Completely offline
      var db = AppDatabase.forFile(dbFile);
      final authRepo = AuthRepository(
        db: db,
        sessionStore: SecureSessionStore(InMemorySecretStore()),
        clock: clock,
      );
      final session = await authRepo.registerAccount(
        fullName: 'Field Owner',
        email: 'field@net.bd',
        password: 'password123',
        organizationName: 'Chattogram Cable',
      );

      final services = await (db.select(db.services)
            ..where((t) => t.organizationId.equals(session.organization.id)))
          .get();
      final custRepo = CustomerRepository(db, clock: clock);
      final cust = await custRepo.createCustomer(
        organizationId: session.organization.id,
        fullName: 'Hasan Mahmud',
        phone: '01712345678',
        initialServices: [
          (serviceId: services.first.id, customPricePaisa: 100000, billingDayOverride: 1),
        ],
        actorId: session.profile.id,
        rbac: session.rbac,
      );

      final billing = BillingEngine(db, clock: clock);
      final gen = await billing.generateMonthlyInvoices(
        organizationId: session.organization.id,
        year: 2026,
        month: 7,
        actorId: session.profile.id,
        rbac: session.rbac,
      );

      final paymentEngine = PaymentEngine(db, billingEngine: billing, clock: clock);
      await paymentEngine.recordPayment(
        organizationId: session.organization.id,
        invoiceId: gen.createdInvoiceIds.first,
        amountPaisa: 100000,
        method: PaymentMethod.nagad,
        receivedBy: session.profile.id,
        rbac: session.rbac,
      );

      // Sync attempt while offline -> skipped, NOTHING removed from sync queue
      var syncEngine = SyncEngine(
        db: db,
        connectivity: connectivity,
        transport: cloud,
        clock: clock,
      );
      final offlineReport = await syncEngine.syncPending(
        organizationId: session.organization.id,
      );
      expect(offlineReport.skippedOffline, isTrue);

      final beforeRestartSummary = await syncEngine.getSummary(session.organization.id);
      expect(beforeRestartSummary.pendingCount, greaterThanOrEqualTo(3));

      // Simulate app/device restart by closing DB and reopening from same file!
      await db.close();
      db = AppDatabase.forFile(dbFile);
      syncEngine = SyncEngine(
        db: db,
        connectivity: connectivity,
        transport: cloud,
        clock: clock,
      );

      final persistedCust = await (db.select(db.customers)
            ..where((t) => t.id.equals(cust.id)))
          .getSingle();
      expect(persistedCust.fullName, 'Hasan Mahmud');

      final afterRestartSummary = await syncEngine.getSummary(session.organization.id);
      expect(afterRestartSummary.pendingCount, beforeRestartSummary.pendingCount);

      // Reconnect internet & sync -> succeeds
      connectivity.setOnline(true);
      final syncedReport = await syncEngine.syncPending(
        organizationId: session.organization.id,
      );
      expect(syncedReport.skippedOffline, isFalse);
      expect(syncedReport.synced, greaterThanOrEqualTo(3));
      expect(cloud.serverPayments.length, 1);

      // Repeated synchronization -> idempotent, zero duplicate server payments
      final repeatedReport = await syncEngine.syncPending(
        organizationId: session.organization.id,
      );
      expect(repeatedReport.processed, 0);
      expect(cloud.serverPayments.length, 1);

      await db.close();
      await connectivity.dispose();
    });

    test('handles cloud failure with exponential backoff retry and resolves version conflicts', () async {
      final db = AppDatabase.inMemory();
      final connectivity = ControllableNetworkConnectivity(initialOnline: true);
      final cloud = SimulatedCloudServer()..forceFailure = true;
      var currentTime = DateTime.utc(2026, 7, 1, 6, 0);
      final clock = BillingClock(nowUtcProvider: () => currentTime);

      final authRepo = AuthRepository(
        db: db,
        sessionStore: SecureSessionStore(InMemorySecretStore()),
        clock: clock,
      );
      final session = await authRepo.registerAccount(
        fullName: 'Admin User',
        email: 'admin@net.bd',
        password: 'password123',
        organizationName: 'Khulna Net',
      );
      final custRepo = CustomerRepository(db, clock: clock);
      final cust = await custRepo.createCustomer(
        organizationId: session.organization.id,
        fullName: 'Salma Khatun',
        phone: '01611223344',
        actorId: session.profile.id,
        rbac: session.rbac,
      );

      final syncEngine = SyncEngine(
        db: db,
        connectivity: connectivity,
        transport: cloud,
        clock: clock,
        baseBackoffSeconds: 10,
      );

      // 1. Cloud fails -> item marked failed with backoff timer, NOT dropped
      final failRun = await syncEngine.syncPending(
        organizationId: session.organization.id,
      );
      expect(failRun.failed, 1);

      // 2. Immediate retry before backoff window elapses -> respects backoff (0 processed)
      final tooSoonRun = await syncEngine.syncPending(
        organizationId: session.organization.id,
      );
      expect(tooSoonRun.processed, 0);

      // 3. Advance clock past backoff & restore cloud -> syncs successfully
      currentTime = currentTime.add(const Duration(seconds: 30));
      cloud.forceFailure = false;
      final recoveredRun = await syncEngine.syncPending(
        organizationId: session.organization.id,
      );
      expect(recoveredRun.synced, 1);

      // 4. Simulate server version ahead of client -> triggers conflict detection
      cloud.entityVersions[cust.id] = 5;
      await custRepo.updateCustomer(
        organizationId: session.organization.id,
        customerId: cust.id,
        fullName: 'Salma Khatun Updated',
        phone: cust.phone,
        serialNumber: cust.serialNumber,
        address: 'Road 7',
        area: 'Sonadanga',
        notes: '',
        accountStatus: 'active',
        actorId: session.profile.id,
        rbac: session.rbac,
      );

      final conflictRun = await syncEngine.syncPending(
        organizationId: session.organization.id,
      );
      expect(conflictRun.conflicts, 1);

      final conflictItems = await (db.select(db.syncQueue)
            ..where((t) => t.status.equals(SyncQueueStatus.conflict)))
          .get();
      expect(conflictItems.length, 1);

      // Resolve conflict using acceptServer
      await syncEngine.resolveConflict(
        queueItemId: conflictItems.first.id,
        choice: ConflictResolutionChoice.acceptServer,
      );
      final summaryAfter = await syncEngine.getSummary(session.organization.id);
      expect(summaryAfter.conflictCount, 0);

      await db.close();
      await connectivity.dispose();
    });

    test('synchronizes concurrent offline payments from two different staff members safely without losing transactions', () async {
      final db = AppDatabase.inMemory();
      final connectivity = ControllableNetworkConnectivity(initialOnline: false);
      final cloud = SimulatedCloudServer();
      final clock = BillingClock(nowUtcProvider: () => DateTime.utc(2026, 7, 5, 8, 0));

      final authRepo = AuthRepository(
        db: db,
        sessionStore: SecureSessionStore(InMemorySecretStore()),
        clock: clock,
      );
      final session = await authRepo.registerAccount(
        fullName: 'Owner',
        email: 'owner@multi.bd',
        password: 'password123',
        organizationName: 'Rajshahi ISP',
      );

      // Add 2 field collectors
      final staffRepo = StaffRepository(db, clock: clock);
      final staffA = await staffRepo.addStaffMember(
        organizationId: session.organization.id,
        fullName: 'Collector A',
        email: 'collector.a@multi.bd',
        role: AppRole.collector,
        actorId: session.profile.id,
        rbac: session.rbac,
      );
      final staffB = await staffRepo.addStaffMember(
        organizationId: session.organization.id,
        fullName: 'Collector B',
        email: 'collector.b@multi.bd',
        role: AppRole.collector,
        actorId: session.profile.id,
        rbac: session.rbac,
      );

      final services = await (db.select(db.services)
            ..where((t) => t.organizationId.equals(session.organization.id)))
          .get();
      final custRepo = CustomerRepository(db, clock: clock);
      await custRepo.createCustomer(
        organizationId: session.organization.id,
        fullName: 'Rafiqul Alam',
        phone: '01755667788',
        initialServices: [
          (serviceId: services.first.id, customPricePaisa: 100000, billingDayOverride: 1),
        ],
        actorId: session.profile.id,
        rbac: session.rbac,
      );

      final billing = BillingEngine(db, clock: clock);
      final gen = await billing.generateMonthlyInvoices(
        organizationId: session.organization.id,
        year: 2026,
        month: 7,
        actorId: session.profile.id,
        rbac: session.rbac,
      );
      final invId = gen.createdInvoiceIds.first;

      // Both collectors collect ৳500 concurrently while offline
      final paymentEngine = PaymentEngine(db, billingEngine: billing, clock: clock);
      const collectorRbac = RbacGuard(role: AppRole.collector);

      final results = await Future.wait([
        paymentEngine.recordPayment(
          organizationId: session.organization.id,
          invoiceId: invId,
          amountPaisa: 50000,
          method: PaymentMethod.cash,
          receivedBy: staffA.profile.id,
          rbac: collectorRbac,
        ),
        paymentEngine.recordPayment(
          organizationId: session.organization.id,
          invoiceId: invId,
          amountPaisa: 50000,
          method: PaymentMethod.bkash,
          receivedBy: staffB.profile.id,
          rbac: collectorRbac,
        ),
      ]);

      expect(results[0].payment.id, isNot(results[1].payment.id));
      expect(results[0].receipt.receiptNumber, isNot(results[1].receipt.receiptNumber));

      final finalInvoice = await (db.select(db.invoices)
            ..where((t) => t.id.equals(invId)))
          .getSingle();
      expect(finalInvoice.paidPaisa, 100000);
      expect(finalInvoice.remainingPaisa, 0);
      expect(finalInvoice.status, InvoiceStatus.paid);

      // Reconnect and sync both append-only payments
      connectivity.setOnline(true);
      final syncEngine = SyncEngine(
        db: db,
        connectivity: connectivity,
        transport: cloud,
        clock: clock,
      );
      await syncEngine.syncPending(organizationId: session.organization.id);
      expect(cloud.serverPayments.length, 2);

      await db.close();
      await connectivity.dispose();
    });
  });
}
