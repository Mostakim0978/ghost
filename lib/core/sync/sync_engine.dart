// Copyright (c) 2026 Mostakim. All Rights Reserved.
// Proprietary and confidential.

import 'dart:convert';
import 'dart:math' as math;

import 'package:billmaster_pro/core/database/app_database.dart';
import 'package:billmaster_pro/core/network/connectivity_service.dart';
import 'package:billmaster_pro/core/utils/billing_clock.dart';
import 'package:drift/drift.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class SyncQueueStatus {
  SyncQueueStatus._();

  static const String pending = 'pending';
  static const String syncing = 'syncing';
  static const String synced = 'synced';
  static const String failed = 'failed';
  static const String conflict = 'conflict';
}

enum SyncPushOutcomeType {
  synced,
  duplicateAlreadyApplied,
  conflict,
  transientFailure,
}

class SyncPushOutcome {
  const SyncPushOutcome({
    required this.type,
    this.errorMessage,
    this.remoteSnapshot,
  });

  final SyncPushOutcomeType type;
  final String? errorMessage;
  final Map<String, dynamic>? remoteSnapshot;
}

class SyncRunReport {
  const SyncRunReport({
    required this.processed,
    required this.synced,
    required this.failed,
    required this.conflicts,
    required this.skippedOffline,
  });

  final int processed;
  final int synced;
  final int failed;
  final int conflicts;
  final bool skippedOffline;
}

class SyncQueueSummary {
  const SyncQueueSummary({
    required this.pendingCount,
    required this.syncedCount,
    required this.failedCount,
    required this.conflictCount,
    this.lastSyncedAt,
  });

  final int pendingCount;
  final int syncedCount;
  final int failedCount;
  final int conflictCount;
  final DateTime? lastSyncedAt;

  int get unsyncedTotal => pendingCount + failedCount + conflictCount;
}

enum ConflictResolutionChoice { keepLocal, acceptServer }

/// Pluggable cloud sync transport. Implemented by [SupabaseSyncTransport] in
/// production and mock/in-memory transports in automated concurrency tests.
abstract class CloudSyncTransport {
  Future<SyncPushOutcome> pushOperation(SyncQueueData item);
}

class SupabaseSyncTransport implements CloudSyncTransport {
  SupabaseSyncTransport(this._client);

  final SupabaseClient _client;

  @override
  Future<SyncPushOutcome> pushOperation(SyncQueueData item) async {
    try {
      final payload = jsonDecode(item.payloadJson) as Map<String, dynamic>;

      if (item.operation == 'rpc') {
        final rpcName = payload['rpc'] as String?;
        if (rpcName == null) {
          return const SyncPushOutcome(
            type: SyncPushOutcomeType.transientFailure,
            errorMessage: 'Missing rpc name in sync payload',
          );
        }
        final params = Map<String, dynamic>.from(payload)..remove('rpc');
        final res = await _client.rpc(rpcName, params: params);
        if (res is Map && res['duplicate'] == true) {
          return const SyncPushOutcome(
            type: SyncPushOutcomeType.duplicateAlreadyApplied,
          );
        }
        return const SyncPushOutcome(type: SyncPushOutcomeType.synced);
      }

      // Non-financial entities support versioned optimistic concurrency
      final tableName = _mapEntityToTable(item.entityType);
      if (tableName == null) {
        return const SyncPushOutcome(type: SyncPushOutcomeType.synced);
      }

      if (item.operation == 'update' && payload.containsKey('version')) {
        final localVersion = payload['version'] as int;
        final existing = await _client
            .from(tableName)
            .select()
            .eq('id', item.entityId)
            .maybeSingle();

        if (existing != null) {
          final remoteVersion = (existing['version'] as num?)?.toInt() ?? 1;
          if (remoteVersion >= localVersion) {
            return SyncPushOutcome(
              type: SyncPushOutcomeType.conflict,
              errorMessage:
                  'Version conflict on $tableName(${item.entityId}): remote=$remoteVersion >= local=$localVersion',
              remoteSnapshot: Map<String, dynamic>.from(existing),
            );
          }
        }
      }

      await _client.from(tableName).upsert(payload);
      return const SyncPushOutcome(type: SyncPushOutcomeType.synced);
    } on PostgrestException catch (e) {
      if (e.code == '23505') {
        return const SyncPushOutcome(
          type: SyncPushOutcomeType.duplicateAlreadyApplied,
        );
      }
      return SyncPushOutcome(
        type: SyncPushOutcomeType.transientFailure,
        errorMessage: 'Postgrest(${e.code}): ${e.message}',
      );
    } catch (e) {
      return SyncPushOutcome(
        type: SyncPushOutcomeType.transientFailure,
        errorMessage: e.toString(),
      );
    }
  }

  String? _mapEntityToTable(String entityType) {
    return switch (entityType) {
      'organization' => 'organizations',
      'customer' => 'customers',
      'service' => 'services',
      'customer_service' => 'customer_services',
      'invoice' => 'invoices',
      'expense' => 'expenses',
      'notification' => 'notifications',
      'setting' => 'app_settings',
      'backup_log' => 'backup_logs',
      _ => null,
    };
  }
}

/// Offline-first synchronization engine with:
/// - Persistent outbox (`sync_queue`) that never deletes unsynced records.
/// - Exponential backoff retry scheduling.
/// - Idempotent append-only financial operations (no naive LWW on payments/invoices).
/// - Conflict detection and explicit resolution workflow.
class SyncEngine {
  SyncEngine({
    required this.db,
    required this.connectivity,
    this.transport,
    BillingClock? clock,
    this.baseBackoffSeconds = 5,
    this.maxBackoffSeconds = 3600,
  }) : clock = clock ?? BillingClock();

  final AppDatabase db;
  final NetworkConnectivity connectivity;
  final CloudSyncTransport? transport;
  final BillingClock clock;
  final int baseBackoffSeconds;
  final int maxBackoffSeconds;

  bool _isRunning = false;

  Duration computeBackoff(int retryCount) {
    final exponent = math.min(retryCount, 10);
    final seconds = math.min(
      baseBackoffSeconds * (1 << exponent),
      maxBackoffSeconds,
    );
    return Duration(seconds: seconds);
  }

  Future<SyncRunReport> syncPending({
    required String organizationId,
    bool forceRetryNow = false,
  }) async {
    if (_isRunning) {
      return const SyncRunReport(
        processed: 0,
        synced: 0,
        failed: 0,
        conflicts: 0,
        skippedOffline: false,
      );
    }

    final online = await connectivity.isOnline;
    if (!online || transport == null) {
      return const SyncRunReport(
        processed: 0,
        synced: 0,
        failed: 0,
        conflicts: 0,
        skippedOffline: true,
      );
    }

    _isRunning = true;
    try {
      final now = clock.nowUtc();
      final candidates = await (db.select(db.syncQueue)
            ..where((t) =>
                t.organizationId.equals(organizationId) &
                t.status.isIn([
                  SyncQueueStatus.pending,
                  SyncQueueStatus.failed,
                ]))
            ..orderBy([(t) => OrderingTerm.asc(t.createdAt)]))
          .get();

      int processed = 0;
      int synced = 0;
      int failed = 0;
      int conflicts = 0;

      for (final item in candidates) {
        if (!forceRetryNow &&
            item.nextRetryAt != null &&
            item.nextRetryAt!.isAfter(now)) {
          continue;
        }

        processed++;
        await (db.update(db.syncQueue)..where((t) => t.id.equals(item.id))).write(
          SyncQueueCompanion(
            status: const Value(SyncQueueStatus.syncing),
            updatedAt: Value(now),
          ),
        );

        final outcome = await transport!.pushOperation(item);
        switch (outcome.type) {
          case SyncPushOutcomeType.synced:
          case SyncPushOutcomeType.duplicateAlreadyApplied:
            synced++;
            await _markEntitySynced(item);
            await (db.update(db.syncQueue)..where((t) => t.id.equals(item.id)))
                .write(
              SyncQueueCompanion(
                status: const Value(SyncQueueStatus.synced),
                errorMessage: const Value(null),
                nextRetryAt: const Value(null),
                updatedAt: Value(clock.nowUtc()),
              ),
            );

          case SyncPushOutcomeType.conflict:
            conflicts++;
            await _markEntityStatus(item, SyncQueueStatus.conflict);
            await (db.update(db.syncQueue)..where((t) => t.id.equals(item.id)))
                .write(
              SyncQueueCompanion(
                status: const Value(SyncQueueStatus.conflict),
                errorMessage: Value(outcome.errorMessage),
                conflictResolutionJson: Value(
                  outcome.remoteSnapshot == null
                      ? null
                      : jsonEncode({'remote': outcome.remoteSnapshot}),
                ),
                updatedAt: Value(clock.nowUtc()),
              ),
            );

          case SyncPushOutcomeType.transientFailure:
            failed++;
            final nextRetryCount = item.retryCount + 1;
            final backoff = computeBackoff(nextRetryCount);
            await _markEntityStatus(item, SyncQueueStatus.failed);
            await (db.update(db.syncQueue)..where((t) => t.id.equals(item.id)))
                .write(
              SyncQueueCompanion(
                status: const Value(SyncQueueStatus.failed),
                retryCount: Value(nextRetryCount),
                nextRetryAt: Value(clock.nowUtc().add(backoff)),
                errorMessage: Value(outcome.errorMessage),
                updatedAt: Value(clock.nowUtc()),
              ),
            );
        }
      }

      return SyncRunReport(
        processed: processed,
        synced: synced,
        failed: failed,
        conflicts: conflicts,
        skippedOffline: false,
      );
    } finally {
      _isRunning = false;
    }
  }

  /// Resolves a sync conflict for non-financial entities (financial entries are append-only).
  Future<void> resolveConflict({
    required String queueItemId,
    required ConflictResolutionChoice choice,
  }) async {
    final item = await (db.select(db.syncQueue)
          ..where((t) => t.id.equals(queueItemId)))
        .getSingleOrNull();
    if (item == null) return;

    if (choice == ConflictResolutionChoice.acceptServer) {
      await (db.update(db.syncQueue)..where((t) => t.id.equals(queueItemId)))
          .write(
        SyncQueueCompanion(
          status: const Value(SyncQueueStatus.synced),
          errorMessage: const Value(null),
          conflictResolutionJson: Value(
            jsonEncode({'resolution': 'accept_server', 'at': clock.nowUtc().toIso8601String()}),
          ),
          updatedAt: Value(clock.nowUtc()),
        ),
      );
      await _markEntitySynced(item);
    } else {
      // Re-queue with bumped version so local edits re-apply cleanly
      final payload = jsonDecode(item.payloadJson) as Map<String, dynamic>;
      final currentVer = (payload['version'] as num?)?.toInt() ?? 1;
      payload['version'] = currentVer + 1;
      await (db.update(db.syncQueue)..where((t) => t.id.equals(queueItemId)))
          .write(
        SyncQueueCompanion(
          status: const Value(SyncQueueStatus.pending),
          payloadJson: Value(jsonEncode(payload)),
          errorMessage: const Value(null),
          nextRetryAt: const Value(null),
          conflictResolutionJson: Value(
            jsonEncode({'resolution': 'keep_local', 'at': clock.nowUtc().toIso8601String()}),
          ),
          updatedAt: Value(clock.nowUtc()),
        ),
      );
    }
  }

  Future<SyncQueueSummary> getSummary(String organizationId) async {
    final rows = await (db.select(db.syncQueue)
          ..where((t) => t.organizationId.equals(organizationId)))
        .get();
    int pending = 0;
    int synced = 0;
    int failed = 0;
    int conflict = 0;
    DateTime? lastSynced;

    for (final r in rows) {
      switch (r.status) {
        case SyncQueueStatus.pending:
        case SyncQueueStatus.syncing:
          pending++;
        case SyncQueueStatus.synced:
          synced++;
          if (lastSynced == null || r.updatedAt.isAfter(lastSynced)) {
            lastSynced = r.updatedAt;
          }
        case SyncQueueStatus.failed:
          failed++;
        case SyncQueueStatus.conflict:
          conflict++;
      }
    }

    return SyncQueueSummary(
      pendingCount: pending,
      syncedCount: synced,
      failedCount: failed,
      conflictCount: conflict,
      lastSyncedAt: lastSynced,
    );
  }

  Future<void> _markEntitySynced(SyncQueueData item) =>
      _markEntityStatus(item, SyncQueueStatus.synced);

  Future<void> _markEntityStatus(SyncQueueData item, String status) async {
    switch (item.entityType) {
      case 'customer':
        await (db.update(db.customers)..where((t) => t.id.equals(item.entityId)))
            .write(CustomersCompanion(syncStatus: Value(status)));
      case 'service':
        await (db.update(db.services)..where((t) => t.id.equals(item.entityId)))
            .write(ServicesCompanion(syncStatus: Value(status)));
      case 'invoice':
        await (db.update(db.invoices)..where((t) => t.id.equals(item.entityId)))
            .write(InvoicesCompanion(syncStatus: Value(status)));
      case 'payment':
      case 'payment_reversal':
        await (db.update(db.payments)..where((t) => t.id.equals(item.entityId)))
            .write(PaymentsCompanion(syncStatus: Value(status)));
      case 'expense':
        await (db.update(db.expenses)..where((t) => t.id.equals(item.entityId)))
            .write(ExpensesCompanion(syncStatus: Value(status)));
      case 'adjustment':
        await (db.update(db.adjustments)..where((t) => t.id.equals(item.entityId)))
            .write(AdjustmentsCompanion(syncStatus: Value(status)));
    }
  }
}
