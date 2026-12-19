// Copyright (c) 2026 Mostakim. All Rights Reserved.
// Proprietary and confidential.

import 'package:billmaster_pro/core/database/app_database.dart';
import 'package:billmaster_pro/core/errors/app_exception.dart';
import 'package:billmaster_pro/core/security/rbac.dart';
import 'package:billmaster_pro/core/utils/billing_clock.dart';
import 'package:billmaster_pro/core/utils/id_generator.dart';
import 'package:billmaster_pro/core/utils/validators.dart';
import 'package:drift/drift.dart';

class CustomerSubscriptionDetail {
  const CustomerSubscriptionDetail({
    required this.subscription,
    required this.service,
  });

  final CustomerService subscription;
  final Service service;

  int get effectivePricePaisa =>
      subscription.customPricePaisa ?? service.monthlyPricePaisa;

  int get effectiveBillingDay =>
      subscription.billingDayOverride ?? service.billingDay;
}

class CustomerHistoryBundle {
  const CustomerHistoryBundle({
    required this.customer,
    required this.subscriptions,
    required this.invoices,
    required this.payments,
    required this.adjustments,
  });

  final Customer customer;
  final List<CustomerSubscriptionDetail> subscriptions;
  final List<Invoice> invoices;
  final List<Payment> payments;
  final List<Adjustment> adjustments;

  int get totalBilledPaisa => invoices
      .where((i) => i.status != 'CANCELLED')
      .fold<int>(0, (s, i) => s + i.totalPaisa);

  int get totalPaidPaisa =>
      payments.fold<int>(0, (s, p) => s + p.amountPaisa);

  int get currentOutstandingPaisa => invoices
      .where((i) => i.status != 'CANCELLED')
      .fold<int>(0, (s, i) => s + i.remainingPaisa);
}

class CustomerRepository {
  CustomerRepository(this.db, {BillingClock? clock})
      : clock = clock ?? BillingClock();

  final AppDatabase db;
  final BillingClock clock;

  Stream<List<Customer>> watchCustomers(String organizationId) {
    return (db.select(db.customers)
          ..where((t) =>
              t.organizationId.equals(organizationId) & t.deletedAt.isNull())
          ..orderBy([(t) => OrderingTerm.asc(t.customerCode)]))
        .watch();
  }

  Future<Customer> createCustomer({
    required String organizationId,
    required String fullName,
    required String phone,
    String? alternatePhone,
    String? serialNumber,
    String address = '',
    String area = '',
    String notes = '',
    DateTime? registrationDate,
    List<({String serviceId, int? customPricePaisa, int? billingDayOverride})>
        initialServices = const [],
    required String actorId,
    required RbacGuard rbac,
  }) async {
    rbac.requirePermission(
      AppPermissions.customersWrite,
      actionDescription: 'add customer',
    );
    final nameErr = Validators.requiredText(fullName, fieldName: 'Full name');
    if (nameErr != null) throw ValidationException(nameErr);
    final phoneErr = Validators.phone(phone);
    if (phoneErr != null) throw ValidationException(phoneErr);

    return db.transaction(() async {
      final org = await (db.select(db.organizations)
            ..where((t) => t.id.equals(organizationId)))
          .getSingle();

      final existingAll = await (db.select(db.customers)
            ..where((t) => t.organizationId.equals(organizationId)))
          .get();

      final existingCodes = existingAll.map((c) => c.customerCode).toSet();
      final existingSerials = existingAll.map((c) => c.serialNumber).toSet();

      var seq = existingAll.length + 1;
      var code = IdGenerator.customerCode(seq, prefix: org.customerIdPrefix);
      while (existingCodes.contains(code)) {
        seq++;
        code = IdGenerator.customerCode(seq, prefix: org.customerIdPrefix);
      }

      var sn = (serialNumber ?? '').trim();
      if (sn.isEmpty) {
        var snSeq = existingAll.length + 1;
        sn = IdGenerator.serialNumber(snSeq);
        while (existingSerials.contains(sn)) {
          snSeq++;
          sn = IdGenerator.serialNumber(snSeq);
        }
      } else if (existingSerials.contains(sn)) {
        throw ValidationException('Serial number "$sn" is already assigned.');
      }

      final customerId = IdGenerator.uuid();
      final now = clock.nowUtc();

      await db.into(db.customers).insert(
            CustomersCompanion.insert(
              id: customerId,
              organizationId: organizationId,
              customerCode: code,
              serialNumber: sn,
              fullName: fullName.trim(),
              phone: phone.trim(),
              alternatePhone: Value(
                (alternatePhone ?? '').trim().isEmpty
                    ? null
                    : alternatePhone!.trim(),
              ),
              address: Value(address.trim()),
              area: Value(area.trim()),
              notes: Value(notes.trim()),
              accountStatus: const Value('active'),
              registrationDate: Value((registrationDate ?? now).toUtc()),
              createdBy: Value(actorId),
              syncStatus: const Value('pending'),
            ),
          );

      for (final svc in initialServices) {
        final subId = IdGenerator.uuid();
        await db.into(db.customerServices).insert(
              CustomerServicesCompanion.insert(
                id: subId,
                organizationId: organizationId,
                customerId: customerId,
                serviceId: svc.serviceId,
                customPricePaisa: Value(svc.customPricePaisa),
                billingDayOverride: Value(svc.billingDayOverride),
                status: const Value('active'),
                syncStatus: const Value('pending'),
              ),
            );
      }

      await db.writeAuditLog(
        organizationId: organizationId,
        actorId: actorId,
        actorRole: rbac.role.code,
        action: 'customer.created',
        entityType: 'customer',
        entityId: customerId,
        afterData: {
          'customer_code': code,
          'serial_number': sn,
          'full_name': fullName.trim(),
          'phone': phone.trim(),
        },
      );

      await db.enqueueSync(
        organizationId: organizationId,
        entityType: 'customer',
        entityId: customerId,
        operation: 'insert',
        idempotencyKey: 'cust_ins:$customerId',
        payload: {
          'id': customerId,
          'organization_id': organizationId,
          'customer_code': code,
          'serial_number': sn,
          'full_name': fullName.trim(),
          'phone': phone.trim(),
          'alternate_phone': alternatePhone?.trim(),
          'address': address.trim(),
          'area': area.trim(),
          'notes': notes.trim(),
          'account_status': 'active',
          'version': 1,
        },
      );

      return (db.select(db.customers)..where((t) => t.id.equals(customerId)))
          .getSingle();
    });
  }

  Future<Customer> updateCustomer({
    required String organizationId,
    required String customerId,
    required String fullName,
    required String phone,
    String? alternatePhone,
    required String serialNumber,
    required String address,
    required String area,
    required String notes,
    required String accountStatus,
    required String actorId,
    required RbacGuard rbac,
  }) async {
    rbac.requirePermission(
      AppPermissions.customersWrite,
      actionDescription: 'edit customer',
    );
    final nameErr = Validators.requiredText(fullName, fieldName: 'Full name');
    if (nameErr != null) throw ValidationException(nameErr);
    final phoneErr = Validators.phone(phone);
    if (phoneErr != null) throw ValidationException(phoneErr);

    return db.transaction(() async {
      final existing = await (db.select(db.customers)
            ..where((t) =>
                t.id.equals(customerId) & t.organizationId.equals(organizationId)))
          .getSingleOrNull();
      if (existing == null) throw NotFoundException('Customer not found.');

      final snTrim = serialNumber.trim();
      if (snTrim.isEmpty) {
        throw const ValidationException('Serial number is required.');
      }
      final duplicateSn = await (db.select(db.customers)
            ..where((t) =>
                t.organizationId.equals(organizationId) &
                t.serialNumber.equals(snTrim) &
                t.id.equals(customerId).not()))
          .getSingleOrNull();
      if (duplicateSn != null) {
        throw ValidationException('Serial number "$snTrim" is already used.');
      }

      final nextVersion = existing.version + 1;
      final now = clock.nowUtc();

      await (db.update(db.customers)..where((t) => t.id.equals(customerId))).write(
        CustomersCompanion(
          fullName: Value(fullName.trim()),
          phone: Value(phone.trim()),
          alternatePhone: Value(
            (alternatePhone ?? '').trim().isEmpty ? null : alternatePhone!.trim(),
          ),
          serialNumber: Value(snTrim),
          address: Value(address.trim()),
          area: Value(area.trim()),
          notes: Value(notes.trim()),
          accountStatus: Value(accountStatus),
          version: Value(nextVersion),
          syncStatus: const Value('pending'),
          updatedAt: Value(now),
        ),
      );

      await db.writeAuditLog(
        organizationId: organizationId,
        actorId: actorId,
        actorRole: rbac.role.code,
        action: 'customer.updated',
        entityType: 'customer',
        entityId: customerId,
        beforeData: {'full_name': existing.fullName, 'status': existing.accountStatus},
        afterData: {'full_name': fullName.trim(), 'status': accountStatus},
      );

      await db.enqueueSync(
        organizationId: organizationId,
        entityType: 'customer',
        entityId: customerId,
        operation: 'update',
        idempotencyKey: 'cust_upd:$customerId:$nextVersion',
        payload: {
          'id': customerId,
          'organization_id': organizationId,
          'customer_code': existing.customerCode,
          'serial_number': snTrim,
          'full_name': fullName.trim(),
          'phone': phone.trim(),
          'alternate_phone': alternatePhone?.trim(),
          'address': address.trim(),
          'area': area.trim(),
          'notes': notes.trim(),
          'account_status': accountStatus,
          'version': nextVersion,
        },
      );

      return (db.select(db.customers)..where((t) => t.id.equals(customerId)))
          .getSingle();
    });
  }

  Future<void> archiveCustomer({
    required String organizationId,
    required String customerId,
    required String actorId,
    required RbacGuard rbac,
  }) async {
    rbac.requirePermission(
      AppPermissions.customersWrite,
      actionDescription: 'archive customer',
    );
    await db.transaction(() async {
      final c = await (db.select(db.customers)
            ..where((t) =>
                t.id.equals(customerId) & t.organizationId.equals(organizationId)))
          .getSingleOrNull();
      if (c == null) throw NotFoundException('Customer not found.');

      await (db.update(db.customers)..where((t) => t.id.equals(customerId))).write(
        CustomersCompanion(
          accountStatus: const Value('archived'),
          version: Value(c.version + 1),
          syncStatus: const Value('pending'),
          updatedAt: Value(clock.nowUtc()),
        ),
      );

      await db.writeAuditLog(
        organizationId: organizationId,
        actorId: actorId,
        actorRole: rbac.role.code,
        action: 'customer.archived',
        entityType: 'customer',
        entityId: customerId,
      );
    });
  }

  Future<void> restoreCustomer({
    required String organizationId,
    required String customerId,
    required String actorId,
    required RbacGuard rbac,
  }) async {
    rbac.requirePermission(
      AppPermissions.customersWrite,
      actionDescription: 'restore customer',
    );
    await db.transaction(() async {
      final c = await (db.select(db.customers)
            ..where((t) =>
                t.id.equals(customerId) & t.organizationId.equals(organizationId)))
          .getSingleOrNull();
      if (c == null) throw NotFoundException('Customer not found.');

      await (db.update(db.customers)..where((t) => t.id.equals(customerId))).write(
        CustomersCompanion(
          accountStatus: const Value('active'),
          version: Value(c.version + 1),
          syncStatus: const Value('pending'),
          updatedAt: Value(clock.nowUtc()),
        ),
      );

      await db.writeAuditLog(
        organizationId: organizationId,
        actorId: actorId,
        actorRole: rbac.role.code,
        action: 'customer.restored',
        entityType: 'customer',
        entityId: customerId,
      );
    });
  }

  /// Owner-only permanent deletion; blocked if financial invoices/payments exist.
  Future<void> permanentlyDeleteCustomer({
    required String organizationId,
    required String customerId,
    required String actorId,
    required RbacGuard rbac,
  }) async {
    rbac.requirePermission(
      AppPermissions.customersDelete,
      actionDescription: 'permanently delete customer (Owner only)',
    );
    await db.transaction(() async {
      final invs = await (db.select(db.invoices)
            ..where((t) =>
                t.organizationId.equals(organizationId) &
                t.customerId.equals(customerId)))
          .get();
      if (invs.isNotEmpty) {
        throw const FinancialIntegrityException(
          'Cannot permanently delete a customer with invoice history. Archive instead.',
        );
      }
      await (db.delete(db.customerServices)
            ..where((t) => t.customerId.equals(customerId)))
          .go();
      await (db.delete(db.customers)
            ..where((t) =>
                t.id.equals(customerId) & t.organizationId.equals(organizationId)))
          .go();

      await db.writeAuditLog(
        organizationId: organizationId,
        actorId: actorId,
        actorRole: rbac.role.code,
        action: 'customer.deleted_permanently',
        entityType: 'customer',
        entityId: customerId,
      );
    });
  }

  Future<CustomerService> assignServiceToCustomer({
    required String organizationId,
    required String customerId,
    required String serviceId,
    int? customPricePaisa,
    int? billingDayOverride,
    String notes = '',
    required String actorId,
    required RbacGuard rbac,
  }) async {
    rbac.requirePermission(
      AppPermissions.customersWrite,
      actionDescription: 'assign service to customer',
    );
    if (customPricePaisa != null && customPricePaisa < 0) {
      throw const ValidationException('Custom price cannot be negative.');
    }
    if (billingDayOverride != null &&
        (billingDayOverride < 1 || billingDayOverride > 31)) {
      throw const ValidationException('Billing day must be between 1 and 31.');
    }

    return db.transaction(() async {
      final id = IdGenerator.uuid();
      await db.into(db.customerServices).insert(
            CustomerServicesCompanion.insert(
              id: id,
              organizationId: organizationId,
              customerId: customerId,
              serviceId: serviceId,
              customPricePaisa: Value(customPricePaisa),
              billingDayOverride: Value(billingDayOverride),
              status: const Value('active'),
              notes: Value(notes.trim()),
              syncStatus: const Value('pending'),
            ),
          );

      await db.writeAuditLog(
        organizationId: organizationId,
        actorId: actorId,
        actorRole: rbac.role.code,
        action: 'customer_service.assigned',
        entityType: 'customer_service',
        entityId: id,
        afterData: {
          'customer_id': customerId,
          'service_id': serviceId,
          'custom_price_paisa': customPricePaisa,
        },
      );

      await db.enqueueSync(
        organizationId: organizationId,
        entityType: 'customer_service',
        entityId: id,
        operation: 'insert',
        idempotencyKey: 'cs_ins:$id',
        payload: {
          'id': id,
          'organization_id': organizationId,
          'customer_id': customerId,
          'service_id': serviceId,
          'custom_price_paisa': customPricePaisa,
          'billing_day_override': billingDayOverride,
          'status': 'active',
        },
      );

      return (db.select(db.customerServices)..where((t) => t.id.equals(id)))
          .getSingle();
    });
  }

  Future<void> updateSubscriptionStatus({
    required String organizationId,
    required String subscriptionId,
    required String status, // active | suspended | cancelled
    required String actorId,
    required RbacGuard rbac,
  }) async {
    rbac.requirePermission(
      AppPermissions.customersWrite,
      actionDescription: 'update service subscription status',
    );
    final now = clock.nowUtc();
    await db.transaction(() async {
      await (db.update(db.customerServices)
            ..where((t) =>
                t.id.equals(subscriptionId) &
                t.organizationId.equals(organizationId)))
          .write(
        CustomerServicesCompanion(
          status: Value(status),
          suspendedAt: Value(status == 'suspended' ? now : null),
          cancelledAt: Value(status == 'cancelled' ? now : null),
          syncStatus: const Value('pending'),
          updatedAt: Value(now),
        ),
      );

      await db.writeAuditLog(
        organizationId: organizationId,
        actorId: actorId,
        actorRole: rbac.role.code,
        action: 'customer_service.status_$status',
        entityType: 'customer_service',
        entityId: subscriptionId,
      );
    });
  }

  Future<CustomerHistoryBundle> getCustomerHistory({
    required String organizationId,
    required String customerId,
  }) async {
    final customer = await (db.select(db.customers)
          ..where((t) =>
              t.id.equals(customerId) & t.organizationId.equals(organizationId)))
        .getSingle();

    final subs = await (db.select(db.customerServices)
          ..where((t) =>
              t.organizationId.equals(organizationId) &
              t.customerId.equals(customerId) &
              t.deletedAt.isNull()))
        .get();
    final svcs = await (db.select(db.services)
          ..where((t) => t.organizationId.equals(organizationId)))
        .get();
    final svcMap = {for (final s in svcs) s.id: s};

    final subDetails = subs
        .where((s) => svcMap.containsKey(s.serviceId))
        .map((s) => CustomerSubscriptionDetail(
              subscription: s,
              service: svcMap[s.serviceId]!,
            ))
        .toList();

    final invoices = await (db.select(db.invoices)
          ..where((t) =>
              t.organizationId.equals(organizationId) &
              t.customerId.equals(customerId))
          ..orderBy([(t) => OrderingTerm.desc(t.issueDate)]))
        .get();

    final payments = await (db.select(db.payments)
          ..where((t) =>
              t.organizationId.equals(organizationId) &
              t.customerId.equals(customerId))
          ..orderBy([(t) => OrderingTerm.desc(t.paymentDate)]))
        .get();

    final adjustments = await (db.select(db.adjustments)
          ..where((t) =>
              t.organizationId.equals(organizationId) &
              t.customerId.equals(customerId))
          ..orderBy([(t) => OrderingTerm.desc(t.createdAt)]))
        .get();

    return CustomerHistoryBundle(
      customer: customer,
      subscriptions: subDetails,
      invoices: invoices,
      payments: payments,
      adjustments: adjustments,
    );
  }
}
