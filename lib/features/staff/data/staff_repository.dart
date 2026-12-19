// Copyright (c) 2026 Mostakim. All Rights Reserved.
// Proprietary and confidential.

import 'package:billmaster_pro/core/database/app_database.dart';
import 'package:billmaster_pro/core/errors/app_exception.dart';
import 'package:billmaster_pro/core/security/rbac.dart';
import 'package:billmaster_pro/core/utils/billing_clock.dart';
import 'package:billmaster_pro/core/utils/id_generator.dart';
import 'package:billmaster_pro/core/utils/validators.dart';
import 'package:drift/drift.dart';

class StaffMemberView {
  const StaffMemberView({
    required this.member,
    required this.profile,
  });

  final OrganizationMember member;
  final Profile profile;
}

class StaffRepository {
  StaffRepository(this.db, {BillingClock? clock})
      : clock = clock ?? BillingClock();

  final AppDatabase db;
  final BillingClock clock;

  Future<List<StaffMemberView>> listMembers(String organizationId) async {
    final members = await (db.select(db.organizationMembers)
          ..where((t) =>
              t.organizationId.equals(organizationId) & t.deletedAt.isNull())
          ..orderBy([(t) => OrderingTerm.asc(t.joinedAt)]))
        .get();
    final profiles = await db.select(db.profiles).get();
    final profileMap = {for (final p in profiles) p.id: p};

    return members
        .where((m) => profileMap.containsKey(m.userId))
        .map((m) => StaffMemberView(member: m, profile: profileMap[m.userId]!))
        .toList();
  }

  Future<StaffMemberView> addStaffMember({
    required String organizationId,
    required String fullName,
    required String email,
    String? phone,
    required AppRole role,
    required String actorId,
    required RbacGuard rbac,
  }) async {
    rbac.requirePermission(
      AppPermissions.staffManage,
      actionDescription: 'add staff member',
    );
    if (role == AppRole.owner && rbac.role != AppRole.owner) {
      throw const PermissionDeniedException('Only an Owner can assign Owner role.');
    }
    final nameErr = Validators.requiredText(fullName, fieldName: 'Full name');
    if (nameErr != null) throw ValidationException(nameErr);
    final emailErr = Validators.email(email);
    if (emailErr != null) throw ValidationException(emailErr);

    final normalizedEmail = email.trim().toLowerCase();

    return db.transaction(() async {
      var profile = await (db.select(db.profiles)
            ..where((t) => t.email.equals(normalizedEmail)))
          .getSingleOrNull();
      if (profile == null) {
        final uid = IdGenerator.uuid();
        await db.into(db.profiles).insert(
              ProfilesCompanion.insert(
                id: uid,
                email: normalizedEmail,
                fullName: fullName.trim(),
                phone: Value(phone?.trim()),
              ),
            );
        profile = await (db.select(db.profiles)..where((t) => t.id.equals(uid)))
            .getSingle();
      }

      final existingMember = await (db.select(db.organizationMembers)
            ..where((t) =>
                t.organizationId.equals(organizationId) &
                t.userId.equals(profile!.id)))
          .getSingleOrNull();
      if (existingMember != null && existingMember.deletedAt == null) {
        throw const ValidationException(
          'This user is already a member of the organization.',
        );
      }

      final roleRow = await (db.select(db.roles)
            ..where((t) =>
                t.organizationId.isNull() & t.code.equals(role.code)))
          .getSingle();

      final memberId = IdGenerator.uuid();
      await db.into(db.organizationMembers).insert(
            OrganizationMembersCompanion.insert(
              id: memberId,
              organizationId: organizationId,
              userId: profile.id,
              roleId: roleRow.id,
              roleCode: role.code,
              status: const Value('active'),
              invitedBy: Value(actorId),
            ),
            mode: InsertMode.insertOrReplace,
          );

      await db.writeAuditLog(
        organizationId: organizationId,
        actorId: actorId,
        actorRole: rbac.role.code,
        action: 'staff.added',
        entityType: 'organization_member',
        entityId: memberId,
        afterData: {
          'email': normalizedEmail,
          'full_name': fullName.trim(),
          'role': role.code,
        },
      );

      final member = await (db.select(db.organizationMembers)
            ..where((t) => t.id.equals(memberId)))
          .getSingle();
      return StaffMemberView(member: member, profile: profile);
    });
  }

  Future<void> updateMemberRoleAndStatus({
    required String organizationId,
    required String memberId,
    required AppRole newRole,
    required String status,
    required String actorId,
    required RbacGuard rbac,
  }) async {
    rbac.requirePermission(
      AppPermissions.staffManage,
      actionDescription: 'update staff role/status',
    );
    if (newRole == AppRole.owner && rbac.role != AppRole.owner) {
      throw const PermissionDeniedException('Only an Owner can assign Owner role.');
    }

    await db.transaction(() async {
      final existing = await (db.select(db.organizationMembers)
            ..where((t) =>
                t.id.equals(memberId) & t.organizationId.equals(organizationId)))
          .getSingleOrNull();
      if (existing == null) throw NotFoundException('Staff member not found.');
      if (existing.roleCode == AppRole.owner.code && rbac.role != AppRole.owner) {
        throw const PermissionDeniedException('Cannot modify an Owner account.');
      }

      final roleRow = await (db.select(db.roles)
            ..where((t) =>
                t.organizationId.isNull() & t.code.equals(newRole.code)))
          .getSingle();

      await (db.update(db.organizationMembers)
            ..where((t) => t.id.equals(memberId)))
          .write(
        OrganizationMembersCompanion(
          roleId: Value(roleRow.id),
          roleCode: Value(newRole.code),
          status: Value(status),
          updatedAt: Value(clock.nowUtc()),
        ),
      );

      await db.writeAuditLog(
        organizationId: organizationId,
        actorId: actorId,
        actorRole: rbac.role.code,
        action: 'staff.role_updated',
        entityType: 'organization_member',
        entityId: memberId,
        beforeData: {'role': existing.roleCode, 'status': existing.status},
        afterData: {'role': newRole.code, 'status': status},
      );
    });
  }

  Future<void> setRolePermissionOverride({
    required String organizationId,
    required AppRole role,
    required String permissionCode,
    required bool granted,
    required String actorId,
    required RbacGuard rbac,
  }) async {
    rbac.requirePermission(
      AppPermissions.staffManageRoles,
      actionDescription: 'configure role permissions',
    );
    await db.transaction(() async {
      var orgRole = await (db.select(db.roles)
            ..where((t) =>
                t.organizationId.equals(organizationId) &
                t.code.equals(role.code)))
          .getSingleOrNull();
      if (orgRole == null) {
        final roleId = IdGenerator.uuid();
        await db.into(db.roles).insert(
              RolesCompanion.insert(
                id: roleId,
                organizationId: Value(organizationId),
                code: role.code,
                name: role.label,
                isSystem: const Value(false),
              ),
            );
        orgRole = await (db.select(db.roles)..where((t) => t.id.equals(roleId)))
            .getSingle();
      }

      final perm = await (db.select(db.permissions)
            ..where((t) => t.code.equals(permissionCode)))
          .getSingle();

      final existingRp = await (db.select(db.rolePermissions)
            ..where((t) =>
                t.roleId.equals(orgRole!.id) & t.permissionId.equals(perm.id)))
          .getSingleOrNull();

      if (existingRp == null) {
        await db.into(db.rolePermissions).insert(
              RolePermissionsCompanion.insert(
                id: IdGenerator.uuid(),
                organizationId: Value(organizationId),
                roleId: orgRole.id,
                permissionId: perm.id,
                granted: Value(granted),
              ),
            );
      } else {
        await (db.update(db.rolePermissions)
              ..where((t) => t.id.equals(existingRp.id)))
            .write(
          RolePermissionsCompanion(
            granted: Value(granted),
            updatedAt: Value(clock.nowUtc()),
          ),
        );
      }

      await db.writeAuditLog(
        organizationId: organizationId,
        actorId: actorId,
        actorRole: rbac.role.code,
        action: 'rbac.permission_updated',
        entityType: 'role_permission',
        entityId: '${role.code}:$permissionCode',
        afterData: {'granted': granted},
      );
    });
  }

  Future<List<AuditLog>> listAuditLogs(
    String organizationId, {
    int limit = 100,
    required RbacGuard rbac,
  }) async {
    rbac.requirePermission(
      AppPermissions.auditView,
      actionDescription: 'view audit logs',
    );
    return (db.select(db.auditLogs)
          ..where((t) => t.organizationId.equals(organizationId))
          ..orderBy([(t) => OrderingTerm.desc(t.createdAt)])
          ..limit(limit))
        .get();
  }

  Future<List<Device>> listDevices(String organizationId) {
    return (db.select(db.devices)
          ..where((t) => t.organizationId.equals(organizationId))
          ..orderBy([(t) => OrderingTerm.desc(t.lastSeenAt)]))
        .get();
  }

  Future<void> revokeDevice({
    required String organizationId,
    required String deviceId,
    required String actorId,
    required RbacGuard rbac,
  }) async {
    await (db.update(db.devices)
          ..where((t) =>
              t.id.equals(deviceId) & t.organizationId.equals(organizationId)))
        .write(
      DevicesCompanion(
        isTrusted: const Value(false),
        revokedAt: Value(clock.nowUtc()),
        updatedAt: Value(clock.nowUtc()),
      ),
    );
    await db.writeAuditLog(
      organizationId: organizationId,
      actorId: actorId,
      actorRole: rbac.role.code,
      action: 'device.revoked',
      entityType: 'device',
      entityId: deviceId,
    );
  }
}
