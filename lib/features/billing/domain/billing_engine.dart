// Copyright (c) 2026 Mostakim. All Rights Reserved.
// Proprietary and confidential.

import 'package:billmaster_pro/core/database/app_database.dart';
import 'package:billmaster_pro/core/errors/app_exception.dart';
import 'package:billmaster_pro/core/security/rbac.dart';
import 'package:billmaster_pro/core/utils/billing_clock.dart';
import 'package:billmaster_pro/core/utils/id_generator.dart';
import 'package:drift/drift.dart';

class InvoiceStatus {
  InvoiceStatus._();

  static const String paid = 'PAID';
  static const String partial = 'PARTIAL';
  static const String due = 'DUE';
  static const String overdue = 'OVERDUE';
  static const String cancelled = 'CANCELLED';

  static const List<String> all = [paid, partial, due, overdue, cancelled];
}

class BillingGenerationResult {
  const BillingGenerationResult({
    required this.periodKey,
    required this.createdInvoiceIds,
    required this.skippedCustomerCount,
    required this.totalBilledPaisa,
  });

  final String periodKey;
  final List<String> createdInvoiceIds;
  final int skippedCustomerCount;
  final int totalBilledPaisa;

  int get createdCount => createdInvoiceIds.length;
}

class BillingEngine {
  BillingEngine(this.db, {BillingClock? clock})
      : clock = clock ?? BillingClock();

  final AppDatabase db;
  final BillingClock clock;

  /// Generates monthly invoices for all active customers with active services.
  /// - Prevents duplicates via unique (org, customer, billing_period) & idempotency_key.
  /// - Clamps billing day safely for leap years and month-end dates in Asia/Dhaka.
  /// - Carries forward unpaid arrears cleanly without double-counting prior carry-forwards.
  /// - Never overwrites finalized invoices.
  Future<BillingGenerationResult> generateMonthlyInvoices({
    required String organizationId,
    required int year,
    required int month,
    required String actorId,
    required RbacGuard rbac,
    bool carryForwardUnpaid = true,
  }) async {
    rbac.requirePermission(
      AppPermissions.billingGenerate,
      actionDescription: 'generate monthly invoices',
    );
    if (month < 1 || month > 12 || year < 2000 || year > 2100) {
      throw ValidationException('Invalid billing period: $year-$month');
    }

    return db.transaction(() async {
      final org = await (db.select(db.organizations)
            ..where((t) => t.id.equals(organizationId)))
          .getSingleOrNull();
      if (org == null) {
        throw NotFoundException('Organization $organizationId not found');
      }

      final orgClock = BillingClock(
        timeZoneName: org.timezone,
        nowUtcProvider: clock.nowUtc,
      );

      final periodKey =
          '${year.toString().padLeft(4, '0')}-${month.toString().padLeft(2, '0')}';
      final startDate = orgClock.startOfDayUtc(BillingDate(year, month, 1));
      final lastDay = BillingClock.daysInMonth(year, month);
      final endDate = orgClock.endOfDayUtc(BillingDate(year, month, lastDay));

      var period = await (db.select(db.billingPeriods)
            ..where((t) =>
                t.organizationId.equals(organizationId) &
                t.periodKey.equals(periodKey)))
          .getSingleOrNull();

      if (period == null) {
        final periodId = IdGenerator.uuid();
        await db.into(db.billingPeriods).insert(
              BillingPeriodsCompanion.insert(
                id: periodId,
                organizationId: organizationId,
                periodKey: periodKey,
                year: year,
                month: month,
                startDate: startDate,
                endDate: endDate,
                timezone: Value(org.timezone),
                status: const Value('billed'),
                generatedAt: Value(orgClock.nowUtc()),
                generatedBy: Value(actorId),
              ),
            );
        period = await (db.select(db.billingPeriods)
              ..where((t) => t.id.equals(periodId)))
            .getSingle();
      } else {
        await (db.update(db.billingPeriods)..where((t) => t.id.equals(period!.id)))
            .write(BillingPeriodsCompanion(
          status: const Value('billed'),
          generatedAt: Value(orgClock.nowUtc()),
          generatedBy: Value(actorId),
          updatedAt: Value(orgClock.nowUtc()),
        ));
      }

      final activePeriod = period;
      // Count existing invoices in this period to assign monotonic unique invoice numbers
      final existingInPeriod = await (db.select(db.invoices)
            ..where((t) =>
                t.organizationId.equals(organizationId) &
                t.billingPeriodId.equals(activePeriod.id)))
          .get();
      var seq = existingInPeriod.length;
      final alreadyBilledCustomerIds =
          existingInPeriod.map((i) => i.customerId).toSet();

      final activeCustomers = await (db.select(db.customers)
            ..where((t) =>
                t.organizationId.equals(organizationId) &
                t.accountStatus.equals('active') &
                t.deletedAt.isNull())
            ..orderBy([(t) => OrderingTerm.asc(t.customerCode)]))
          .get();

      final activeServices = await (db.select(db.services)
            ..where((t) =>
                t.organizationId.equals(organizationId) &
                t.isActive.equals(true) &
                t.deletedAt.isNull()))
          .get();
      final serviceMap = {for (final s in activeServices) s.id: s};

      final createdIds = <String>[];
      var skippedCount = 0;
      var totalBilledPaisa = 0;
      final todayDhaka = orgClock.today();

      for (final customer in activeCustomers) {
        if (alreadyBilledCustomerIds.contains(customer.id)) {
          skippedCount++;
          continue;
        }

        final subscriptions = await (db.select(db.customerServices)
              ..where((t) =>
                  t.organizationId.equals(organizationId) &
                  t.customerId.equals(customer.id) &
                  t.status.equals('active') &
                  t.deletedAt.isNull()))
            .get();

        final billableSubs = subscriptions
            .where((sub) => serviceMap.containsKey(sub.serviceId))
            .toList();

        if (billableSubs.isEmpty) {
          skippedCount++;
          continue;
        }

        int subtotalPaisa = 0;
        int? chosenBillingDay;
        for (final sub in billableSubs) {
          final svc = serviceMap[sub.serviceId]!;
          final price = sub.customPricePaisa ?? svc.monthlyPricePaisa;
          subtotalPaisa += price;
          final subDay = sub.billingDayOverride ?? svc.billingDay;
          if (chosenBillingDay == null || subDay < chosenBillingDay) {
            chosenBillingDay = subDay;
          }
        }

        if (subtotalPaisa <= 0) {
          skippedCount++;
          continue;
        }

        // Compute carry-forward arrears strictly from the latest prior unpaid invoice
        // or sum of prior unpaid principal balances (only from prior periods).
        int carryForwardPaisa = 0;
        if (carryForwardUnpaid) {
          final priorOpen = await (db.select(db.invoices)
                ..where((t) =>
                    t.organizationId.equals(organizationId) &
                    t.customerId.equals(customer.id) &
                    t.billingPeriodId.equals(activePeriod.id).not() &
                    t.status.isIn([
                      InvoiceStatus.due,
                      InvoiceStatus.partial,
                      InvoiceStatus.overdue,
                    ]))
                ..orderBy([(t) => OrderingTerm.desc(t.issueDate)]))
              .get();

          // Carry forward the unpaid balance of open prior invoices excluding amounts
          // that were already carried forward into a subsequent invoice.
          for (final prev in priorOpen) {
            final ownUnpaid = prev.remainingPaisa - prev.carryForwardPaisa;
            if (ownUnpaid > 0) {
              carryForwardPaisa += ownUnpaid;
            } else if (priorOpen.length == 1) {
              carryForwardPaisa += prev.remainingPaisa;
            }
          }
          if (carryForwardPaisa == 0 && priorOpen.isNotEmpty) {
            carryForwardPaisa = priorOpen.first.remainingPaisa;
          }
        }

        final billDay = BillingClock.clampBillingDay(
          year,
          month,
          chosenBillingDay ?? org.defaultBillingDay,
        );
        final issueBillingDate = BillingDate(year, month, billDay);
        final dueBillingDate = issueBillingDate.addDays(org.defaultGraceDays);
        final issueUtc = orgClock.startOfDayUtc(issueBillingDate);
        final dueUtc = orgClock.endOfDayUtc(dueBillingDate);

        seq++;
        final invoiceNumber = IdGenerator.invoiceNumber(
          year: year,
          month: month,
          sequence: seq,
          prefix: org.invoiceIdPrefix,
        );
        final idempotencyKey = IdGenerator.invoiceIdempotencyKey(
          organizationId: organizationId,
          customerId: customer.id,
          periodKey: periodKey,
        );

        final totalPaisa = subtotalPaisa + carryForwardPaisa;
        final initialStatus = dueBillingDate < todayDhaka
            ? InvoiceStatus.overdue
            : InvoiceStatus.due;

        final invoiceId = IdGenerator.uuid();
        await db.into(db.invoices).insert(
              InvoicesCompanion.insert(
                id: invoiceId,
                organizationId: organizationId,
                customerId: customer.id,
                billingPeriodId: activePeriod.id,
                invoiceNumber: invoiceNumber,
                idempotencyKey: idempotencyKey,
                issueDate: issueUtc,
                dueDate: dueUtc,
                subtotalPaisa: Value(subtotalPaisa),
                carryForwardPaisa: Value(carryForwardPaisa),
                discountPaisa: const Value(0),
                adjustmentPaisa: const Value(0),
                totalPaisa: Value(totalPaisa),
                paidPaisa: const Value(0),
                remainingPaisa: Value(totalPaisa),
                status: Value(initialStatus),
                isFinalized: const Value(true),
                syncStatus: const Value('pending'),
                createdBy: Value(actorId),
              ),
            );

        for (final sub in billableSubs) {
          final svc = serviceMap[sub.serviceId]!;
          final price = sub.customPricePaisa ?? svc.monthlyPricePaisa;
          await db.into(db.invoiceItems).insert(
                InvoiceItemsCompanion.insert(
                  id: IdGenerator.uuid(),
                  organizationId: organizationId,
                  invoiceId: invoiceId,
                  customerServiceId: Value(sub.id),
                  serviceId: Value(svc.id),
                  description: '${svc.name} ($periodKey)',
                  quantity: const Value(1),
                  unitPricePaisa: price,
                  lineTotalPaisa: price,
                ),
              );
        }

        await db.writeAuditLog(
          organizationId: organizationId,
          actorId: actorId,
          actorRole: rbac.role.code,
          action: 'invoice.generated',
          entityType: 'invoice',
          entityId: invoiceId,
          afterData: {
            'invoice_number': invoiceNumber,
            'customer_id': customer.id,
            'period_key': periodKey,
            'subtotal_paisa': subtotalPaisa,
            'carry_forward_paisa': carryForwardPaisa,
            'total_paisa': totalPaisa,
          },
        );

        await db.enqueueSync(
          organizationId: organizationId,
          entityType: 'invoice',
          entityId: invoiceId,
          operation: 'insert',
          idempotencyKey: idempotencyKey,
          payload: {
            'id': invoiceId,
            'organization_id': organizationId,
            'customer_id': customer.id,
            'billing_period_id': activePeriod.id,
            'period_key': periodKey,
            'invoice_number': invoiceNumber,
            'idempotency_key': idempotencyKey,
            'issue_date': issueUtc.toIso8601String(),
            'due_date': dueUtc.toIso8601String(),
            'subtotal_paisa': subtotalPaisa,
            'carry_forward_paisa': carryForwardPaisa,
            'total_paisa': totalPaisa,
            'status': initialStatus,
          },
        );

        createdIds.add(invoiceId);
        totalBilledPaisa += totalPaisa;
      }

      return BillingGenerationResult(
        periodKey: periodKey,
        createdInvoiceIds: createdIds,
        skippedCustomerCount: skippedCount,
        totalBilledPaisa: totalBilledPaisa,
      );
    });
  }

  /// Creates an append-only adjustment (discount, late_fee, credit, debit, write_off)
  /// without silently mutating finalized invoice base charges.
  Future<Invoice> applyAdjustment({
    required String organizationId,
    required String invoiceId,
    required String adjustmentType,
    required int amountPaisa,
    required String reason,
    required String actorId,
    required RbacGuard rbac,
    String? idempotencyKey,
  }) async {
    rbac.requirePermission(
      AppPermissions.invoicesAdjust,
      actionDescription: 'apply invoice adjustment',
    );
    if (amountPaisa == 0) {
      throw const ValidationException('Adjustment amount cannot be zero.');
    }
    if (reason.trim().isEmpty) {
      throw const ValidationException('Adjustment reason is required.');
    }

    const validTypes = {'discount', 'late_fee', 'credit', 'debit', 'write_off'};
    if (!validTypes.contains(adjustmentType)) {
      throw ValidationException('Invalid adjustment type: $adjustmentType');
    }

    final key = idempotencyKey ??
        IdGenerator.adjustmentIdempotencyKey(
          organizationId: organizationId,
          invoiceId: invoiceId,
        );

    return db.transaction(() async {
      final inv = await (db.select(db.invoices)
            ..where((t) =>
                t.id.equals(invoiceId) & t.organizationId.equals(organizationId)))
          .getSingleOrNull();
      if (inv == null) {
        throw NotFoundException('Invoice $invoiceId not found.');
      }
      if (inv.status == InvoiceStatus.cancelled) {
        throw const FinancialIntegrityException(
          'Cannot apply an adjustment to a cancelled invoice.',
        );
      }

      // Normalize sign: discounts/credits/write_offs reduce total, late_fee/debit increase total
      final signedAmount = switch (adjustmentType) {
        'discount' || 'credit' || 'write_off' => -amountPaisa.abs(),
        _ => amountPaisa.abs(),
      };

      final existing = await (db.select(db.adjustments)
            ..where((t) =>
                t.organizationId.equals(organizationId) &
                t.idempotencyKey.equals(key)))
          .getSingleOrNull();

      if (existing == null) {
        final adjId = IdGenerator.uuid();
        await db.into(db.adjustments).insert(
              AdjustmentsCompanion.insert(
                id: adjId,
                organizationId: organizationId,
                invoiceId: invoiceId,
                customerId: inv.customerId,
                adjustmentType: adjustmentType,
                amountPaisa: signedAmount,
                reason: reason.trim(),
                idempotencyKey: key,
                createdBy: actorId,
                syncStatus: const Value('pending'),
              ),
            );

        await db.writeAuditLog(
          organizationId: organizationId,
          actorId: actorId,
          actorRole: rbac.role.code,
          action: 'invoice.adjusted',
          entityType: 'invoice',
          entityId: invoiceId,
          afterData: {
            'adjustment_id': adjId,
            'type': adjustmentType,
            'amount_paisa': signedAmount,
            'reason': reason.trim(),
          },
        );

        await db.enqueueSync(
          organizationId: organizationId,
          entityType: 'adjustment',
          entityId: adjId,
          operation: 'rpc',
          idempotencyKey: key,
          payload: {
            'id': adjId,
            'organization_id': organizationId,
            'invoice_id': invoiceId,
            'adjustment_type': adjustmentType,
            'amount_paisa': signedAmount,
            'reason': reason.trim(),
            'idempotency_key': key,
          },
        );
      }

      return recalculateInvoiceInTx(invoiceId);
    });
  }

  /// Cancels an invoice while preserving full historical record (never deletes).
  Future<Invoice> cancelInvoice({
    required String organizationId,
    required String invoiceId,
    required String reason,
    required String actorId,
    required RbacGuard rbac,
  }) async {
    rbac.requirePermission(
      AppPermissions.invoicesWrite,
      actionDescription: 'cancel invoice',
    );
    if (reason.trim().isEmpty) {
      throw const ValidationException('Cancellation reason is required.');
    }

    return db.transaction(() async {
      final inv = await (db.select(db.invoices)
            ..where((t) =>
                t.id.equals(invoiceId) & t.organizationId.equals(organizationId)))
          .getSingleOrNull();
      if (inv == null) {
        throw NotFoundException('Invoice $invoiceId not found.');
      }
      if (inv.status == InvoiceStatus.cancelled) {
        return inv;
      }
      if (inv.paidPaisa > 0) {
        throw const FinancialIntegrityException(
          'Cannot cancel an invoice with active payments. Reverse payments first.',
        );
      }

      final now = clock.nowUtc();
      await (db.update(db.invoices)..where((t) => t.id.equals(invoiceId))).write(
        InvoicesCompanion(
          status: const Value(InvoiceStatus.cancelled),
          remainingPaisa: const Value(0),
          cancelledAt: Value(now),
          cancelReason: Value(reason.trim()),
          version: Value(inv.version + 1),
          syncStatus: const Value('pending'),
          updatedAt: Value(now),
        ),
      );

      await db.writeAuditLog(
        organizationId: organizationId,
        actorId: actorId,
        actorRole: rbac.role.code,
        action: 'invoice.cancelled',
        entityType: 'invoice',
        entityId: invoiceId,
        beforeData: {'status': inv.status, 'remaining_paisa': inv.remainingPaisa},
        afterData: {'status': InvoiceStatus.cancelled, 'reason': reason.trim()},
      );

      await db.enqueueSync(
        organizationId: organizationId,
        entityType: 'invoice',
        entityId: invoiceId,
        operation: 'update',
        idempotencyKey: 'inv_cancel:$invoiceId:${inv.version + 1}',
        payload: {
          'id': invoiceId,
          'organization_id': organizationId,
          'status': InvoiceStatus.cancelled,
          'cancel_reason': reason.trim(),
          'version': inv.version + 1,
        },
      );

      return (db.select(db.invoices)..where((t) => t.id.equals(invoiceId)))
          .getSingle();
    });
  }

  /// Recalculates total, paid, remaining, and status strictly from ledger rows.
  Future<Invoice> recalculateInvoiceInTx(String invoiceId) async {
    final inv = await (db.select(db.invoices)..where((t) => t.id.equals(invoiceId)))
        .getSingleOrNull();
    if (inv == null) {
      throw NotFoundException('Invoice $invoiceId not found.');
    }
    if (inv.status == InvoiceStatus.cancelled) return inv;

    final org = await (db.select(db.organizations)
          ..where((t) => t.id.equals(inv.organizationId)))
        .getSingleOrNull();
    final orgClock = BillingClock(
      timeZoneName: org?.timezone ?? BillingClock.defaultTimeZone,
      nowUtcProvider: clock.nowUtc,
    );

    final adjs = await (db.select(db.adjustments)
          ..where((t) => t.invoiceId.equals(invoiceId)))
        .get();

    int discountPaisa = 0;
    int otherAdjPaisa = 0;
    for (final adj in adjs) {
      if (adj.adjustmentType == 'discount') {
        discountPaisa += adj.amountPaisa.abs();
      } else {
        otherAdjPaisa += adj.amountPaisa;
      }
    }

    final allocs = await (db.select(db.paymentAllocations)
          ..where((t) => t.invoiceId.equals(invoiceId)))
        .get();
    var paidPaisa = allocs.fold<int>(0, (sum, a) => sum + a.allocatedPaisa);
    if (paidPaisa < 0) paidPaisa = 0;

    var totalPaisa =
        inv.subtotalPaisa + inv.carryForwardPaisa - discountPaisa + otherAdjPaisa;
    if (totalPaisa < 0) totalPaisa = 0;

    var remainingPaisa = totalPaisa - paidPaisa;
    if (remainingPaisa < 0) remainingPaisa = 0;

    final dueBillingDate = orgClock.toBillingDate(inv.dueDate);
    final todayBillingDate = orgClock.today();

    final String status;
    if (remainingPaisa == 0) {
      status = InvoiceStatus.paid;
    } else if (paidPaisa > 0) {
      status = InvoiceStatus.partial;
    } else if (dueBillingDate < todayBillingDate) {
      status = InvoiceStatus.overdue;
    } else {
      status = InvoiceStatus.due;
    }

    await (db.update(db.invoices)..where((t) => t.id.equals(invoiceId))).write(
      InvoicesCompanion(
        discountPaisa: Value(discountPaisa),
        adjustmentPaisa: Value(otherAdjPaisa),
        totalPaisa: Value(totalPaisa),
        paidPaisa: Value(paidPaisa),
        remainingPaisa: Value(remainingPaisa),
        status: Value(status),
        version: Value(inv.version + 1),
        updatedAt: Value(orgClock.nowUtc()),
      ),
    );

    return (db.select(db.invoices)..where((t) => t.id.equals(invoiceId)))
        .getSingle();
  }

  /// Refreshes DUE -> OVERDUE statuses based on Asia/Dhaka date.
  Future<int> refreshOverdueStatuses(String organizationId) async {
    return db.transaction(() async {
      final org = await (db.select(db.organizations)
            ..where((t) => t.id.equals(organizationId)))
          .getSingleOrNull();
      final orgClock = BillingClock(
        timeZoneName: org?.timezone ?? BillingClock.defaultTimeZone,
        nowUtcProvider: clock.nowUtc,
      );
      final today = orgClock.today();

      final dueInvoices = await (db.select(db.invoices)
            ..where((t) =>
                t.organizationId.equals(organizationId) &
                t.status.equals(InvoiceStatus.due)))
          .get();

      int updated = 0;
      for (final inv in dueInvoices) {
        if (orgClock.toBillingDate(inv.dueDate) < today) {
          await (db.update(db.invoices)..where((t) => t.id.equals(inv.id))).write(
            InvoicesCompanion(
              status: const Value(InvoiceStatus.overdue),
              updatedAt: Value(orgClock.nowUtc()),
            ),
          );
          updated++;
        }
      }
      return updated;
    });
  }
}
