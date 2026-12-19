// Copyright (c) 2026 Mostakim. All Rights Reserved.
// Proprietary and confidential.

import 'package:drift/drift.dart';

// ============================================================================
// GHOST — 23 Normalized Drift SQLite Tables
// Every monetary amount is stored as INTEGER paisa (1 BDT = 100 paisa).
// Every primary key is a UUID string. Every org-owned table has organizationId.
// ============================================================================

// 1. organizations
class Organizations extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get slug => text().unique()();
  TextColumn get currencyCode => text().withDefault(const Constant('BDT'))();
  TextColumn get currencySymbol => text().withDefault(const Constant('৳'))();
  TextColumn get timezone => text().withDefault(const Constant('Asia/Dhaka'))();
  TextColumn get phone => text().nullable()();
  TextColumn get email => text().nullable()();
  TextColumn get address => text().nullable()();
  TextColumn get logoUrl => text().nullable()();
  TextColumn get customerIdPrefix => text().withDefault(const Constant('CUS'))();
  TextColumn get invoiceIdPrefix => text().withDefault(const Constant('INV'))();
  TextColumn get receiptIdPrefix => text().withDefault(const Constant('RCP'))();
  IntColumn get defaultBillingDay => integer().withDefault(const Constant(1))();
  IntColumn get defaultGraceDays => integer().withDefault(const Constant(7))();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  TextColumn get createdBy => text().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

// 2. profiles
class Profiles extends Table {
  TextColumn get id => text()();
  TextColumn get email => text()();
  TextColumn get fullName => text()();
  TextColumn get phone => text().nullable()();
  TextColumn get avatarUrl => text().nullable()();
  TextColumn get preferredLocale => text().withDefault(const Constant('en'))();
  DateTimeColumn get lastLoginAt => dateTime().nullable()();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}

// 3. roles
class Roles extends Table {
  TextColumn get id => text()();
  TextColumn get organizationId => text().nullable()();
  TextColumn get code => text()();
  TextColumn get name => text()();
  TextColumn get description => text().withDefault(const Constant(''))();
  BoolColumn get isSystem => boolean().withDefault(const Constant(true))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}

// 4. permissions
class Permissions extends Table {
  TextColumn get id => text()();
  TextColumn get code => text().unique()();
  TextColumn get module => text()();
  TextColumn get description => text()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}

// 5. role_permissions
class RolePermissions extends Table {
  TextColumn get id => text()();
  TextColumn get organizationId => text().nullable()();
  TextColumn get roleId => text().references(Roles, #id)();
  TextColumn get permissionId => text().references(Permissions, #id)();
  BoolColumn get granted => boolean().withDefault(const Constant(true))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};

  @override
  List<Set<Column>> get uniqueKeys => [
        {roleId, permissionId},
      ];
}

// 6. organization_members
class OrganizationMembers extends Table {
  TextColumn get id => text()();
  TextColumn get organizationId => text().references(Organizations, #id)();
  TextColumn get userId => text().references(Profiles, #id)();
  TextColumn get roleId => text().references(Roles, #id)();
  TextColumn get roleCode => text()();
  TextColumn get status => text().withDefault(const Constant('active'))();
  TextColumn get invitedBy => text().nullable()();
  DateTimeColumn get joinedAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};

  @override
  List<Set<Column>> get uniqueKeys => [
        {organizationId, userId},
      ];
}

// 7. customers
class Customers extends Table {
  TextColumn get id => text()();
  TextColumn get organizationId => text().references(Organizations, #id)();
  TextColumn get customerCode => text()();
  TextColumn get serialNumber => text()();
  TextColumn get fullName => text()();
  TextColumn get phone => text()();
  TextColumn get alternatePhone => text().nullable()();
  TextColumn get address => text().withDefault(const Constant(''))();
  TextColumn get area => text().withDefault(const Constant(''))();
  TextColumn get notes => text().withDefault(const Constant(''))();
  TextColumn get accountStatus => text().withDefault(const Constant('active'))();
  DateTimeColumn get registrationDate => dateTime().withDefault(currentDateAndTime)();
  IntColumn get version => integer().withDefault(const Constant(1))();
  TextColumn get syncStatus => text().withDefault(const Constant('pending'))();
  TextColumn get createdBy => text().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};

  @override
  List<Set<Column>> get uniqueKeys => [
        {organizationId, customerCode},
        {organizationId, serialNumber},
      ];
}

// 8. services
class Services extends Table {
  TextColumn get id => text()();
  TextColumn get organizationId => text().references(Organizations, #id)();
  TextColumn get serviceCode => text()();
  TextColumn get name => text()();
  IntColumn get monthlyPricePaisa => integer()();
  IntColumn get billingDay => integer().withDefault(const Constant(1))();
  TextColumn get billingCycle => text().withDefault(const Constant('monthly'))();
  TextColumn get description => text().withDefault(const Constant(''))();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  IntColumn get version => integer().withDefault(const Constant(1))();
  TextColumn get syncStatus => text().withDefault(const Constant('pending'))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};

  @override
  List<Set<Column>> get uniqueKeys => [
        {organizationId, serviceCode},
      ];
}

// 9. customer_services
class CustomerServices extends Table {
  TextColumn get id => text()();
  TextColumn get organizationId => text().references(Organizations, #id)();
  TextColumn get customerId => text().references(Customers, #id)();
  TextColumn get serviceId => text().references(Services, #id)();
  IntColumn get customPricePaisa => integer().nullable()();
  IntColumn get billingDayOverride => integer().nullable()();
  TextColumn get status => text().withDefault(const Constant('active'))();
  DateTimeColumn get startDate => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get suspendedAt => dateTime().nullable()();
  DateTimeColumn get cancelledAt => dateTime().nullable()();
  TextColumn get notes => text().withDefault(const Constant(''))();
  IntColumn get version => integer().withDefault(const Constant(1))();
  TextColumn get syncStatus => text().withDefault(const Constant('pending'))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

// 10. billing_periods
class BillingPeriods extends Table {
  TextColumn get id => text()();
  TextColumn get organizationId => text().references(Organizations, #id)();
  TextColumn get periodKey => text()();
  IntColumn get year => integer()();
  IntColumn get month => integer()();
  DateTimeColumn get startDate => dateTime()();
  DateTimeColumn get endDate => dateTime()();
  TextColumn get timezone => text().withDefault(const Constant('Asia/Dhaka'))();
  TextColumn get status => text().withDefault(const Constant('open'))();
  DateTimeColumn get generatedAt => dateTime().nullable()();
  TextColumn get generatedBy => text().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};

  @override
  List<Set<Column>> get uniqueKeys => [
        {organizationId, periodKey},
      ];
}

// 11. invoices
class Invoices extends Table {
  TextColumn get id => text()();
  TextColumn get organizationId => text().references(Organizations, #id)();
  TextColumn get customerId => text().references(Customers, #id)();
  TextColumn get billingPeriodId => text().references(BillingPeriods, #id)();
  TextColumn get invoiceNumber => text()();
  TextColumn get idempotencyKey => text()();
  DateTimeColumn get issueDate => dateTime()();
  DateTimeColumn get dueDate => dateTime()();
  IntColumn get subtotalPaisa => integer().withDefault(const Constant(0))();
  IntColumn get carryForwardPaisa => integer().withDefault(const Constant(0))();
  IntColumn get discountPaisa => integer().withDefault(const Constant(0))();
  IntColumn get adjustmentPaisa => integer().withDefault(const Constant(0))();
  IntColumn get totalPaisa => integer().withDefault(const Constant(0))();
  IntColumn get paidPaisa => integer().withDefault(const Constant(0))();
  IntColumn get remainingPaisa => integer().withDefault(const Constant(0))();
  TextColumn get status => text().withDefault(const Constant('DUE'))();
  BoolColumn get isFinalized => boolean().withDefault(const Constant(true))();
  DateTimeColumn get cancelledAt => dateTime().nullable()();
  TextColumn get cancelReason => text().nullable()();
  TextColumn get notes => text().withDefault(const Constant(''))();
  IntColumn get version => integer().withDefault(const Constant(1))();
  TextColumn get syncStatus => text().withDefault(const Constant('pending'))();
  TextColumn get createdBy => text().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};

  @override
  List<Set<Column>> get uniqueKeys => [
        {organizationId, invoiceNumber},
        {organizationId, idempotencyKey},
        {organizationId, customerId, billingPeriodId},
      ];
}

// 12. invoice_items
class InvoiceItems extends Table {
  TextColumn get id => text()();
  TextColumn get organizationId => text().references(Organizations, #id)();
  TextColumn get invoiceId => text().references(Invoices, #id)();
  TextColumn get customerServiceId => text().nullable()();
  TextColumn get serviceId => text().nullable()();
  TextColumn get description => text()();
  IntColumn get quantity => integer().withDefault(const Constant(1))();
  IntColumn get unitPricePaisa => integer()();
  IntColumn get lineTotalPaisa => integer()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}

// 13. payments (append-only financial ledger)
class Payments extends Table {
  TextColumn get id => text()();
  TextColumn get organizationId => text().references(Organizations, #id)();
  TextColumn get customerId => text().references(Customers, #id)();
  TextColumn get invoiceId => text().references(Invoices, #id)();
  TextColumn get idempotencyKey => text()();
  IntColumn get amountPaisa => integer()();
  TextColumn get paymentMethod => text()();
  TextColumn get transactionReference => text().withDefault(const Constant(''))();
  DateTimeColumn get paymentDate => dateTime().withDefault(currentDateAndTime)();
  TextColumn get receivedBy => text().references(Profiles, #id)();
  TextColumn get note => text().withDefault(const Constant(''))();
  TextColumn get receiptNumber => text()();
  TextColumn get entryType => text().withDefault(const Constant('payment'))();
  TextColumn get reversedPaymentId => text().nullable()();
  BoolColumn get isReversed => boolean().withDefault(const Constant(false))();
  TextColumn get syncStatus => text().withDefault(const Constant('pending'))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};

  @override
  List<Set<Column>> get uniqueKeys => [
        {organizationId, idempotencyKey},
        {organizationId, receiptNumber},
      ];
}

// 14. payment_allocations
class PaymentAllocations extends Table {
  TextColumn get id => text()();
  TextColumn get organizationId => text().references(Organizations, #id)();
  TextColumn get paymentId => text().references(Payments, #id)();
  TextColumn get invoiceId => text().references(Invoices, #id)();
  IntColumn get allocatedPaisa => integer()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}

// 15. receipts
class Receipts extends Table {
  TextColumn get id => text()();
  TextColumn get organizationId => text().references(Organizations, #id)();
  TextColumn get paymentId => text().unique().references(Payments, #id)();
  TextColumn get invoiceId => text().references(Invoices, #id)();
  TextColumn get customerId => text().references(Customers, #id)();
  TextColumn get receiptNumber => text()();
  DateTimeColumn get issuedAt => dateTime().withDefault(currentDateAndTime)();
  TextColumn get issuedBy => text().references(Profiles, #id)();
  TextColumn get pdfStoragePath => text().nullable()();
  TextColumn get checksumSha256 => text().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};

  @override
  List<Set<Column>> get uniqueKeys => [
        {organizationId, receiptNumber},
      ];
}

// 16. expenses
class Expenses extends Table {
  TextColumn get id => text()();
  TextColumn get organizationId => text().references(Organizations, #id)();
  TextColumn get category => text()();
  TextColumn get title => text()();
  IntColumn get amountPaisa => integer()();
  DateTimeColumn get expenseDate => dateTime().withDefault(currentDateAndTime)();
  TextColumn get paymentMethod => text().withDefault(const Constant('cash'))();
  TextColumn get vendor => text().withDefault(const Constant(''))();
  TextColumn get notes => text().withDefault(const Constant(''))();
  TextColumn get attachmentPath => text().nullable()();
  TextColumn get recordedBy => text().references(Profiles, #id)();
  IntColumn get version => integer().withDefault(const Constant(1))();
  TextColumn get syncStatus => text().withDefault(const Constant('pending'))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

// 17. adjustments
class Adjustments extends Table {
  TextColumn get id => text()();
  TextColumn get organizationId => text().references(Organizations, #id)();
  TextColumn get invoiceId => text().references(Invoices, #id)();
  TextColumn get customerId => text().references(Customers, #id)();
  TextColumn get adjustmentType => text()();
  IntColumn get amountPaisa => integer()();
  TextColumn get reason => text()();
  TextColumn get idempotencyKey => text()();
  TextColumn get createdBy => text().references(Profiles, #id)();
  TextColumn get syncStatus => text().withDefault(const Constant('pending'))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};

  @override
  List<Set<Column>> get uniqueKeys => [
        {organizationId, idempotencyKey},
      ];
}

// 18. audit_logs
class AuditLogs extends Table {
  TextColumn get id => text()();
  TextColumn get organizationId => text().references(Organizations, #id)();
  TextColumn get actorId => text().nullable()();
  TextColumn get actorRole => text().nullable()();
  TextColumn get action => text()();
  TextColumn get entityType => text()();
  TextColumn get entityId => text()();
  TextColumn get beforeDataJson => text().nullable()();
  TextColumn get afterDataJson => text().nullable()();
  TextColumn get metadataJson => text().withDefault(const Constant('{}'))();
  TextColumn get deviceId => text().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}

// 19. notifications
class Notifications extends Table {
  TextColumn get id => text()();
  TextColumn get organizationId => text().references(Organizations, #id)();
  TextColumn get userId => text().nullable()();
  TextColumn get customerId => text().nullable()();
  TextColumn get invoiceId => text().nullable()();
  TextColumn get channel => text().withDefault(const Constant('in_app'))();
  TextColumn get title => text()();
  TextColumn get body => text()();
  TextColumn get payloadJson => text().withDefault(const Constant('{}'))();
  TextColumn get status => text().withDefault(const Constant('unread'))();
  DateTimeColumn get scheduledFor => dateTime().nullable()();
  DateTimeColumn get sentAt => dateTime().nullable()();
  DateTimeColumn get readAt => dateTime().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}

// 20. devices
class Devices extends Table {
  TextColumn get id => text()();
  TextColumn get organizationId => text().references(Organizations, #id)();
  TextColumn get userId => text().references(Profiles, #id)();
  TextColumn get deviceFingerprint => text()();
  TextColumn get deviceName => text()();
  TextColumn get platform => text()();
  TextColumn get appVersion => text().withDefault(const Constant('1.0.0'))();
  TextColumn get fcmToken => text().nullable()();
  BoolColumn get isTrusted => boolean().withDefault(const Constant(true))();
  DateTimeColumn get revokedAt => dateTime().nullable()();
  DateTimeColumn get lastSeenAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};

  @override
  List<Set<Column>> get uniqueKeys => [
        {userId, deviceFingerprint},
      ];
}

// 21. sync_queue (persistent offline-first outbox)
class SyncQueue extends Table {
  TextColumn get id => text()();
  TextColumn get organizationId => text().references(Organizations, #id)();
  TextColumn get deviceId => text().nullable()();
  TextColumn get entityType => text()();
  TextColumn get entityId => text()();
  TextColumn get operation => text()();
  TextColumn get idempotencyKey => text()();
  TextColumn get payloadJson => text()();
  TextColumn get status => text().withDefault(const Constant('pending'))();
  IntColumn get retryCount => integer().withDefault(const Constant(0))();
  DateTimeColumn get nextRetryAt => dateTime().nullable()();
  TextColumn get errorMessage => text().nullable()();
  TextColumn get conflictResolutionJson => text().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};

  @override
  List<Set<Column>> get uniqueKeys => [
        {organizationId, idempotencyKey},
      ];
}

// 22. backup_logs
class BackupLogs extends Table {
  TextColumn get id => text()();
  TextColumn get organizationId => text().references(Organizations, #id)();
  TextColumn get backupType => text()();
  TextColumn get storagePath => text()();
  IntColumn get fileSizeBytes => integer().withDefault(const Constant(0))();
  TextColumn get encryptionAlgorithm => text().withDefault(const Constant('AES-256-GCM'))();
  TextColumn get checksumSha256 => text()();
  TextColumn get recordCountsJson => text().withDefault(const Constant('{}'))();
  TextColumn get status => text().withDefault(const Constant('completed'))();
  TextColumn get performedBy => text().references(Profiles, #id)();
  TextColumn get notes => text().withDefault(const Constant(''))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}

// 23. app_settings
class AppSettings extends Table {
  TextColumn get id => text()();
  TextColumn get organizationId => text().references(Organizations, #id)();
  TextColumn get settingKey => text()();
  TextColumn get settingValueJson => text().withDefault(const Constant('{}'))();
  TextColumn get updatedBy => text().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};

  @override
  List<Set<Column>> get uniqueKeys => [
        {organizationId, settingKey},
      ];
}
