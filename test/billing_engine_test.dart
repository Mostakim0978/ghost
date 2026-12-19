import 'package:billmaster_pro/core/database/app_database.dart';
import 'package:billmaster_pro/core/errors/app_exception.dart';
import 'package:billmaster_pro/core/security/secure_session_store.dart';
import 'package:billmaster_pro/core/utils/billing_clock.dart';
import 'package:billmaster_pro/core/utils/money.dart';
import 'package:billmaster_pro/features/authentication/data/auth_repository.dart';
import 'package:billmaster_pro/features/billing/domain/billing_engine.dart';
import 'package:billmaster_pro/features/customers/data/customer_repository.dart';
import 'package:billmaster_pro/features/services/data/service_repository.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Money (Integer Paisa) precision', () {
    test('parses BDT strings into exact integer paisa without float drift', () {
      expect(Money.parseBdt('1250').paisa, 125000);
      expect(Money.parseBdt('1,250.50').paisa, 125050);
      expect(Money.parseBdt('৳99.05').paisa, 9905);
      expect(Money.parseBdt('0.1').paisa, 10);
      expect(Money.parseBdt('-25.75').paisa, -2575);

      // Classic float pitfall: 0.10 + 0.20 == 0.30 exact in integer paisa
      final sum = Money.parseBdt('0.10') + Money.parseBdt('0.20');
      expect(sum.paisa, 30);
      expect(sum.format(showDecimalsWhenZero: true), '৳0.30');
    });

    test('rejects invalid BDT formats', () {
      expect(() => Money.parseBdt(''), throwsA(isA<ValidationException>()));
      expect(() => Money.parseBdt('12.345'), throwsA(isA<ValidationException>()));
      expect(() => Money.parseBdt('abc'), throwsA(isA<ValidationException>()));
    });
  });

  group('BillingClock — Asia/Dhaka, leap years & month-end edge cases', () {
    test('clamps billing day 31 accurately across leap year & short months', () {
      expect(BillingClock.clampBillingDay(2024, 2, 31), 29); // Leap year Feb
      expect(BillingClock.clampBillingDay(2026, 2, 31), 28); // Non-leap Feb
      expect(BillingClock.clampBillingDay(2026, 4, 31), 30); // April
      expect(BillingClock.clampBillingDay(2026, 1, 31), 31); // January
    });

    test('evaluates Asia/Dhaka (UTC+6) midnight boundary correctly', () {
      // 2026-01-31 18:30:00Z is 2026-02-01 00:30:00 in Asia/Dhaka!
      final clock = BillingClock(
        timeZoneName: 'Asia/Dhaka',
        nowUtcProvider: () => DateTime.utc(2026, 1, 31, 18, 30),
      );
      expect(clock.today(), const BillingDate(2026, 2, 1));
    });
  });

  group('BillingEngine — generation, duplicates, carry-forward & adjustments', () {
    late AppDatabase db;
    late BillingClock clock;
    late AuthRepository authRepo;
    late CustomerRepository custRepo;
    late ServiceRepository svcRepo;
    late BillingEngine billingEngine;
    late AuthSession session;

    setUp(() async {
      db = AppDatabase.inMemory();
      clock = BillingClock(
        timeZoneName: 'Asia/Dhaka',
        nowUtcProvider: () => DateTime.utc(2024, 2, 10, 6, 0),
      );
      authRepo = AuthRepository(
        db: db,
        sessionStore: SecureSessionStore(InMemorySecretStore()),
        clock: clock,
      );
      custRepo = CustomerRepository(db, clock: clock);
      svcRepo = ServiceRepository(db, clock: clock);
      billingEngine = BillingEngine(db, clock: clock);

      session = await authRepo.registerAccount(
        fullName: 'Owner Rahman',
        email: 'owner@dhakanet.com',
        password: 'securePassword123',
        organizationName: 'Dhaka Fiber Net',
      );
    });

    tearDown(() async => db.close());

    test('generates monthly invoices with custom pricing, prevents duplicates, and handles leap year billingDay=31', () async {
      final wifi = await svcRepo.createService(
        organizationId: session.organization.id,
        name: 'Fiber 30 Mbps',
        monthlyPricePaisa: 100000, // ৳1,000
        billingDay: 31,
        actorId: session.profile.id,
        rbac: session.rbac,
      );
      final dish = await svcRepo.createService(
        organizationId: session.organization.id,
        name: 'HD Cable',
        monthlyPricePaisa: 35000, // ৳350
        billingDay: 31,
        actorId: session.profile.id,
        rbac: session.rbac,
      );

      // Customer with 2 services, one with custom price ৳900 instead of ৳1,000
      final customer = await custRepo.createCustomer(
        organizationId: session.organization.id,
        fullName: 'Karim Uddin',
        phone: '01711000001',
        initialServices: [
          (serviceId: wifi.id, customPricePaisa: 90000, billingDayOverride: 31),
          (serviceId: dish.id, customPricePaisa: null, billingDayOverride: null),
        ],
        actorId: session.profile.id,
        rbac: session.rbac,
      );
      expect(customer.customerCode, 'CUS-000001');

      // Generate Feb 2024 (leap year) -> billingDay 31 clamped to Feb 29
      final run1 = await billingEngine.generateMonthlyInvoices(
        organizationId: session.organization.id,
        year: 2024,
        month: 2,
        actorId: session.profile.id,
        rbac: session.rbac,
      );
      expect(run1.createdCount, 1);
      expect(run1.totalBilledPaisa, 125000); // ৳900 + ৳350

      final inv = await (db.select(db.invoices)
            ..where((t) => t.id.equals(run1.createdInvoiceIds.first)))
          .getSingle();
      expect(inv.invoiceNumber, 'INV-202402-000001');
      expect(clock.toBillingDate(inv.issueDate), const BillingDate(2024, 2, 29));
      expect(inv.status, InvoiceStatus.due);
      expect(inv.isFinalized, isTrue);

      // Re-run for same period -> MUST NOT create duplicate invoice
      final run2 = await billingEngine.generateMonthlyInvoices(
        organizationId: session.organization.id,
        year: 2024,
        month: 2,
        actorId: session.profile.id,
        rbac: session.rbac,
      );
      expect(run2.createdCount, 0);
      expect(run2.skippedCustomerCount, 1);
    });

    test('carries forward unpaid balances, applies adjustments, and excludes suspended services', () async {
      final services = await (db.select(db.services)
            ..where((t) => t.organizationId.equals(session.organization.id)))
          .get();
      final wifi = services.first; // ৳800

      final cust = await custRepo.createCustomer(
        organizationId: session.organization.id,
        fullName: 'Nasrin Akter',
        phone: '01811000002',
        initialServices: [
          (serviceId: wifi.id, customPricePaisa: 80000, billingDayOverride: 1),
        ],
        actorId: session.profile.id,
        rbac: session.rbac,
      );

      // Generate Jan 2024 invoice (৳800)
      final jan = await billingEngine.generateMonthlyInvoices(
        organizationId: session.organization.id,
        year: 2024,
        month: 1,
        actorId: session.profile.id,
        rbac: session.rbac,
      );
      final janInvId = jan.createdInvoiceIds.first;

      // Apply ৳100 discount via append-only adjustment -> remaining becomes ৳700
      final adjusted = await billingEngine.applyAdjustment(
        organizationId: session.organization.id,
        invoiceId: janInvId,
        adjustmentType: 'discount',
        amountPaisa: 10000,
        reason: 'Loyal customer discount',
        actorId: session.profile.id,
        rbac: session.rbac,
      );
      expect(adjusted.discountPaisa, 10000);
      expect(adjusted.totalPaisa, 70000);
      expect(adjusted.remainingPaisa, 70000);

      // Generate Feb 2024 invoice -> carries forward ৳700 + ৳800 new = ৳1,500
      final feb = await billingEngine.generateMonthlyInvoices(
        organizationId: session.organization.id,
        year: 2024,
        month: 2,
        actorId: session.profile.id,
        rbac: session.rbac,
      );
      final febInv = await (db.select(db.invoices)
            ..where((t) => t.id.equals(feb.createdInvoiceIds.first)))
          .getSingle();
      expect(febInv.subtotalPaisa, 80000);
      expect(febInv.carryForwardPaisa, 70000);
      expect(febInv.totalPaisa, 150000);

      // Suspend customer subscription -> March 2024 should skip this customer
      final subs = await (db.select(db.customerServices)
            ..where((t) => t.customerId.equals(cust.id)))
          .get();
      await custRepo.updateSubscriptionStatus(
        organizationId: session.organization.id,
        subscriptionId: subs.first.id,
        status: 'suspended',
        actorId: session.profile.id,
        rbac: session.rbac,
      );

      final mar = await billingEngine.generateMonthlyInvoices(
        organizationId: session.organization.id,
        year: 2024,
        month: 3,
        actorId: session.profile.id,
        rbac: session.rbac,
      );
      expect(mar.createdCount, 0);
      expect(mar.skippedCustomerCount, 1);

      // Cancel Feb invoice preserves historical record
      final cancelled = await billingEngine.cancelInvoice(
        organizationId: session.organization.id,
        invoiceId: febInv.id,
        reason: 'Service suspended',
        actorId: session.profile.id,
        rbac: session.rbac,
      );
      expect(cancelled.status, InvoiceStatus.cancelled);
      expect(cancelled.remainingPaisa, 0);
    });
  });
}
