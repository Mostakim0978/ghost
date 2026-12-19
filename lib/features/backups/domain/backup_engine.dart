// Copyright (c) 2026 Mostakim. All Rights Reserved.
// Proprietary and confidential.

import 'dart:convert';
import 'dart:math';

import 'package:billmaster_pro/core/database/app_database.dart';
import 'package:billmaster_pro/core/errors/app_exception.dart';
import 'package:billmaster_pro/core/security/rbac.dart';
import 'package:billmaster_pro/core/utils/billing_clock.dart';
import 'package:billmaster_pro/core/utils/id_generator.dart';
import 'package:crypto/crypto.dart' as crypto;
import 'package:cryptography/cryptography.dart';
import 'package:drift/drift.dart';

class EncryptedBackupArtifact {
  const EncryptedBackupArtifact({
    required this.bytes,
    required this.checksumSha256,
    required this.recordCounts,
    required this.fileName,
    required this.backupLogId,
  });

  final Uint8List bytes;
  final String checksumSha256;
  final Map<String, int> recordCounts;
  final String fileName;
  final String backupLogId;
}

class BackupVerificationResult {
  const BackupVerificationResult({
    required this.organizationId,
    required this.createdAtIso,
    required this.schemaVersion,
    required this.checksumSha256,
    required this.recordCounts,
    required this.payload,
  });

  final String organizationId;
  final String createdAtIso;
  final int schemaVersion;
  final String checksumSha256;
  final Map<String, int> recordCounts;
  final Map<String, dynamic> payload;
}

/// Encrypted Backup & Restore Engine using PBKDF2-HMAC-SHA256 + AES-256-GCM + SHA-256 integrity.
class BackupEngine {
  BackupEngine(this.db, {BillingClock? clock}) : clock = clock ?? BillingClock();

  final AppDatabase db;
  final BillingClock clock;

  static const int _pbkdf2Iterations = 50000;
  static const int _backupFormatVersion = 1;
  final AesGcm _aesGcm = AesGcm.with256bits();

  Future<SecretKey> _deriveKey(String passphrase, List<int> salt) async {
    if (passphrase.length < 6) {
      throw const ValidationException(
        'Backup encryption passphrase must be at least 6 characters.',
      );
    }
    final pbkdf2 = Pbkdf2(
      macAlgorithm: Hmac.sha256(),
      iterations: _pbkdf2Iterations,
      bits: 256,
    );
    return pbkdf2.deriveKeyFromPassword(
      password: passphrase,
      nonce: salt,
    );
  }

  List<int> _randomBytes(int length) {
    final rng = Random.secure();
    return List<int>.generate(length, (_) => rng.nextInt(256));
  }

  /// Creates an AES-256-GCM encrypted backup snapshot for [organizationId] and logs it.
  Future<EncryptedBackupArtifact> createEncryptedBackup({
    required String organizationId,
    required String passphrase,
    required String actorId,
    required RbacGuard rbac,
    String backupType = 'manual',
    String storagePath = 'local',
  }) async {
    rbac.requirePermission(
      AppPermissions.backupsManage,
      actionDescription: 'create encrypted backup',
    );

    final org = await (db.select(db.organizations)
          ..where((t) => t.id.equals(organizationId)))
        .getSingleOrNull();
    if (org == null) {
      throw NotFoundException('Organization $organizationId not found.');
    }

    final customers = await (db.select(db.customers)
          ..where((t) => t.organizationId.equals(organizationId)))
        .get();
    final services = await (db.select(db.services)
          ..where((t) => t.organizationId.equals(organizationId)))
        .get();
    final custServices = await (db.select(db.customerServices)
          ..where((t) => t.organizationId.equals(organizationId)))
        .get();
    final periods = await (db.select(db.billingPeriods)
          ..where((t) => t.organizationId.equals(organizationId)))
        .get();
    final invoices = await (db.select(db.invoices)
          ..where((t) => t.organizationId.equals(organizationId)))
        .get();
    final items = await (db.select(db.invoiceItems)
          ..where((t) => t.organizationId.equals(organizationId)))
        .get();
    final payments = await (db.select(db.payments)
          ..where((t) => t.organizationId.equals(organizationId)))
        .get();
    final allocations = await (db.select(db.paymentAllocations)
          ..where((t) => t.organizationId.equals(organizationId)))
        .get();
    final receipts = await (db.select(db.receipts)
          ..where((t) => t.organizationId.equals(organizationId)))
        .get();
    final expenses = await (db.select(db.expenses)
          ..where((t) => t.organizationId.equals(organizationId)))
        .get();
    final adjustments = await (db.select(db.adjustments)
          ..where((t) => t.organizationId.equals(organizationId)))
        .get();
    final settings = await (db.select(db.appSettings)
          ..where((t) => t.organizationId.equals(organizationId)))
        .get();

    final recordCounts = <String, int>{
      'customers': customers.length,
      'services': services.length,
      'customer_services': custServices.length,
      'billing_periods': periods.length,
      'invoices': invoices.length,
      'invoice_items': items.length,
      'payments': payments.length,
      'payment_allocations': allocations.length,
      'receipts': receipts.length,
      'expenses': expenses.length,
      'adjustments': adjustments.length,
      'app_settings': settings.length,
    };

    final nowIso = clock.nowUtc().toIso8601String();
    final payload = <String, dynamic>{
      'format_version': _backupFormatVersion,
      'schema_version': db.schemaVersion,
      'organization_id': organizationId,
      'created_at': nowIso,
      'record_counts': recordCounts,
      'data': {
        'organization': org.toJson(),
        'customers': customers.map((e) => e.toJson()).toList(),
        'services': services.map((e) => e.toJson()).toList(),
        'customer_services': custServices.map((e) => e.toJson()).toList(),
        'billing_periods': periods.map((e) => e.toJson()).toList(),
        'invoices': invoices.map((e) => e.toJson()).toList(),
        'invoice_items': items.map((e) => e.toJson()).toList(),
        'payments': payments.map((e) => e.toJson()).toList(),
        'payment_allocations': allocations.map((e) => e.toJson()).toList(),
        'receipts': receipts.map((e) => e.toJson()).toList(),
        'expenses': expenses.map((e) => e.toJson()).toList(),
        'adjustments': adjustments.map((e) => e.toJson()).toList(),
        'app_settings': settings.map((e) => e.toJson()).toList(),
      },
    };

    final plainBytes = utf8.encode(jsonEncode(payload));
    final payloadChecksum = crypto.sha256.convert(plainBytes).toString();

    final salt = _randomBytes(16);
    final nonce = _randomBytes(12);
    final key = await _deriveKey(passphrase, salt);

    final secretBox = await _aesGcm.encrypt(
      plainBytes,
      secretKey: key,
      nonce: nonce,
    );

    final envelope = <String, dynamic>{
      'app': 'GHOST',
      'owner': 'Mostakim',
      'version': _backupFormatVersion,
      'alg': 'AES-256-GCM',
      'kdf': 'PBKDF2-HMAC-SHA256',
      'iterations': _pbkdf2Iterations,
      'salt': base64Encode(salt),
      'nonce': base64Encode(secretBox.nonce),
      'mac': base64Encode(secretBox.mac.bytes),
      'ciphertext': base64Encode(secretBox.cipherText),
      'payload_sha256': payloadChecksum,
      'organization_id': organizationId,
      'created_at': nowIso,
    };

    final envelopeBytes = Uint8List.fromList(utf8.encode(jsonEncode(envelope)));
    final fileName =
        'ghost_${org.slug}_${clock.today().isoDate}_${IdGenerator.uuid().substring(0, 6)}.ghost';
    final logId = IdGenerator.uuid();

    await db.transaction(() async {
      await db.into(db.backupLogs).insert(
            BackupLogsCompanion.insert(
              id: logId,
              organizationId: organizationId,
              backupType: backupType,
              storagePath: storagePath == 'local' ? fileName : storagePath,
              fileSizeBytes: Value(envelopeBytes.length),
              encryptionAlgorithm: const Value('AES-256-GCM'),
              checksumSha256: payloadChecksum,
              recordCountsJson: Value(jsonEncode(recordCounts)),
              status: const Value('completed'),
              performedBy: actorId,
              notes: Value('Encrypted backup created ($fileName)'),
            ),
          );

      await db.writeAuditLog(
        organizationId: organizationId,
        actorId: actorId,
        actorRole: rbac.role.code,
        action: 'backup.created',
        entityType: 'backup',
        entityId: logId,
        afterData: {
          'file_name': fileName,
          'checksum_sha256': payloadChecksum,
          'record_counts': recordCounts,
        },
      );
    });

    return EncryptedBackupArtifact(
      bytes: envelopeBytes,
      checksumSha256: payloadChecksum,
      recordCounts: recordCounts,
      fileName: fileName,
      backupLogId: logId,
    );
  }

  /// Decrypts and verifies SHA-256 checksum & AES-GCM authentication tag.
  /// Preserves backward compatibility with pre-rebrand encrypted snapshots.
  Future<BackupVerificationResult> verifyEncryptedBackup({
    required Uint8List encryptedBytes,
    required String passphrase,
  }) async {
    try {
      final envelope =
          jsonDecode(utf8.decode(encryptedBytes)) as Map<String, dynamic>;
      final appTag = envelope['app'];
      final validApp = appTag == 'GHOST' || appTag == 'BILLMASTER_PRO';
      if (!validApp || envelope['alg'] != 'AES-256-GCM') {
        throw const BackupIntegrityException('Unrecognized backup file format.');
      }

      final salt = base64Decode(envelope['salt'] as String);
      final nonce = base64Decode(envelope['nonce'] as String);
      final macBytes = base64Decode(envelope['mac'] as String);
      final cipherText = base64Decode(envelope['ciphertext'] as String);
      final expectedSha = envelope['payload_sha256'] as String;

      final key = await _deriveKey(passphrase, salt);
      final secretBox = SecretBox(cipherText, nonce: nonce, mac: Mac(macBytes));
      final clearBytes = await _aesGcm.decrypt(secretBox, secretKey: key);

      final actualSha = crypto.sha256.convert(clearBytes).toString();
      if (actualSha != expectedSha) {
        throw const BackupIntegrityException(
          'Backup checksum verification failed — file is corrupted or tampered.',
        );
      }

      final payload = jsonDecode(utf8.decode(clearBytes)) as Map<String, dynamic>;
      final countsRaw = payload['record_counts'] as Map<String, dynamic>;
      final recordCounts = countsRaw.map((k, v) => MapEntry(k, (v as num).toInt()));

      return BackupVerificationResult(
        organizationId: payload['organization_id'] as String,
        createdAtIso: payload['created_at'] as String,
        schemaVersion: (payload['schema_version'] as num).toInt(),
        checksumSha256: actualSha,
        recordCounts: recordCounts,
        payload: payload,
      );
    } on BackupIntegrityException {
      rethrow;
    } on ValidationException {
      rethrow;
    } catch (e) {
      throw BackupIntegrityException(
        'Failed to decrypt or verify backup (invalid passphrase or tampered data).',
        cause: e,
      );
    }
  }

  /// Restores an encrypted backup atomically inside a database transaction.
  /// Strictly Owner-only (`backups.restore`).
  Future<BackupVerificationResult> restoreEncryptedBackup({
    required String organizationId,
    required Uint8List encryptedBytes,
    required String passphrase,
    required String actorId,
    required RbacGuard rbac,
  }) async {
    rbac.requirePermission(
      AppPermissions.backupsRestore,
      actionDescription: 'restore encrypted backup (Owner only)',
    );

    final verified = await verifyEncryptedBackup(
      encryptedBytes: encryptedBytes,
      passphrase: passphrase,
    );

    if (verified.organizationId != organizationId) {
      throw const BackupIntegrityException(
        'Backup belongs to a different organization. Cross-organization restore is blocked.',
      );
    }

    final data = verified.payload['data'] as Map<String, dynamic>;

    await db.transaction(() async {
      // Clear organization-scoped transactional tables in FK-safe child-first order
      await (db.delete(db.receipts)
            ..where((t) => t.organizationId.equals(organizationId)))
          .go();
      await (db.delete(db.paymentAllocations)
            ..where((t) => t.organizationId.equals(organizationId)))
          .go();
      await (db.delete(db.payments)
            ..where((t) => t.organizationId.equals(organizationId)))
          .go();
      await (db.delete(db.adjustments)
            ..where((t) => t.organizationId.equals(organizationId)))
          .go();
      await (db.delete(db.invoiceItems)
            ..where((t) => t.organizationId.equals(organizationId)))
          .go();
      await (db.delete(db.invoices)
            ..where((t) => t.organizationId.equals(organizationId)))
          .go();
      await (db.delete(db.billingPeriods)
            ..where((t) => t.organizationId.equals(organizationId)))
          .go();
      await (db.delete(db.customerServices)
            ..where((t) => t.organizationId.equals(organizationId)))
          .go();
      await (db.delete(db.services)
            ..where((t) => t.organizationId.equals(organizationId)))
          .go();
      await (db.delete(db.customers)
            ..where((t) => t.organizationId.equals(organizationId)))
          .go();
      await (db.delete(db.expenses)
            ..where((t) => t.organizationId.equals(organizationId)))
          .go();
      await (db.delete(db.appSettings)
            ..where((t) => t.organizationId.equals(organizationId)))
          .go();

      // Re-insert in FK-safe parent-first order
      for (final raw in (data['customers'] as List)) {
        await db.into(db.customers).insert(
              Customer.fromJson(Map<String, dynamic>.from(raw as Map)),
              mode: InsertMode.insertOrReplace,
            );
      }
      for (final raw in (data['services'] as List)) {
        await db.into(db.services).insert(
              Service.fromJson(Map<String, dynamic>.from(raw as Map)),
              mode: InsertMode.insertOrReplace,
            );
      }
      for (final raw in (data['customer_services'] as List)) {
        await db.into(db.customerServices).insert(
              CustomerService.fromJson(Map<String, dynamic>.from(raw as Map)),
              mode: InsertMode.insertOrReplace,
            );
      }
      for (final raw in (data['billing_periods'] as List)) {
        await db.into(db.billingPeriods).insert(
              BillingPeriod.fromJson(Map<String, dynamic>.from(raw as Map)),
              mode: InsertMode.insertOrReplace,
            );
      }
      for (final raw in (data['invoices'] as List)) {
        await db.into(db.invoices).insert(
              Invoice.fromJson(Map<String, dynamic>.from(raw as Map)),
              mode: InsertMode.insertOrReplace,
            );
      }
      for (final raw in (data['invoice_items'] as List)) {
        await db.into(db.invoiceItems).insert(
              InvoiceItem.fromJson(Map<String, dynamic>.from(raw as Map)),
              mode: InsertMode.insertOrReplace,
            );
      }
      for (final raw in (data['adjustments'] as List)) {
        await db.into(db.adjustments).insert(
              Adjustment.fromJson(Map<String, dynamic>.from(raw as Map)),
              mode: InsertMode.insertOrReplace,
            );
      }
      for (final raw in (data['payments'] as List)) {
        await db.into(db.payments).insert(
              Payment.fromJson(Map<String, dynamic>.from(raw as Map)),
              mode: InsertMode.insertOrReplace,
            );
      }
      for (final raw in (data['payment_allocations'] as List)) {
        await db.into(db.paymentAllocations).insert(
              PaymentAllocation.fromJson(Map<String, dynamic>.from(raw as Map)),
              mode: InsertMode.insertOrReplace,
            );
      }
      for (final raw in (data['receipts'] as List)) {
        await db.into(db.receipts).insert(
              Receipt.fromJson(Map<String, dynamic>.from(raw as Map)),
              mode: InsertMode.insertOrReplace,
            );
      }
      for (final raw in (data['expenses'] as List)) {
        await db.into(db.expenses).insert(
              Expense.fromJson(Map<String, dynamic>.from(raw as Map)),
              mode: InsertMode.insertOrReplace,
            );
      }
      for (final raw in (data['app_settings'] as List)) {
        await db.into(db.appSettings).insert(
              AppSetting.fromJson(Map<String, dynamic>.from(raw as Map)),
              mode: InsertMode.insertOrReplace,
            );
      }

      final restoreLogId = IdGenerator.uuid();
      await db.into(db.backupLogs).insert(
            BackupLogsCompanion.insert(
              id: restoreLogId,
              organizationId: organizationId,
              backupType: 'restore',
              storagePath: 'verified_restore',
              fileSizeBytes: Value(encryptedBytes.length),
              encryptionAlgorithm: const Value('AES-256-GCM'),
              checksumSha256: verified.checksumSha256,
              recordCountsJson: Value(jsonEncode(verified.recordCounts)),
              status: const Value('verified'),
              performedBy: actorId,
              notes: Value('Backup restored from snapshot ${verified.createdAtIso}'),
            ),
          );

      await db.writeAuditLog(
        organizationId: organizationId,
        actorId: actorId,
        actorRole: rbac.role.code,
        action: 'backup.restored',
        entityType: 'backup',
        entityId: restoreLogId,
        afterData: {
          'checksum_sha256': verified.checksumSha256,
          'record_counts': verified.recordCounts,
        },
      );
    });

    return verified;
  }
}
