// Copyright (c) 2026 Mostakim. All Rights Reserved.
// Proprietary and confidential.

import 'package:billmaster_pro/core/l10n/app_localizations.dart';
import 'package:billmaster_pro/core/security/rbac.dart';
import 'package:billmaster_pro/core/utils/validators.dart';
import 'package:billmaster_pro/features/staff/data/staff_repository.dart';
import 'package:billmaster_pro/shared/providers/app_providers.dart';
import 'package:billmaster_pro/shared/themes/app_theme.dart';
import 'package:billmaster_pro/shared/widgets/common_widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class StaffScreen extends ConsumerStatefulWidget {
  const StaffScreen({super.key});

  @override
  ConsumerState<StaffScreen> createState() => _StaffScreenState();
}

class _StaffScreenState extends ConsumerState<StaffScreen> {
  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final session = ref.watch(sessionControllerProvider).valueOrNull;
    if (session == null) return const SizedBox.shrink();

    final canManage = session.rbac.hasPermission(AppPermissions.staffManage);
    final canManageRoles = session.rbac.hasPermission(AppPermissions.staffManageRoles);

    return Scaffold(
      appBar: AppBar(
        title: Text(s.staff),
        actions: [
          if (canManageRoles)
            TextButton.icon(
              style: TextButton.styleFrom(foregroundColor: AppColors.cyanSoft),
              icon: const Icon(Icons.security_rounded, size: 18),
              label: const Text('Permissions'),
              onPressed: () => _openPermissionsMatrixSheet(context),
            ),
        ],
      ),
      floatingActionButton: canManage
          ? FloatingActionButton.extended(
              onPressed: () => _openAddStaffDialog(context),
              icon: const Icon(Icons.person_add_alt_1_rounded),
              label: const Text('Add Staff'),
            )
          : null,
      body: FutureBuilder<List<StaffMemberView>>(
        future: ref.read(staffRepositoryProvider).listMembers(session.organization.id),
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting) {
            return const SkeletonListLoader();
          }
          if (snap.hasError) {
            return ErrorRetryView(
              error: snap.error!,
              onRetry: () => setState(() {}),
            );
          }
          final members = snap.data ?? const [];

          return ListView.separated(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 90),
            itemCount: members.length,
            separatorBuilder: (_, _) => const SizedBox(height: 10),
            itemBuilder: (ctx, i) {
              final item = members[i];
              final role = AppRole.fromCode(item.member.roleCode);
              final isActive = item.member.status == 'active';

              return Card(
                child: ListTile(
                  leading: CircleAvatar(
                    backgroundColor: AppColors.bluePrimary.withValues(alpha: 0.16),
                    child: Text(
                      item.profile.fullName.isEmpty
                          ? 'U'
                          : item.profile.fullName[0].toUpperCase(),
                      style: const TextStyle(
                        color: AppColors.cyanAccent,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  title: Text(
                    item.profile.fullName,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(
                    '${item.profile.email}\nRole: ${role.label} • Status: ${item.member.status.toUpperCase()}',
                    style: const TextStyle(fontSize: 12),
                  ),
                  isThreeLine: true,
                  trailing: canManage && item.profile.id != session.profile.id
                      ? PopupMenuButton<String>(
                          onSelected: (val) async {
                            try {
                              if (val == 'suspend' || val == 'activate') {
                                await ref
                                    .read(staffRepositoryProvider)
                                    .updateMemberRoleAndStatus(
                                      organizationId: session.organization.id,
                                      memberId: item.member.id,
                                      newRole: role,
                                      status: val == 'suspend' ? 'suspended' : 'active',
                                      actorId: session.profile.id,
                                      rbac: session.rbac,
                                    );
                              } else {
                                await ref
                                    .read(staffRepositoryProvider)
                                    .updateMemberRoleAndStatus(
                                      organizationId: session.organization.id,
                                      memberId: item.member.id,
                                      newRole: AppRole.fromCode(val),
                                      status: item.member.status,
                                      actorId: session.profile.id,
                                      rbac: session.rbac,
                                    );
                              }
                              setState(() {});
                              if (context.mounted) {
                                showAppSnackBar(context, 'Staff updated.');
                              }
                            } catch (e) {
                              if (context.mounted) {
                                showAppSnackBar(context, e.toString(), isError: true);
                              }
                            }
                          },
                          itemBuilder: (_) => [
                            for (final r in AppRole.values)
                              if (r != AppRole.owner || session.rbac.role == AppRole.owner)
                                PopupMenuItem(
                                  value: r.code,
                                  child: Text('Set Role: ${r.label}'),
                                ),
                            const PopupMenuDivider(),
                            PopupMenuItem(
                              value: isActive ? 'suspend' : 'activate',
                              child: Text(isActive ? 'Suspend Staff' : 'Activate Staff'),
                            ),
                          ],
                        )
                      : StatusBadge(
                          label: role.label.toUpperCase(),
                          color: AppColors.cyanAccent,
                          compact: true,
                        ),
                ),
              );
            },
          );
        },
      ),
    );
  }

  Future<void> _openAddStaffDialog(BuildContext context) async {
    final session = ref.read(sessionControllerProvider).valueOrNull!;
    final formKey = GlobalKey<FormState>();
    final nameCtrl = TextEditingController();
    final emailCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    AppRole role = AppRole.collector;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDState) => AlertDialog(
          title: const Text('Add Admin / Staff Member'),
          content: Form(
            key: formKey,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextFormField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(labelText: 'Full Name *'),
                    validator: (v) => Validators.requiredText(v, fieldName: 'Full name'),
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: emailCtrl,
                    keyboardType: TextInputType.emailAddress,
                    decoration: const InputDecoration(labelText: 'Email *'),
                    validator: Validators.email,
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: phoneCtrl,
                    keyboardType: TextInputType.phone,
                    decoration: const InputDecoration(labelText: 'Phone'),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<AppRole>(
                    initialValue: role,
                    decoration: const InputDecoration(labelText: 'Role'),
                    items: AppRole.values
                        .where((r) =>
                            r != AppRole.owner || session.rbac.role == AppRole.owner)
                        .map((r) => DropdownMenuItem(value: r, child: Text(r.label)))
                        .toList(),
                    onChanged: (v) => setDState(() => role = v ?? AppRole.collector),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                if (formKey.currentState!.validate()) {
                  Navigator.of(ctx).pop(true);
                }
              },
              child: const Text('Add Staff'),
            ),
          ],
        ),
      ),
    );

    if (ok != true) return;
    try {
      await ref.read(staffRepositoryProvider).addStaffMember(
            organizationId: session.organization.id,
            fullName: nameCtrl.text,
            email: emailCtrl.text,
            phone: phoneCtrl.text,
            role: role,
            actorId: session.profile.id,
            rbac: session.rbac,
          );
      setState(() {});
      if (context.mounted) showAppSnackBar(context, 'Staff member added.');
    } catch (e) {
      if (context.mounted) showAppSnackBar(context, e.toString(), isError: true);
    }
  }

  Future<void> _openPermissionsMatrixSheet(BuildContext context) async {
    final session = ref.read(sessionControllerProvider).valueOrNull!;
    AppRole selectedRole = AppRole.collector;
    Map<String, bool> overrides = await ref
        .read(authRepositoryProvider)
        .loadRolePermissionOverrides(
          organizationId: session.organization.id,
          roleCode: selectedRole.code,
        );

    if (!context.mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setMState) {
          final guard = RbacGuard(role: selectedRole, customOverrides: overrides);
          return SizedBox(
            height: MediaQuery.of(ctx).size.height * 0.78,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Configurable Role Permissions',
                    style: Theme.of(ctx)
                        .textTheme
                        .titleLarge
                        ?.copyWith(fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<AppRole>(
                    initialValue: selectedRole,
                    decoration: const InputDecoration(labelText: 'Select Role'),
                    items: const [
                      AppRole.admin,
                      AppRole.manager,
                      AppRole.collector,
                      AppRole.viewer,
                    ]
                        .map((r) => DropdownMenuItem(value: r, child: Text(r.label)))
                        .toList(),
                    onChanged: (r) async {
                      if (r == null) return;
                      final loaded = await ref
                          .read(authRepositoryProvider)
                          .loadRolePermissionOverrides(
                            organizationId: session.organization.id,
                            roleCode: r.code,
                          );
                      setMState(() {
                        selectedRole = r;
                        overrides = loaded;
                      });
                    },
                  ),
                  const SizedBox(height: 10),
                  Expanded(
                    child: ListView(
                      children: AppPermissions.all.map((perm) {
                        final ownerOnly = perm == AppPermissions.customersDelete ||
                            perm == AppPermissions.backupsRestore ||
                            perm == AppPermissions.settingsManage;
                        return SwitchListTile(
                          title: Text(perm),
                          subtitle: ownerOnly
                              ? const Text('Owner-exclusive (locked by backend RLS)')
                              : null,
                          value: guard.hasPermission(perm),
                          onChanged: ownerOnly
                              ? null
                              : (val) async {
                                  await ref
                                      .read(staffRepositoryProvider)
                                      .setRolePermissionOverride(
                                        organizationId: session.organization.id,
                                        role: selectedRole,
                                        permissionCode: perm,
                                        granted: val,
                                        actorId: session.profile.id,
                                        rbac: session.rbac,
                                      );
                                  setMState(() {
                                    overrides = {...overrides, perm: val};
                                  });
                                },
                        );
                      }).toList(),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
