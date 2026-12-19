// Copyright (c) 2026 Mostakim. All Rights Reserved.
// Proprietary and confidential.

import 'package:billmaster_pro/core/errors/app_exception.dart';

enum AppRole {
  owner('owner', 'Owner'),
  admin('admin', 'Admin'),
  manager('manager', 'Manager'),
  collector('collector', 'Collector'),
  viewer('viewer', 'Viewer');

  const AppRole(this.code, this.label);
  final String code;
  final String label;

  static AppRole fromCode(String code) {
    return AppRole.values.firstWhere(
      (r) => r.code == code.toLowerCase(),
      orElse: () => AppRole.viewer,
    );
  }
}

class AppPermissions {
  AppPermissions._();

  static const String dashboardView = 'dashboard.view';
  static const String customersView = 'customers.view';
  static const String customersWrite = 'customers.write';
  static const String customersDelete = 'customers.delete';
  static const String servicesView = 'services.view';
  static const String servicesWrite = 'services.write';
  static const String billingGenerate = 'billing.generate';
  static const String invoicesView = 'invoices.view';
  static const String invoicesWrite = 'invoices.write';
  static const String invoicesAdjust = 'invoices.adjust';
  static const String paymentsView = 'payments.view';
  static const String paymentsCollect = 'payments.collect';
  static const String paymentsReverse = 'payments.reverse';
  static const String expensesView = 'expenses.view';
  static const String expensesWrite = 'expenses.write';
  static const String reportsView = 'reports.view';
  static const String reportsExport = 'reports.export';
  static const String staffView = 'staff.view';
  static const String staffManage = 'staff.manage';
  static const String staffManageRoles = 'staff.manage_roles';
  static const String auditView = 'audit.view';
  static const String backupsManage = 'backups.manage';
  static const String backupsRestore = 'backups.restore';
  static const String settingsManage = 'settings.manage';

  static const List<String> all = [
    dashboardView,
    customersView,
    customersWrite,
    customersDelete,
    servicesView,
    servicesWrite,
    billingGenerate,
    invoicesView,
    invoicesWrite,
    invoicesAdjust,
    paymentsView,
    paymentsCollect,
    paymentsReverse,
    expensesView,
    expensesWrite,
    reportsView,
    reportsExport,
    staffView,
    staffManage,
    staffManageRoles,
    auditView,
    backupsManage,
    backupsRestore,
    settingsManage,
  ];

  static const Map<AppRole, Set<String>> defaultRoleMatrix = {
    AppRole.owner: {
      dashboardView,
      customersView,
      customersWrite,
      customersDelete,
      servicesView,
      servicesWrite,
      billingGenerate,
      invoicesView,
      invoicesWrite,
      invoicesAdjust,
      paymentsView,
      paymentsCollect,
      paymentsReverse,
      expensesView,
      expensesWrite,
      reportsView,
      reportsExport,
      staffView,
      staffManage,
      staffManageRoles,
      auditView,
      backupsManage,
      backupsRestore,
      settingsManage,
    },
    AppRole.admin: {
      dashboardView,
      customersView,
      customersWrite,
      servicesView,
      servicesWrite,
      billingGenerate,
      invoicesView,
      invoicesWrite,
      invoicesAdjust,
      paymentsView,
      paymentsCollect,
      paymentsReverse,
      expensesView,
      expensesWrite,
      reportsView,
      reportsExport,
      staffView,
      staffManage,
      auditView,
      backupsManage,
    },
    AppRole.manager: {
      dashboardView,
      customersView,
      customersWrite,
      servicesView,
      billingGenerate,
      invoicesView,
      invoicesWrite,
      invoicesAdjust,
      paymentsView,
      paymentsCollect,
      expensesView,
      expensesWrite,
      reportsView,
      reportsExport,
      staffView,
      auditView,
    },
    AppRole.collector: {
      dashboardView,
      customersView,
      servicesView,
      invoicesView,
      paymentsView,
      paymentsCollect,
    },
    AppRole.viewer: {
      dashboardView,
      customersView,
      servicesView,
      invoicesView,
      paymentsView,
      expensesView,
      reportsView,
    },
  };
}

class RbacGuard {
  const RbacGuard({
    required this.role,
    this.customOverrides = const {},
  });

  final AppRole role;

  /// Organization-specific role_permission overrides (permissionCode -> granted).
  /// Owner always retains critical governance permissions; non-owners can never
  /// be escalated to permanent delete or backup restore via UI overrides alone.
  final Map<String, bool> customOverrides;

  static const Set<String> _ownerExclusivePermissions = {
    AppPermissions.customersDelete,
    AppPermissions.backupsRestore,
    AppPermissions.settingsManage,
  };

  bool hasPermission(String permission) {
    if (role == AppRole.owner) return true;
    if (_ownerExclusivePermissions.contains(permission)) return false;

    if (customOverrides.containsKey(permission)) {
      return customOverrides[permission]!;
    }
    return AppPermissions.defaultRoleMatrix[role]?.contains(permission) ?? false;
  }

  void requirePermission(String permission, {String? actionDescription}) {
    if (!hasPermission(permission)) {
      final desc = actionDescription ?? permission;
      throw PermissionDeniedException(
        'Role "${role.label}" does not have permission to perform: $desc',
        requiredPermission: permission,
      );
    }
  }
}
