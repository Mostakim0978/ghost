// Copyright (c) 2026 Mostakim. All Rights Reserved.
// Proprietary and confidential.

sealed class AppException implements Exception {
  const AppException(this.message, {this.code, this.cause});

  final String message;
  final String? code;
  final Object? cause;

  @override
  String toString() => '$runtimeType($code): $message';
}

class ValidationException extends AppException {
  const ValidationException(super.message, {super.code = 'VALIDATION_ERROR', super.cause});
}

class PermissionDeniedException extends AppException {
  const PermissionDeniedException(
    super.message, {
    super.code = 'PERMISSION_DENIED',
    this.requiredPermission,
  });

  final String? requiredPermission;
}

class DuplicateOperationException extends AppException {
  const DuplicateOperationException(
    super.message, {
    super.code = 'DUPLICATE_OPERATION',
    this.idempotencyKey,
  });

  final String? idempotencyKey;
}

class FinancialIntegrityException extends AppException {
  const FinancialIntegrityException(
    super.message, {
    super.code = 'FINANCIAL_INTEGRITY',
    super.cause,
  });
}

class SyncConflictException extends AppException {
  const SyncConflictException(
    super.message, {
    super.code = 'SYNC_CONFLICT',
    this.entityType,
    this.entityId,
    this.localVersion,
    this.remoteVersion,
  });

  final String? entityType;
  final String? entityId;
  final int? localVersion;
  final int? remoteVersion;
}

class BackupIntegrityException extends AppException {
  const BackupIntegrityException(
    super.message, {
    super.code = 'BACKUP_INTEGRITY',
    super.cause,
  });
}

class NotFoundException extends AppException {
  const NotFoundException(super.message, {super.code = 'NOT_FOUND'});
}

class NetworkUnavailableException extends AppException {
  const NetworkUnavailableException([
    super.message = 'No internet connection. Changes are safely saved offline.',
  ]) : super(code: 'NETWORK_UNAVAILABLE');
}
