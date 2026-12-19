// Copyright (c) 2026 Mostakim. All Rights Reserved.
// Proprietary and confidential.

import 'package:billmaster_pro/core/database/app_database.dart';
import 'package:billmaster_pro/core/errors/app_exception.dart';
import 'package:billmaster_pro/core/security/rbac.dart';
import 'package:billmaster_pro/core/utils/billing_clock.dart';
import 'package:billmaster_pro/core/utils/id_generator.dart';
import 'package:billmaster_pro/features/billing/domain/billing_engine.dart';
import 'package:drift/drift.dart';

enum PaymentMethod {
  cash('cash', 'Cash'),
  bkash('bkash', 'bKash'),
  nagad('nagad', 'Nagad'),
  rocket('rocket', 'Rocket'),
  bank('bank', 'Bank'),
  other('other', 'Other');

  const PaymentMethod(this.code, this.label);
  final String code;
  final String label;

  static PaymentMethod fromCode(String code) {
    return PaymentMethod.values.firstWhere(
      (m) => m.code == code.toLowerCase(),
      orElse: () => PaymentMethod.other,
    );
  }
}

class PaymentRecordResult {
  const PaymentRecordResult({
    required this.payment,
    required this.receipt,
    required this.updatedInvoice,
    required this.wasDuplicate,
    required this.overpaidPaisa,
  });

  final Payment payment;
  final Receipt receipt;
  final Invoice updatedInvoice;
  final bool wasDuplicate;
  final int overpaidPaisa;
}

class PaymentReversalResult {
  const PaymentReversalResult({
    required this.originalPayment,
    required this.reversalPayment,
    required this.updatedInvoice,
  });

  final Payment originalPayment;
  final Payment reversalPayment;
  final Invoice updatedInvoice;
}

/// Transactional, append-only Payment Engine.
/// - Enforces idempotency keys (zero duplicate payment processing).
/// - Uses Drift database transactions for atomic ledger + allocation + receipt + invoice update.
/// - Supports full and partial payments.
/// - Supports append-only payment reversals (never deletes finalized transactions).
class PaymentEngine {
  PaymentEngine(this.db, {BillingEngine? billingEngine, BillingClock? clock})
      : clock = clock ?? BillingClock(),
        billingEngine = billingEngine ?? BillingEngine(db, clock: clock);

  final AppDatabase db;
  final BillingClock clock;
  final BillingEngine billingEngine;

  Future<PaymentRecordResult> recordPayment({
    required String organizationId,
    required String invoiceId,
    required int amountPaisa,
    required PaymentMethod method,
    required String receivedBy,
    required RbacGuard rbac,
    String transactionReference = '',
    String note = '',
    DateTime? paymentDate,
    String? idempotencyKey,
    bool allowOverpayment = false,
  }) async {
    rbac.requirePermission(
      AppPermissions.paymentsCollect,
      actionDescription: 'collect payment',
    );

    if (amountPaisa <= 0) {
      throw const ValidationException('Payment amount must be greater than ৳0.');
    }

    final key = idempotencyKey ??
        IdGenerator.paymentIdempotencyKey(
          organizationId: organizationId,
          invoiceId: invoiceId,
        );

    return db.transaction(() async {
      // 1. Idempotency check: prevent duplicate payment processing
      final existingPayment = await (db.select(db.payments)
            ..where((t) =>
                t.organizationId.equals(organizationId) &
                t.idempotencyKey.equals(key)))
          .getSingleOrNull();

      if (existingPayment != null) {
        final existingReceipt = await (db.select(db.receipts)
              ..where((t) => t.paymentId.equals(existingPayment.id)))
            .getSingle();
        final existingInvoice = await (db.select(db.invoices)
              ..where((t) => t.id.equals(existingPayment.invoiceId)))
            .getSingle();
        final overpaid = (existingInvoice.paidPaisa - existingInvoice.totalPaisa);
        return PaymentRecordResult(
          payment: existingPayment,
          receipt: existingReceipt,
          updatedInvoice: existingInvoice,
          wasDuplicate: true,
          overpaidPaisa: overpaid > 0 ? overpaid : 0,
        );
      }

      // 2. Validate invoice exists and is payable
      final invoice = await (db.select(db.invoices)
            ..where((t) =>
                t.id.equals(invoiceId) & t.organizationId.equals(organizationId)))
          .getSingleOrNull();
      if (invoice == null) {
        throw NotFoundException('Invoice $invoiceId not found.');
      }
      if (invoice.status == InvoiceStatus.cancelled) {
        throw const FinancialIntegrityException(
          'Cannot collect payment on a cancelled invoice.',
        );
      }
      if (!allowOverpayment && invoice.remainingPaisa == 0) {
        throw const FinancialIntegrityException(
          'This invoice is already fully paid.',
        );
      }
      if (!allowOverpayment && amountPaisa > invoice.remainingPaisa) {
        throw ValidationException(
          'Payment exceeds remaining due (${invoice.remainingPaisa} paisa).',
        );
      }

      final org = await (db.select(db.organizations)
            ..where((t) => t.id.equals(organizationId)))
          .getSingle();
      final orgClock = BillingClock(
        timeZoneName: org.timezone,
        nowUtcProvider: clock.nowUtc,
      );
      final payUtc = (paymentDate ?? orgClock.nowUtc()).toUtc();
      final payDateDhaka = orgClock.toBillingDate(payUtc);

      // 3. Generate unique monotonic receipt number for the month
      final existingReceipts = await (db.select(db.receipts)
            ..where((t) => t.organizationId.equals(organizationId)))
          .get();
      var seq = existingReceipts.length + 1;
      var receiptNum = IdGenerator.receiptNumber(
        year: payDateDhaka.year,
        month: payDateDhaka.month,
        sequence: seq,
        prefix: org.receiptIdPrefix,
      );
      final existingNums = existingReceipts.map((r) => r.receiptNumber).toSet();
      while (existingNums.contains(receiptNum)) {
        seq++;
        receiptNum = IdGenerator.receiptNumber(
          year: payDateDhaka.year,
          month: payDateDhaka.month,
          sequence: seq,
          prefix: org.receiptIdPrefix,
        );
      }

      final paymentId = IdGenerator.uuid();
      final receiptId = IdGenerator.uuid();

      // 4. Insert append-only payment
      await db.into(db.payments).insert(
            PaymentsCompanion.insert(
              id: paymentId,
              organizationId: organizationId,
              customerId: invoice.customerId,
              invoiceId: invoiceId,
              idempotencyKey: key,
              amountPaisa: amountPaisa,
              paymentMethod: method.code,
              transactionReference: Value(transactionReference.trim()),
              paymentDate: Value(payUtc),
              receivedBy: receivedBy,
              note: Value(note.trim()),
              receiptNumber: receiptNum,
              entryType: const Value('payment'),
              syncStatus: const Value('pending'),
            ),
          );

      // 5. Insert payment allocation
      await db.into(db.paymentAllocations).insert(
            PaymentAllocationsCompanion.insert(
              id: IdGenerator.uuid(),
              organizationId: organizationId,
              paymentId: paymentId,
              invoiceId: invoiceId,
              allocatedPaisa: amountPaisa,
            ),
          );

      // 6. Insert receipt
      await db.into(db.receipts).insert(
            ReceiptsCompanion.insert(
              id: receiptId,
              organizationId: organizationId,
              paymentId: paymentId,
              invoiceId: invoiceId,
              customerId: invoice.customerId,
              receiptNumber: receiptNum,
              issuedAt: Value(payUtc),
              issuedBy: receivedBy,
            ),
          );

      // 7. Recalculate invoice status & remaining balance
      final updatedInvoice = await billingEngine.recalculateInvoiceInTx(invoiceId);
      final overpaid = updatedInvoice.paidPaisa - updatedInvoice.totalPaisa;

      // 8. Append audit log
      await db.writeAuditLog(
        organizationId: organizationId,
        actorId: receivedBy,
        actorRole: rbac.role.code,
        action: 'payment.recorded',
        entityType: 'payment',
        entityId: paymentId,
        afterData: {
          'invoice_id': invoiceId,
          'customer_id': invoice.customerId,
          'amount_paisa': amountPaisa,
          'method': method.code,
          'receipt_number': receiptNum,
          'idempotency_key': key,
        },
      );

      // 9. Enqueue append-only idempotent sync operation
      await db.enqueueSync(
        organizationId: organizationId,
        entityType: 'payment',
        entityId: paymentId,
        operation: 'rpc',
        idempotencyKey: key,
        payload: {
          'rpc': 'record_payment_idempotent',
          'p_payment_id': paymentId,
          'p_org_id': organizationId,
          'p_customer_id': invoice.customerId,
          'p_invoice_id': invoiceId,
          'p_amount_paisa': amountPaisa,
          'p_payment_method': method.code,
          'p_transaction_reference': transactionReference.trim(),
          'p_payment_date': payUtc.toIso8601String(),
          'p_note': note.trim(),
          'p_receipt_number': receiptNum,
          'p_idempotency_key': key,
        },
      );

      final savedPayment = await (db.select(db.payments)
            ..where((t) => t.id.equals(paymentId)))
          .getSingle();
      final savedReceipt = await (db.select(db.receipts)
            ..where((t) => t.id.equals(receiptId)))
          .getSingle();

      return PaymentRecordResult(
        payment: savedPayment,
        receipt: savedReceipt,
        updatedInvoice: updatedInvoice,
        wasDuplicate: false,
        overpaidPaisa: overpaid > 0 ? overpaid : 0,
      );
    });
  }

  /// Reverses a finalized payment via an append-only compensating reversal entry.
  /// Never deletes the original payment. Collectors are blocked by RBAC.
  Future<PaymentReversalResult> reversePayment({
    required String organizationId,
    required String originalPaymentId,
    required String reason,
    required String actorId,
    required RbacGuard rbac,
  }) async {
    rbac.requirePermission(
      AppPermissions.paymentsReverse,
      actionDescription: 'reverse finalized payment',
    );
    if (reason.trim().isEmpty) {
      throw const ValidationException('Reversal reason is required.');
    }

    return db.transaction(() async {
      final original = await (db.select(db.payments)
            ..where((t) =>
                t.id.equals(originalPaymentId) &
                t.organizationId.equals(organizationId)))
          .getSingleOrNull();
      if (original == null) {
        throw NotFoundException('Payment $originalPaymentId not found.');
      }
      if (original.isReversed || original.entryType != 'payment') {
        throw const FinancialIntegrityException(
          'Payment has already been reversed or is itself a reversal entry.',
        );
      }

      final revId = IdGenerator.uuid();
      final revKey = IdGenerator.reversalIdempotencyKey(
        organizationId: organizationId,
        originalPaymentId: originalPaymentId,
      );
      final revReceiptNum = 'REV-${original.receiptNumber}';
      final now = clock.nowUtc();

      await db.into(db.payments).insert(
            PaymentsCompanion.insert(
              id: revId,
              organizationId: organizationId,
              customerId: original.customerId,
              invoiceId: original.invoiceId,
              idempotencyKey: revKey,
              amountPaisa: -original.amountPaisa.abs(),
              paymentMethod: original.paymentMethod,
              transactionReference: Value(original.transactionReference),
              paymentDate: Value(now),
              receivedBy: actorId,
              note: Value('REVERSAL: ${reason.trim()}'),
              receiptNumber: revReceiptNum,
              entryType: const Value('reversal'),
              reversedPaymentId: Value(original.id),
              syncStatus: const Value('pending'),
            ),
          );

      await (db.update(db.payments)..where((t) => t.id.equals(original.id)))
          .write(const PaymentsCompanion(isReversed: Value(true)));

      await db.into(db.paymentAllocations).insert(
            PaymentAllocationsCompanion.insert(
              id: IdGenerator.uuid(),
              organizationId: organizationId,
              paymentId: revId,
              invoiceId: original.invoiceId,
              allocatedPaisa: -original.amountPaisa.abs(),
            ),
          );

      final updatedInvoice =
          await billingEngine.recalculateInvoiceInTx(original.invoiceId);

      await db.writeAuditLog(
        organizationId: organizationId,
        actorId: actorId,
        actorRole: rbac.role.code,
        action: 'payment.reversed',
        entityType: 'payment',
        entityId: original.id,
        beforeData: {
          'amount_paisa': original.amountPaisa,
          'receipt_number': original.receiptNumber,
        },
        afterData: {
          'reversal_payment_id': revId,
          'reason': reason.trim(),
        },
      );

      await db.enqueueSync(
        organizationId: organizationId,
        entityType: 'payment_reversal',
        entityId: revId,
        operation: 'rpc',
        idempotencyKey: revKey,
        payload: {
          'rpc': 'reverse_payment',
          'p_org_id': organizationId,
          'p_original_payment_id': original.id,
          'p_reason': reason.trim(),
          'p_idempotency_key': revKey,
          'p_reversal_receipt_number': revReceiptNum,
        },
      );

      final updatedOriginal = await (db.select(db.payments)
            ..where((t) => t.id.equals(original.id)))
          .getSingle();
      final reversalPayment = await (db.select(db.payments)
            ..where((t) => t.id.equals(revId)))
          .getSingle();

      return PaymentReversalResult(
        originalPayment: updatedOriginal,
        reversalPayment: reversalPayment,
        updatedInvoice: updatedInvoice,
      );
    });
  }
}
