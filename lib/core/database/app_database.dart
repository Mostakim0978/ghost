// Copyright (c) 2026 Mostakim. All Rights Reserved.
// Proprietary and confidential.

import 'dart:convert';
import 'dart:io';

import 'package:billmaster_pro/core/database/tables.dart';
import 'package:billmaster_pro/core/security/rbac.dart';
import 'package:billmaster_pro/core/utils/id_generator.dart';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

part 'app_database.g.dart';

@DriftDatabase(
  tables: [
    Organizations,
    Profiles,
    Roles,
    Permissions,
    RolePermissions,
    OrganizationMembers,
    Customers,
    Services,
    CustomerServices,
    BillingPeriods,
    Invoices,
    InvoiceItems,
    Payments,
    PaymentAllocations,
    Receipts,
    Expenses,
    Adjustments,
    AuditLogs,
    Notifications,
    Devices,
    SyncQueue,
    BackupLogs,
    AppSettings,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor]) : super(executor ?? _openDefaultConnection());

  factory AppDatabase.inMemory() => AppDatabase(NativeDatabase.memory());

  factory AppDatabase.forFile(File file) => AppDatabase(NativeDatabase(file));

  @override
  int get schemaVersion => 2;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (Migrator m) async {
          await m.createAll();
          await _createPerformanceIndexes();
          await _seedSystemRbac();
        },
        onUpgrade: (Migrator m, int from, int to) async {
          if (from < 2) {
            // v1 -> v2 migration: ensure performance indexes & system RBAC permissions exist
            await _createPerformanceIndexes();
            await _seedSystemRbac();
          }
        },
        beforeOpen: (OpeningDetails details) async {
          await customStatement('PRAGMA foreign_keys = ON');
          // WAL mode provides crash-safe atomic durability on mobile devices
          if (!details.wasCreated) {
            await customStatement('PRAGMA busy_timeout = 5000');
          }
          try {
            await customStatement('PRAGMA journal_mode = WAL');
          } catch (_) {
            // In-memory SQLite ignores WAL mode; safe to continue.
          }
        },
      );

  Future<void> _createPerformanceIndexes() async {
    const indexStatements = [
      'CREATE INDEX IF NOT EXISTS idx_customers_org_status ON customers (organization_id, account_status)',
      'CREATE INDEX IF NOT EXISTS idx_customers_org_phone ON customers (organization_id, phone)',
      'CREATE INDEX IF NOT EXISTS idx_customers_org_serial ON customers (organization_id, serial_number)',
      'CREATE INDEX IF NOT EXISTS idx_services_org_active ON services (organization_id, is_active)',
      'CREATE INDEX IF NOT EXISTS idx_customer_services_org_cust ON customer_services (organization_id, customer_id, status)',
      'CREATE INDEX IF NOT EXISTS idx_invoices_org_status_due ON invoices (organization_id, status, due_date)',
      'CREATE INDEX IF NOT EXISTS idx_invoices_org_customer ON invoices (organization_id, customer_id, issue_date)',
      'CREATE INDEX IF NOT EXISTS idx_payments_org_date ON payments (organization_id, payment_date)',
      'CREATE INDEX IF NOT EXISTS idx_payments_org_staff ON payments (organization_id, received_by, payment_date)',
      'CREATE INDEX IF NOT EXISTS idx_payments_invoice ON payments (invoice_id)',
      'CREATE INDEX IF NOT EXISTS idx_allocations_invoice ON payment_allocations (invoice_id)',
      'CREATE INDEX IF NOT EXISTS idx_expenses_org_date ON expenses (organization_id, expense_date)',
      'CREATE INDEX IF NOT EXISTS idx_audit_logs_org_time ON audit_logs (organization_id, created_at)',
      'CREATE INDEX IF NOT EXISTS idx_sync_queue_org_status ON sync_queue (organization_id, status, next_retry_at)',
    ];
    for (final stmt in indexStatements) {
      await customStatement(stmt);
    }
  }

  /// Seeds canonical system roles & permissions idempotently into local SQLite.
  Future<void> _seedSystemRbac() async {
    final permIds = <String, String>{};
    for (final code in AppPermissions.all) {
      final existing = await (select(permissions)
            ..where((t) => t.code.equals(code)))
          .getSingleOrNull();
      if (existing != null) {
        permIds[code] = existing.id;
      } else {
        final id = IdGenerator.uuid();
        permIds[code] = id;
        await into(permissions).insert(
          PermissionsCompanion.insert(
            id: id,
            code: code,
            module: code.split('.').first,
            description: 'Permission for $code',
          ),
          mode: InsertMode.insertOrIgnore,
        );
      }
    }

    for (final role in AppRole.values) {
      final existingRole = await (select(roles)
            ..where((t) => t.organizationId.isNull() & t.code.equals(role.code)))
          .getSingleOrNull();
      final roleId = existingRole?.id ?? IdGenerator.uuid();
      if (existingRole == null) {
        await into(roles).insert(
          RolesCompanion.insert(
            id: roleId,
            code: role.code,
            name: role.label,
            description: Value('System ${role.label} role'),
            isSystem: const Value(true),
          ),
          mode: InsertMode.insertOrIgnore,
        );
      }

      final grantedSet = AppPermissions.defaultRoleMatrix[role] ?? const {};
      for (final permCode in grantedSet) {
        final permId = permIds[permCode];
        if (permId == null) continue;
        await into(rolePermissions).insert(
          RolePermissionsCompanion.insert(
            id: IdGenerator.uuid(),
            roleId: roleId,
            permissionId: permId,
            granted: const Value(true),
          ),
          mode: InsertMode.insertOrIgnore,
        );
      }
    }
  }

  /// Appends an immutable audit log record inside the caller's transaction.
  Future<void> writeAuditLog({
    required String organizationId,
    required String? actorId,
    required String? actorRole,
    required String action,
    required String entityType,
    required String entityId,
    Map<String, dynamic>? beforeData,
    Map<String, dynamic>? afterData,
    Map<String, dynamic>? metadata,
  }) async {
    await into(auditLogs).insert(
      AuditLogsCompanion.insert(
        id: IdGenerator.uuid(),
        organizationId: organizationId,
        actorId: Value(actorId),
        actorRole: Value(actorRole),
        action: action,
        entityType: entityType,
        entityId: entityId,
        beforeDataJson: Value(beforeData == null ? null : jsonEncode(beforeData)),
        afterDataJson: Value(afterData == null ? null : jsonEncode(afterData)),
        metadataJson: Value(jsonEncode(metadata ?? const {})),
      ),
    );
  }

  /// Enqueues an idempotent sync outbox operation atomically with the local write.
  Future<void> enqueueSync({
    required String organizationId,
    required String entityType,
    required String entityId,
    required String operation,
    required String idempotencyKey,
    required Map<String, dynamic> payload,
    String? deviceId,
  }) async {
    await into(syncQueue).insert(
      SyncQueueCompanion.insert(
        id: IdGenerator.uuid(),
        organizationId: organizationId,
        deviceId: Value(deviceId),
        entityType: entityType,
        entityId: entityId,
        operation: operation,
        idempotencyKey: idempotencyKey,
        payloadJson: jsonEncode(payload),
        status: const Value('pending'),
      ),
      mode: InsertMode.insertOrIgnore,
    );
  }
}

LazyDatabase _openDefaultConnection() {
  return LazyDatabase(() async {
    final dbFolder = await getApplicationDocumentsDirectory();
    final ghostFile = File(p.join(dbFolder.path, 'ghost.sqlite'));
    final legacyFile = File(p.join(dbFolder.path, 'billmaster_pro.sqlite'));
    // Preserve existing local database on upgraded devices without resetting data.
    final targetFile =
        (!ghostFile.existsSync() && legacyFile.existsSync()) ? legacyFile : ghostFile;
    return NativeDatabase.createInBackground(targetFile);
  });
}
