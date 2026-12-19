// Copyright (c) 2026 Mostakim. All Rights Reserved.
// Proprietary and confidential.

import 'package:billmaster_pro/core/database/app_database.dart';
import 'package:billmaster_pro/core/network/connectivity_service.dart';
import 'package:billmaster_pro/core/security/env_config.dart';
import 'package:billmaster_pro/core/security/secure_session_store.dart';
import 'package:billmaster_pro/core/sync/sync_engine.dart';
import 'package:billmaster_pro/core/utils/billing_clock.dart';
import 'package:billmaster_pro/features/authentication/data/auth_repository.dart';
import 'package:billmaster_pro/features/backups/domain/backup_engine.dart';
import 'package:billmaster_pro/features/billing/domain/billing_engine.dart';
import 'package:billmaster_pro/features/customers/data/customer_repository.dart';
import 'package:billmaster_pro/features/dues/domain/due_classifier.dart';
import 'package:billmaster_pro/features/expenses/data/expense_repository.dart';
import 'package:billmaster_pro/features/notifications/domain/notification_service.dart';
import 'package:billmaster_pro/features/payments/domain/payment_engine.dart';
import 'package:billmaster_pro/features/payments/domain/receipt_pdf_service.dart';
import 'package:billmaster_pro/features/reports/domain/report_engine.dart';
import 'package:billmaster_pro/features/services/data/service_repository.dart';
import 'package:billmaster_pro/features/settings/data/settings_repository.dart';
import 'package:billmaster_pro/features/staff/data/staff_repository.dart';
import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' hide Notification;
import 'package:supabase_flutter/supabase_flutter.dart';

// ── Core Infrastructure Providers ───────────────────────────────────────────

final appDatabaseProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase();
  ref.onDispose(db.close);
  return db;
});

final billingClockProvider = Provider<BillingClock>((ref) => BillingClock());

final networkConnectivityProvider = Provider<NetworkConnectivity>(
  (ref) => DeviceNetworkConnectivity(),
);

final secureSessionStoreProvider = Provider<SecureSessionStore>(
  (ref) => SecureSessionStore(FlutterSecureKeyValueStore()),
);

final cloudSyncTransportProvider = Provider<CloudSyncTransport?>((ref) {
  if (!EnvConfig.isSupabaseConfigured) return null;
  try {
    return SupabaseSyncTransport(Supabase.instance.client);
  } catch (_) {
    return null;
  }
});

// ── Domain Engines ──────────────────────────────────────────────────────────

final billingEngineProvider = Provider<BillingEngine>(
  (ref) => BillingEngine(
    ref.watch(appDatabaseProvider),
    clock: ref.watch(billingClockProvider),
  ),
);

final paymentEngineProvider = Provider<PaymentEngine>(
  (ref) => PaymentEngine(
    ref.watch(appDatabaseProvider),
    billingEngine: ref.watch(billingEngineProvider),
    clock: ref.watch(billingClockProvider),
  ),
);

final receiptPdfServiceProvider = Provider<ReceiptPdfService>(
  (ref) => ReceiptPdfService(),
);

final dueClassifierProvider = Provider<DueClassifier>(
  (ref) => DueClassifier(clock: ref.watch(billingClockProvider)),
);

final syncEngineProvider = Provider<SyncEngine>(
  (ref) => SyncEngine(
    db: ref.watch(appDatabaseProvider),
    connectivity: ref.watch(networkConnectivityProvider),
    transport: ref.watch(cloudSyncTransportProvider),
    clock: ref.watch(billingClockProvider),
  ),
);

final backupEngineProvider = Provider<BackupEngine>(
  (ref) => BackupEngine(
    ref.watch(appDatabaseProvider),
    clock: ref.watch(billingClockProvider),
  ),
);

final reportEngineProvider = Provider<ReportEngine>(
  (ref) => ReportEngine(
    ref.watch(appDatabaseProvider),
    clock: ref.watch(billingClockProvider),
  ),
);

final notificationServiceProvider = Provider<NotificationService>(
  (ref) => NotificationService(
    ref.watch(appDatabaseProvider),
    clock: ref.watch(billingClockProvider),
  ),
);

// ── Repositories ────────────────────────────────────────────────────────────

final authRepositoryProvider = Provider<AuthRepository>(
  (ref) => AuthRepository(
    db: ref.watch(appDatabaseProvider),
    sessionStore: ref.watch(secureSessionStoreProvider),
    clock: ref.watch(billingClockProvider),
  ),
);

final customerRepositoryProvider = Provider<CustomerRepository>(
  (ref) => CustomerRepository(
    ref.watch(appDatabaseProvider),
    clock: ref.watch(billingClockProvider),
  ),
);

final serviceRepositoryProvider = Provider<ServiceRepository>(
  (ref) => ServiceRepository(
    ref.watch(appDatabaseProvider),
    clock: ref.watch(billingClockProvider),
  ),
);

final expenseRepositoryProvider = Provider<ExpenseRepository>(
  (ref) => ExpenseRepository(
    ref.watch(appDatabaseProvider),
    clock: ref.watch(billingClockProvider),
  ),
);

final staffRepositoryProvider = Provider<StaffRepository>(
  (ref) => StaffRepository(
    ref.watch(appDatabaseProvider),
    clock: ref.watch(billingClockProvider),
  ),
);

final settingsRepositoryProvider = Provider<SettingsRepository>(
  (ref) => SettingsRepository(
    ref.watch(appDatabaseProvider),
    clock: ref.watch(billingClockProvider),
  ),
);

// ── App Appearance & Language Providers ─────────────────────────────────────

final themeModeProvider = StateProvider<ThemeMode>((ref) => ThemeMode.dark);

final appLocaleProvider = StateProvider<Locale>((ref) => const Locale('en'));

// ── Session Controller ──────────────────────────────────────────────────────

class SessionController extends AsyncNotifier<AuthSession?> {
  @override
  Future<AuthSession?> build() async {
    final repo = ref.watch(authRepositoryProvider);
    final session = await repo.restoreSession();
    if (session != null) {
      await ref
          .read(billingEngineProvider)
          .refreshOverdueStatuses(session.organization.id);
    }
    return session;
  }

  Future<void> register({
    required String fullName,
    required String email,
    required String password,
    required String organizationName,
    String? phone,
    String? address,
  }) async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(() async {
      final session = await ref.read(authRepositoryProvider).registerAccount(
            fullName: fullName,
            email: email,
            password: password,
            organizationName: organizationName,
            phone: phone,
            address: address,
          );
      return session;
    });
  }

  Future<void> signIn({required String email, required String password}) async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(() async {
      final session = await ref.read(authRepositoryProvider).signIn(
            email: email,
            password: password,
          );
      await ref
          .read(billingEngineProvider)
          .refreshOverdueStatuses(session.organization.id);
      return session;
    });
  }

  Future<void> switchOrganization(String organizationId) async {
    final current = state.valueOrNull;
    if (current == null) return;
    state = const AsyncLoading();
    state = await AsyncValue.guard(() async {
      final session = await ref.read(authRepositoryProvider).switchOrganization(
            userId: current.profile.id,
            organizationId: organizationId,
          );
      await ref
          .read(billingEngineProvider)
          .refreshOverdueStatuses(session.organization.id);
      return session;
    });
  }

  Future<void> createOrganization({
    required String name,
    String? phone,
    String? email,
    String? address,
  }) async {
    final current = state.valueOrNull;
    if (current == null) return;
    state = const AsyncLoading();
    state = await AsyncValue.guard(() async {
      return ref.read(authRepositoryProvider).createOrganization(
            userId: current.profile.id,
            name: name,
            phone: phone,
            email: email,
            address: address,
          );
    });
  }

  Future<void> refreshSession() async {
    final current = state.valueOrNull;
    if (current == null) return;
    state = await AsyncValue.guard(() async {
      return ref.read(authRepositoryProvider).switchOrganization(
            userId: current.profile.id,
            organizationId: current.organization.id,
          );
    });
  }

  Future<void> signOut() async {
    await ref.read(authRepositoryProvider).signOut();
    state = const AsyncData(null);
  }
}

final sessionControllerProvider =
    AsyncNotifierProvider<SessionController, AuthSession?>(
  SessionController.new,
);

/// Convenience refresh tick incremented after mutations so FutureProviders update smoothly.
final dataRefreshTickProvider = StateProvider<int>((ref) => 0);

// ── Reactive Organization Data Providers ────────────────────────────────────

final onlineStatusProvider = StreamProvider<bool>((ref) async* {
  final conn = ref.watch(networkConnectivityProvider);
  yield await conn.isOnline;
  yield* conn.onStatusChanged;
});

final customersStreamProvider = StreamProvider<List<Customer>>((ref) {
  final session = ref.watch(sessionControllerProvider).valueOrNull;
  if (session == null) return const Stream.empty();
  return ref
      .watch(customerRepositoryProvider)
      .watchCustomers(session.organization.id);
});

final servicesStreamProvider = StreamProvider<List<Service>>((ref) {
  final session = ref.watch(sessionControllerProvider).valueOrNull;
  if (session == null) return const Stream.empty();
  return ref
      .watch(serviceRepositoryProvider)
      .watchServices(session.organization.id);
});

final invoicesStreamProvider = StreamProvider<List<Invoice>>((ref) {
  final session = ref.watch(sessionControllerProvider).valueOrNull;
  if (session == null) return const Stream.empty();
  final db = ref.watch(appDatabaseProvider);
  return (db.select(db.invoices)
        ..where((t) => t.organizationId.equals(session.organization.id))
        ..orderBy([(t) => OrderingTerm.desc(t.issueDate)]))
      .watch();
});

final paymentsStreamProvider = StreamProvider<List<Payment>>((ref) {
  final session = ref.watch(sessionControllerProvider).valueOrNull;
  if (session == null) return const Stream.empty();
  final db = ref.watch(appDatabaseProvider);
  return (db.select(db.payments)
        ..where((t) => t.organizationId.equals(session.organization.id))
        ..orderBy([(t) => OrderingTerm.desc(t.paymentDate)]))
      .watch();
});

final expensesStreamProvider = StreamProvider<List<Expense>>((ref) {
  final session = ref.watch(sessionControllerProvider).valueOrNull;
  if (session == null) return const Stream.empty();
  return ref
      .watch(expenseRepositoryProvider)
      .watchExpenses(session.organization.id);
});

final notificationsStreamProvider = StreamProvider<List<Notification>>((ref) {
  final session = ref.watch(sessionControllerProvider).valueOrNull;
  if (session == null) return const Stream.empty();
  final db = ref.watch(appDatabaseProvider);
  return (db.select(db.notifications)
        ..where((t) => t.organizationId.equals(session.organization.id))
        ..orderBy([(t) => OrderingTerm.desc(t.createdAt)]))
      .watch();
});

final syncQueueSummaryProvider = FutureProvider<SyncQueueSummary>((ref) async {
  ref.watch(dataRefreshTickProvider);
  final session = ref.watch(sessionControllerProvider).valueOrNull;
  if (session == null) {
    return const SyncQueueSummary(
      pendingCount: 0,
      syncedCount: 0,
      failedCount: 0,
      conflictCount: 0,
    );
  }
  return ref.watch(syncEngineProvider).getSummary(session.organization.id);
});

final dashboardAnalyticsProvider = FutureProvider<DashboardAnalytics?>((ref) async {
  ref.watch(dataRefreshTickProvider);
  // Also trigger recompute when underlying Drift streams change
  ref.watch(customersStreamProvider);
  ref.watch(invoicesStreamProvider);
  ref.watch(paymentsStreamProvider);
  ref.watch(expensesStreamProvider);

  final session = ref.watch(sessionControllerProvider).valueOrNull;
  if (session == null) return null;
  return ref
      .watch(reportEngineProvider)
      .buildDashboardAnalytics(session.organization.id);
});

final dueRecordsProvider = FutureProvider<List<DueRecord>>((ref) async {
  ref.watch(dataRefreshTickProvider);
  ref.watch(invoicesStreamProvider);
  ref.watch(customersStreamProvider);

  final session = ref.watch(sessionControllerProvider).valueOrNull;
  if (session == null) return const [];
  final db = ref.watch(appDatabaseProvider);
  final classifier = ref.watch(dueClassifierProvider);
  final orgId = session.organization.id;

  final invoices = await (db.select(db.invoices)
        ..where((t) =>
            t.organizationId.equals(orgId) &
            t.status.equals(InvoiceStatus.cancelled).not())
        ..orderBy([(t) => OrderingTerm.asc(t.dueDate)]))
      .get();
  final customers = await (db.select(db.customers)
        ..where((t) => t.organizationId.equals(orgId)))
      .get();
  final custMap = {for (final c in customers) c.id: c};

  final items = await (db.select(db.invoiceItems)
        ..where((t) => t.organizationId.equals(orgId)))
      .get();
  final services = await (db.select(db.services)
        ..where((t) => t.organizationId.equals(orgId)))
      .get();
  final svcMap = {for (final s in services) s.id: s.name};

  final itemsByInvoice = <String, List<String>>{};
  for (final it in items) {
    final name = svcMap[it.serviceId] ?? it.description;
    itemsByInvoice.putIfAbsent(it.invoiceId, () => []).add(name);
  }

  final records = <DueRecord>[];
  for (final inv in invoices) {
    final cust = custMap[inv.customerId];
    if (cust == null) continue;
    records.add(DueRecord(
      invoice: inv,
      customer: cust,
      serviceNames: itemsByInvoice[inv.id] ?? const [],
      buckets: classifier.classifyInvoice(inv),
      daysOverdue: classifier.computeDaysOverdue(inv),
    ));
  }
  return records;
});
