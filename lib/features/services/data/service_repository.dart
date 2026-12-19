// Copyright (c) 2026 Mostakim. All Rights Reserved.
// Proprietary and confidential.

import 'package:billmaster_pro/core/database/app_database.dart';
import 'package:billmaster_pro/core/errors/app_exception.dart';
import 'package:billmaster_pro/core/security/rbac.dart';
import 'package:billmaster_pro/core/utils/billing_clock.dart';
import 'package:billmaster_pro/core/utils/id_generator.dart';
import 'package:billmaster_pro/core/utils/validators.dart';
import 'package:drift/drift.dart';

class ServiceRepository {
  ServiceRepository(this.db, {BillingClock? clock})
      : clock = clock ?? BillingClock();

  final AppDatabase db;
  final BillingClock clock;

  Stream<List<Service>> watchServices(String organizationId) {
    return (db.select(db.services)
          ..where((t) =>
              t.organizationId.equals(organizationId) & t.deletedAt.isNull())
          ..orderBy([(t) => OrderingTerm.asc(t.serviceCode)]))
        .watch();
  }

  Future<Service> createService({
    required String organizationId,
    required String name,
    required int monthlyPricePaisa,
    required int billingDay,
    String billingCycle = 'monthly',
    String description = '',
    bool isActive = true,
    required String actorId,
    required RbacGuard rbac,
  }) async {
    rbac.requirePermission(
      AppPermissions.servicesWrite,
      actionDescription: 'create service',
    );
    final nameErr = Validators.requiredText(name, fieldName: 'Service name');
    if (nameErr != null) throw ValidationException(nameErr);
    if (monthlyPricePaisa < 0) {
      throw const ValidationException('Monthly price cannot be negative.');
    }
    if (billingDay < 1 || billingDay > 31) {
      throw const ValidationException('Billing day must be between 1 and 31.');
    }

    return db.transaction(() async {
      final existing = await (db.select(db.services)
            ..where((t) => t.organizationId.equals(organizationId)))
          .get();
      final existingCodes = existing.map((s) => s.serviceCode).toSet();
      var seq = existing.length + 1;
      var code = IdGenerator.serviceCode(seq);
      while (existingCodes.contains(code)) {
        seq++;
        code = IdGenerator.serviceCode(seq);
      }

      final id = IdGenerator.uuid();
      await db.into(db.services).insert(
            ServicesCompanion.insert(
              id: id,
              organizationId: organizationId,
              serviceCode: code,
              name: name.trim(),
              monthlyPricePaisa: monthlyPricePaisa,
              billingDay: Value(billingDay),
              billingCycle: Value(billingCycle),
              description: Value(description.trim()),
              isActive: Value(isActive),
              syncStatus: const Value('pending'),
            ),
          );

      await db.writeAuditLog(
        organizationId: organizationId,
        actorId: actorId,
        actorRole: rbac.role.code,
        action: 'service.created',
        entityType: 'service',
        entityId: id,
        afterData: {
          'service_code': code,
          'name': name.trim(),
          'monthly_price_paisa': monthlyPricePaisa,
        },
      );

      await db.enqueueSync(
        organizationId: organizationId,
        entityType: 'service',
        entityId: id,
        operation: 'insert',
        idempotencyKey: 'srv_ins:$id',
        payload: {
          'id': id,
          'organization_id': organizationId,
          'service_code': code,
          'name': name.trim(),
          'monthly_price_paisa': monthlyPricePaisa,
          'billing_day': billingDay,
          'billing_cycle': billingCycle,
          'description': description.trim(),
          'is_active': isActive,
          'version': 1,
        },
      );

      return (db.select(db.services)..where((t) => t.id.equals(id))).getSingle();
    });
  }

  Future<Service> updateService({
    required String organizationId,
    required String serviceId,
    required String name,
    required int monthlyPricePaisa,
    required int billingDay,
    required String billingCycle,
    required String description,
    required bool isActive,
    required String actorId,
    required RbacGuard rbac,
  }) async {
    rbac.requirePermission(
      AppPermissions.servicesWrite,
      actionDescription: 'update service',
    );
    if (monthlyPricePaisa < 0) {
      throw const ValidationException('Monthly price cannot be negative.');
    }

    return db.transaction(() async {
      final existing = await (db.select(db.services)
            ..where((t) =>
                t.id.equals(serviceId) & t.organizationId.equals(organizationId)))
          .getSingleOrNull();
      if (existing == null) throw NotFoundException('Service not found.');

      final nextVer = existing.version + 1;
      await (db.update(db.services)..where((t) => t.id.equals(serviceId))).write(
        ServicesCompanion(
          name: Value(name.trim()),
          monthlyPricePaisa: Value(monthlyPricePaisa),
          billingDay: Value(billingDay),
          billingCycle: Value(billingCycle),
          description: Value(description.trim()),
          isActive: Value(isActive),
          version: Value(nextVer),
          syncStatus: const Value('pending'),
          updatedAt: Value(clock.nowUtc()),
        ),
      );

      await db.writeAuditLog(
        organizationId: organizationId,
        actorId: actorId,
        actorRole: rbac.role.code,
        action: 'service.updated',
        entityType: 'service',
        entityId: serviceId,
        afterData: {
          'name': name.trim(),
          'monthly_price_paisa': monthlyPricePaisa,
          'is_active': isActive,
        },
      );

      await db.enqueueSync(
        organizationId: organizationId,
        entityType: 'service',
        entityId: serviceId,
        operation: 'update',
        idempotencyKey: 'srv_upd:$serviceId:$nextVer',
        payload: {
          'id': serviceId,
          'organization_id': organizationId,
          'service_code': existing.serviceCode,
          'name': name.trim(),
          'monthly_price_paisa': monthlyPricePaisa,
          'billing_day': billingDay,
          'billing_cycle': billingCycle,
          'description': description.trim(),
          'is_active': isActive,
          'version': nextVer,
        },
      );

      return (db.select(db.services)..where((t) => t.id.equals(serviceId)))
          .getSingle();
    });
  }
}
