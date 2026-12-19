// Copyright (c) 2026 Mostakim. All Rights Reserved.
// Proprietary and confidential.

import 'package:billmaster_pro/core/database/app_database.dart';
import 'package:billmaster_pro/core/errors/app_exception.dart';
import 'package:billmaster_pro/core/security/rbac.dart';
import 'package:billmaster_pro/core/utils/billing_clock.dart';
import 'package:billmaster_pro/core/utils/id_generator.dart';
import 'package:billmaster_pro/core/utils/validators.dart';
import 'package:billmaster_pro/features/payments/domain/payment_engine.dart';
import 'package:drift/drift.dart';

class ExpenseCategories {
  ExpenseCategories._();

  static const List<String> defaults = [
    'Bandwidth / Upstream',
    'Fiber & Cable Materials',
    'Router & Hardware',
    'Staff Salary',
    'Office Rent & Utilities',
    'Field Maintenance',
    'Marketing',
    'Other',
  ];
}

class ExpenseRepository {
  ExpenseRepository(this.db, {BillingClock? clock})
      : clock = clock ?? BillingClock();

  final AppDatabase db;
  final BillingClock clock;

  Stream<List<Expense>> watchExpenses(String organizationId) {
    return (db.select(db.expenses)
          ..where((t) =>
              t.organizationId.equals(organizationId) & t.deletedAt.isNull())
          ..orderBy([(t) => OrderingTerm.desc(t.expenseDate)]))
        .watch();
  }

  Future<Expense> addExpense({
    required String organizationId,
    required String category,
    required String title,
    required int amountPaisa,
    required PaymentMethod paymentMethod,
    DateTime? expenseDate,
    String vendor = '',
    String notes = '',
    String? attachmentPath,
    required String actorId,
    required RbacGuard rbac,
  }) async {
    rbac.requirePermission(
      AppPermissions.expensesWrite,
      actionDescription: 'record expense',
    );
    final titleErr = Validators.requiredText(title, fieldName: 'Expense title');
    if (titleErr != null) throw ValidationException(titleErr);
    if (amountPaisa <= 0) {
      throw const ValidationException('Expense amount must be greater than ৳0.');
    }

    return db.transaction(() async {
      final id = IdGenerator.uuid();
      final dateUtc = (expenseDate ?? clock.nowUtc()).toUtc();
      await db.into(db.expenses).insert(
            ExpensesCompanion.insert(
              id: id,
              organizationId: organizationId,
              category: category.trim().isEmpty ? 'Other' : category.trim(),
              title: title.trim(),
              amountPaisa: amountPaisa,
              expenseDate: Value(dateUtc),
              paymentMethod: Value(paymentMethod.code),
              vendor: Value(vendor.trim()),
              notes: Value(notes.trim()),
              attachmentPath: Value(attachmentPath),
              recordedBy: actorId,
              syncStatus: const Value('pending'),
            ),
          );

      await db.writeAuditLog(
        organizationId: organizationId,
        actorId: actorId,
        actorRole: rbac.role.code,
        action: 'expense.created',
        entityType: 'expense',
        entityId: id,
        afterData: {
          'category': category,
          'title': title.trim(),
          'amount_paisa': amountPaisa,
        },
      );

      await db.enqueueSync(
        organizationId: organizationId,
        entityType: 'expense',
        entityId: id,
        operation: 'insert',
        idempotencyKey: 'exp_ins:$id',
        payload: {
          'id': id,
          'organization_id': organizationId,
          'category': category,
          'title': title.trim(),
          'amount_paisa': amountPaisa,
          'expense_date': dateUtc.toIso8601String(),
          'payment_method': paymentMethod.code,
          'vendor': vendor.trim(),
          'notes': notes.trim(),
          'recorded_by': actorId,
          'version': 1,
        },
      );

      return (db.select(db.expenses)..where((t) => t.id.equals(id))).getSingle();
    });
  }

  Future<void> softDeleteExpense({
    required String organizationId,
    required String expenseId,
    required String actorId,
    required RbacGuard rbac,
  }) async {
    rbac.requirePermission(
      AppPermissions.expensesWrite,
      actionDescription: 'delete expense',
    );
    await db.transaction(() async {
      final now = clock.nowUtc();
      await (db.update(db.expenses)
            ..where((t) =>
                t.id.equals(expenseId) & t.organizationId.equals(organizationId)))
          .write(
        ExpensesCompanion(
          deletedAt: Value(now),
          syncStatus: const Value('pending'),
          updatedAt: Value(now),
        ),
      );
      await db.writeAuditLog(
        organizationId: organizationId,
        actorId: actorId,
        actorRole: rbac.role.code,
        action: 'expense.deleted',
        entityType: 'expense',
        entityId: expenseId,
      );
    });
  }
}
