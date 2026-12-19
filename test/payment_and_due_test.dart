import 'package:billmaster_pro/core/database/app_database.dart';
import 'package:billmaster_pro/core/errors/app_exception.dart';
import 'package:billmaster_pro/core/security/rbac.dart';
import 'package:billmaster_pro/core/security/secure_session_store.dart';
import 'package:billmaster_pro/core/utils/billing_clock.dart';
import 'package:billmaster_pro/core/utils/id_generator.dart';
import 'package:billmaster_pro/features/authentication/data/auth_repository.dart';
import 'package:billmaster_pro/features/billing/domain/billing_engine.dart';
import 'package:billmaster_pro/features/customers/data/customer_repository.dart';
import 'package:billmaster_pro/features/dues/domain/due_classifier.dart';
import 'package:billmaster_pro/features/payments/domain/payment_engine.dart';
import 'package:billmaster_pro/features/payments/domain/receipt_pdf_service.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('PaymentEngine — partial payments, idempotency, allocations, reversal & PDF receipt', () {
    late AppDatabase db;
    late BillingClock clock;
    late AuthRepository authRepo;
    late CustomerRepository custRepo;
    late BillingEngine billingEngine;
    late PaymentEngine paymentEngine;
    late AuthSession session;

    setUp(() async {
      db = AppDatabase.inMemory();
      clock = BillingClock(
        timeZoneName: 'Asia/Dhaka',
        nowUtcProvider: () => DateTime.utc(2026, 6, 15, 6, 0),
      );
      authRepo = AuthRepository(
        db: db,
        sessionStore: SecureSessionStore(InMemorySecretStore()),
        clock: clock,
      );
      custRepo = CustomerRepository(db, clock: clock);
      billingEngine = BillingEngine(db, clock: clock);
      paymentEngine = PaymentEngine(db, billingEngine: billingEngine, clock: clock);

      session = await authRepo.registerAccount(
        fullName: 'Owner',
        email: 'owner@isp.bd',
        password: 'password123',
        organizationName: 'Sylhet Broadband',
      );
    });

    tearDown(() async => db.close());

    test('handles partial payment -> full payment, prevents duplicate idempotency key, generates PDF receipt, and reverses append-only', () async {
      final services = await (db.select(db.services)
            ..where((t) => t.organizationId.equals(session.organization.id)))
          .get();
      final svc = services.first;

      final customer = await custRepo.createCustomer(
        organizationId: session.organization.id,
        fullName: 'Tariqul Islam',
        phone: '01911223344',
        initialServices: [
          (serviceId: svc.id, customPricePaisa: 100000, billingDayOverride: 10),
        ],
        actorId: session.profile.id,
        rbac: session.rbac,
      );

      final gen = await billingEngine.generateMonthlyInvoices(
        organizationId: session.organization.id,
        year: 2026,
        month: 6,
        actorId: session.profile.id,
        rbac: session.rbac,
      );
      final invoiceId = gen.createdInvoiceIds.first;

      // 1. Partial payment of ৳400 via bKash
      const idempKey = 'pay-fixed-idempotency-key-001';
      final p1 = await paymentEngine.recordPayment(
        organizationId: session.organization.id,
        invoiceId: invoiceId,
        amountPaisa: 40000,
        method: PaymentMethod.bkash,
        transactionReference: 'BKX998877',
        receivedBy: session.profile.id,
        rbac: session.rbac,
        idempotencyKey: idempKey,
      );
      expect(p1.wasDuplicate, isFalse);
      expect(p1.updatedInvoice.paidPaisa, 40000);
      expect(p1.updatedInvoice.remainingPaisa, 60000);
      expect(p1.updatedInvoice.status, InvoiceStatus.partial);

      // 2. Retry same idempotencyKey -> MUST NOT duplicate payment!
      final p1Dup = await paymentEngine.recordPayment(
        organizationId: session.organization.id,
        invoiceId: invoiceId,
        amountPaisa: 40000,
        method: PaymentMethod.bkash,
        receivedBy: session.profile.id,
        rbac: session.rbac,
        idempotencyKey: idempKey,
      );
      expect(p1Dup.wasDuplicate, isTrue);
      expect(p1Dup.payment.id, p1.payment.id);
      expect(p1Dup.updatedInvoice.paidPaisa, 40000);

      // 3. Collect remaining ৳600 via Cash -> Invoice becomes PAID
      final p2 = await paymentEngine.recordPayment(
        organizationId: session.organization.id,
        invoiceId: invoiceId,
        amountPaisa: 60000,
        method: PaymentMethod.cash,
        receivedBy: session.profile.id,
        rbac: session.rbac,
      );
      expect(p2.updatedInvoice.status, InvoiceStatus.paid);
      expect(p2.updatedInvoice.remainingPaisa, 0);

      // Verify allocations count == 2 and sum == ৳1,000
      final allocs = await (db.select(db.paymentAllocations)
            ..where((t) => t.invoiceId.equals(invoiceId)))
          .get();
      expect(allocs.length, 2);
      expect(allocs.fold<int>(0, (s, a) => s + a.allocatedPaisa), 100000);

      // 4. Generate downloadable PDF receipt & verify valid PDF bytes + SHA-256
      final items = await (db.select(db.invoiceItems)
            ..where((t) => t.invoiceId.equals(invoiceId)))
          .get();
      final pdfDoc = await ReceiptPdfService().buildPaymentReceiptPdf(
        organization: session.organization,
        customer: customer,
        invoice: p2.updatedInvoice,
        items: items,
        payment: p2.payment,
        collectorName: session.profile.fullName,
      );
      expect(pdfDoc.bytes.length, greaterThan(500));
      expect(String.fromCharCodes(pdfDoc.bytes.take(4)), '%PDF');
      expect(pdfDoc.sha256Checksum.length, 64);

      // 5. Collector cannot reverse finalized payment
      expect(
        () => paymentEngine.reversePayment(
          organizationId: session.organization.id,
          originalPaymentId: p2.payment.id,
          reason: 'Collector trying to alter',
          actorId: session.profile.id,
          rbac: const RbacGuard(role: AppRole.collector),
        ),
        throwsA(isA<PermissionDeniedException>()),
      );

      // 6. Owner/Admin reverses p2 via append-only compensating entry
      final rev = await paymentEngine.reversePayment(
        organizationId: session.organization.id,
        originalPaymentId: p2.payment.id,
        reason: 'Wrong invoice selected',
        actorId: session.profile.id,
        rbac: session.rbac,
      );
      expect(rev.originalPayment.isReversed, isTrue);
      expect(rev.reversalPayment.entryType, 'reversal');
      expect(rev.reversalPayment.amountPaisa, -60000);
      expect(rev.updatedInvoice.paidPaisa, 40000);
      expect(rev.updatedInvoice.remainingPaisa, 60000);
      expect(rev.updatedInvoice.status, InvoiceStatus.partial);

      // Original payment is STILL in database (never silently deleted)
      final allPayments = await db.select(db.payments).get();
      expect(allPayments.length, 3);
    });
  });

  group('DueClassifier — all 7 due buckets in Asia/Dhaka', () {
    test('classifies today, tomorrow, upcoming, overdue, partial, old outstanding, and paid accurately', () {
      // Today in Asia/Dhaka = 2026-06-15
      final clock = BillingClock(
        timeZoneName: 'Asia/Dhaka',
        nowUtcProvider: () => DateTime.utc(2026, 6, 15, 6, 0),
      );
      final classifier = DueClassifier(clock: clock);

      Invoice makeInv({
        required BillingDate dueDate,
        required String status,
        int paid = 0,
        int remaining = 100000,
      }) {
        final now = clock.nowUtc();
        return Invoice(
          id: IdGenerator.uuid(),
          organizationId: 'org-1',
          customerId: 'cust-1',
          billingPeriodId: 'bp-1',
          invoiceNumber: 'INV-TEST',
          idempotencyKey: IdGenerator.uuid(),
          issueDate: now,
          dueDate: clock.endOfDayUtc(dueDate),
          subtotalPaisa: 100000,
          carryForwardPaisa: 0,
          discountPaisa: 0,
          adjustmentPaisa: 0,
          totalPaisa: 100000,
          paidPaisa: paid,
          remainingPaisa: remaining,
          status: status,
          isFinalized: true,
          notes: '',
          version: 1,
          syncStatus: 'pending',
          createdAt: now,
          updatedAt: now,
        );
      }

      expect(
        classifier.classifyInvoice(makeInv(dueDate: const BillingDate(2026, 6, 15), status: 'DUE')),
        contains(DueBucket.todaysDue),
      );
      expect(
        classifier.classifyInvoice(makeInv(dueDate: const BillingDate(2026, 6, 16), status: 'DUE')),
        contains(DueBucket.tomorrowsDue),
      );
      expect(
        classifier.classifyInvoice(makeInv(dueDate: const BillingDate(2026, 6, 25), status: 'DUE')),
        contains(DueBucket.upcomingDue),
      );
      expect(
        classifier.classifyInvoice(makeInv(dueDate: const BillingDate(2026, 6, 10), status: 'OVERDUE')),
        contains(DueBucket.overdue),
      );
      expect(
        classifier.classifyInvoice(
          makeInv(dueDate: const BillingDate(2026, 5, 1), status: 'OVERDUE'),
        ),
        containsAll([DueBucket.overdue, DueBucket.oldOutstanding]),
      );
      expect(
        classifier.classifyInvoice(
          makeInv(
            dueDate: const BillingDate(2026, 6, 10),
            status: 'PARTIAL',
            paid: 50000,
            remaining: 50000,
          ),
        ),
        containsAll([DueBucket.partialPayments, DueBucket.overdue]),
      );
      expect(
        classifier.classifyInvoice(
          makeInv(
            dueDate: const BillingDate(2026, 6, 10),
            status: 'PAID',
            paid: 100000,
            remaining: 0,
          ),
        ),
        equals({DueBucket.paid}),
      );
    });
  });

  // Unused import guard for Value
  test('drift companion value sanity', () {
    expect(const Value(1).present, isTrue);
  });
}
