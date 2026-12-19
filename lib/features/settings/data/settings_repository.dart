// Copyright (c) 2026 Mostakim. All Rights Reserved.
// Proprietary and confidential.

import 'dart:convert';

import 'package:billmaster_pro/core/database/app_database.dart';
import 'package:billmaster_pro/core/errors/app_exception.dart';
import 'package:billmaster_pro/core/security/rbac.dart';
import 'package:billmaster_pro/core/utils/billing_clock.dart';
import 'package:billmaster_pro/core/utils/id_generator.dart';
import 'package:drift/drift.dart';

class SettingsRepository {
  SettingsRepository(this.db, {BillingClock? clock})
      : clock = clock ?? BillingClock();

  final AppDatabase db;
  final BillingClock clock;

  Future<Organization> updateOrganizationSettings({
    required String organizationId,
    required String name,
    String? phone,
    String? email,
    String? address,
    required String customerIdPrefix,
    required String invoiceIdPrefix,
    required String receiptIdPrefix,
    required int defaultBillingDay,
    required int defaultGraceDays,
    required String timezone,
    required String actorId,
    required RbacGuard rbac,
  }) async {
    rbac.requirePermission(
      AppPermissions.settingsManage,
      actionDescription: 'update organization settings (Owner only)',
    );
    if (name.trim().length < 2) {
      throw const ValidationException('Organization name must be at least 2 characters.');
    }
    if (defaultBillingDay < 1 || defaultBillingDay > 31) {
      throw const ValidationException('Default billing day must be 1–31.');
    }
    if (defaultGraceDays < 0 || defaultGraceDays > 90) {
      throw const ValidationException('Grace days must be 0–90.');
    }

    return db.transaction(() async {
      await (db.update(db.organizations)
            ..where((t) => t.id.equals(organizationId)))
          .write(
        OrganizationsCompanion(
          name: Value(name.trim()),
          phone: Value(phone?.trim()),
          email: Value(email?.trim()),
          address: Value(address?.trim()),
          customerIdPrefix: Value(customerIdPrefix.trim().toUpperCase()),
          invoiceIdPrefix: Value(invoiceIdPrefix.trim().toUpperCase()),
          receiptIdPrefix: Value(receiptIdPrefix.trim().toUpperCase()),
          defaultBillingDay: Value(defaultBillingDay),
          defaultGraceDays: Value(defaultGraceDays),
          timezone: Value(timezone.trim().isEmpty ? 'Asia/Dhaka' : timezone.trim()),
          updatedAt: Value(clock.nowUtc()),
        ),
      );

      await db.writeAuditLog(
        organizationId: organizationId,
        actorId: actorId,
        actorRole: rbac.role.code,
        action: 'settings.organization_updated',
        entityType: 'organization',
        entityId: organizationId,
        afterData: {
          'name': name.trim(),
          'default_billing_day': defaultBillingDay,
          'default_grace_days': defaultGraceDays,
          'timezone': timezone,
        },
      );

      return (db.select(db.organizations)
            ..where((t) => t.id.equals(organizationId)))
          .getSingle();
    });
  }

  Future<void> savePreference({
    required String organizationId,
    required String key,
    required Map<String, dynamic> value,
    String? actorId,
  }) async {
    final existing = await (db.select(db.appSettings)
          ..where((t) =>
              t.organizationId.equals(organizationId) &
              t.settingKey.equals(key)))
        .getSingleOrNull();
    if (existing == null) {
      await db.into(db.appSettings).insert(
            AppSettingsCompanion.insert(
              id: IdGenerator.uuid(),
              organizationId: organizationId,
              settingKey: key,
              settingValueJson: Value(jsonEncode(value)),
              updatedBy: Value(actorId),
            ),
          );
    } else {
      await (db.update(db.appSettings)..where((t) => t.id.equals(existing.id)))
          .write(
        AppSettingsCompanion(
          settingValueJson: Value(jsonEncode(value)),
          updatedBy: Value(actorId),
          updatedAt: Value(clock.nowUtc()),
        ),
      );
    }
  }

  Future<Map<String, dynamic>?> getPreference({
    required String organizationId,
    required String key,
  }) async {
    final row = await (db.select(db.appSettings)
          ..where((t) =>
              t.organizationId.equals(organizationId) &
              t.settingKey.equals(key)))
        .getSingleOrNull();
    if (row == null) return null;
    return jsonDecode(row.settingValueJson) as Map<String, dynamic>;
  }
}
