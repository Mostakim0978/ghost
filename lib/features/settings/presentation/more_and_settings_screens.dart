// Copyright (c) 2026 Mostakim. All Rights Reserved.

import 'package:billmaster_pro/core/branding/app_brand.dart';
import 'package:billmaster_pro/core/database/app_database.dart';
import 'package:billmaster_pro/core/l10n/app_localizations.dart';
import 'package:billmaster_pro/core/security/rbac.dart';
import 'package:billmaster_pro/core/sync/sync_engine.dart';
import 'package:billmaster_pro/features/backups/presentation/backup_screen.dart';
import 'package:billmaster_pro/features/expenses/presentation/expenses_screen.dart';
import 'package:billmaster_pro/features/notifications/presentation/notifications_screen.dart';
import 'package:billmaster_pro/features/organizations/presentation/organizations_screen.dart';
import 'package:billmaster_pro/features/reports/presentation/reports_screen.dart';
import 'package:billmaster_pro/features/services/presentation/services_screen.dart';
import 'package:billmaster_pro/features/staff/presentation/staff_screen.dart';
import 'package:billmaster_pro/shared/providers/app_providers.dart';
import 'package:billmaster_pro/shared/themes/app_theme.dart';
import 'package:billmaster_pro/shared/widgets/common_widgets.dart';
import 'package:drift/drift.dart' show OrderingTerm;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

class MoreHubScreen extends ConsumerWidget {
  const MoreHubScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = AppStrings.of(context);
    final session = ref.watch(sessionControllerProvider).valueOrNull;
    final syncSummary = ref.watch(syncQueueSummaryProvider).valueOrNull;
    if (session == null) return const SizedBox.shrink();

    void push(Widget page) {
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
    }

    return Scaffold(
      appBar: AppBar(title: Text(s.navMore)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // Organization & User Header Card
          Card(
            child: ListTile(
              contentPadding: const EdgeInsets.all(14),
              leading: CircleAvatar(
                radius: 24,
                backgroundColor: AppColors.bluePrimary.withValues(alpha: 0.18),
                child: const Icon(Icons.business_rounded, color: AppColors.cyanAccent),
              ),
              title: Text(
                session.organization.name,
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
              subtitle: Text(
                '${session.profile.fullName} (${session.profile.email})\nRole: ${session.member.roleCode.toUpperCase()}',
              ),
              isThreeLine: true,
              trailing: TextButton(
                onPressed: () => push(const OrganizationsScreen()),
                child: const Text('Switch'),
              ),
            ),
          ),
          const SizedBox(height: 16),

          const SectionHeader(title: 'Operations & Finance'),
          _HubTile(
            icon: Icons.wifi_tethering_rounded,
            title: s.services,
            subtitle: 'WiFi, Dish/DTH, Internet packages & custom services',
            onTap: () => push(const ServicesScreen()),
          ),
          _HubTile(
            icon: Icons.trending_down_rounded,
            title: s.expenses,
            subtitle: 'Track operational costs, vendors & categories',
            onTap: () => push(const ExpensesScreen()),
          ),
          _HubTile(
            icon: Icons.bar_chart_rounded,
            title: s.reports,
            subtitle: '9 financial & staff reports with PDF & Excel export',
            onTap: () => push(const ReportsScreen()),
          ),
          _HubTile(
            icon: Icons.notifications_active_outlined,
            title: s.notifications,
            subtitle: 'Due reminders, overdue alerts & FCM inbox',
            onTap: () => push(const NotificationsScreen()),
          ),
          const SizedBox(height: 16),

          const SectionHeader(title: 'Administration, Sync & Security'),
          _HubTile(
            icon: Icons.badge_outlined,
            title: s.staff,
            subtitle: 'Owner, Admin, Manager, Collector & Viewer permissions',
            onTap: () => push(const StaffScreen()),
          ),
          _HubTile(
            icon: Icons.business_center_outlined,
            title: s.organizations,
            subtitle: 'Multi-organization workspaces with isolated data',
            onTap: () => push(const OrganizationsScreen()),
          ),
          _HubTile(
            icon: Icons.sync_rounded,
            title: s.syncCenter,
            subtitle: syncSummary == null
                ? 'Offline queue & conflict resolution'
                : '${syncSummary.pendingCount} pending • ${syncSummary.failedCount} failed • ${syncSummary.conflictCount} conflicts',
            onTap: () => push(const SyncCenterScreen()),
          ),
          _HubTile(
            icon: Icons.enhanced_encryption_outlined,
            title: s.backupRestore,
            subtitle: 'AES-256-GCM encrypted backup & Owner-only restore',
            onTap: () => push(const BackupScreen()),
          ),
          if (session.rbac.hasPermission(AppPermissions.auditView))
            _HubTile(
              icon: Icons.history_edu_rounded,
              title: s.auditLogs,
              subtitle: 'Immutable audit trail, login history & device revocation',
              onTap: () => push(const AuditLogsScreen()),
            ),
          _HubTile(
            icon: Icons.settings_outlined,
            title: s.settings,
            subtitle: 'Dark/Light theme, English/Bengali & billing configuration',
            onTap: () => push(const SettingsScreen()),
          ),
          const SizedBox(height: 16),
          const Center(
            child: Column(
              children: [
                Text(
                  '${AppBrand.appName} v${AppBrand.appVersion}',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12),
                ),
                SizedBox(height: 2),
                Text(
                  AppBrand.copyrightNotice,
                  style: TextStyle(fontSize: 11, color: AppColors.slateText),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}

class _HubTile extends StatelessWidget {
  const _HubTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Card(
        child: ListTile(
          leading: Container(
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(
              color: AppColors.cyanAccent.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, color: AppColors.cyanAccent, size: 20),
          ),
          title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Text(subtitle, style: const TextStyle(fontSize: 12)),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: onTap,
        ),
      ),
    );
  }
}

class SyncCenterScreen extends ConsumerStatefulWidget {
  const SyncCenterScreen({super.key});

  @override
  ConsumerState<SyncCenterScreen> createState() => _SyncCenterScreenState();
}

class _SyncCenterScreenState extends ConsumerState<SyncCenterScreen> {
  bool _syncing = false;

  Future<List<SyncQueueData>> _loadQueue(String orgId) {
    final db = ref.read(appDatabaseProvider);
    return (db.select(db.syncQueue)
          ..where((t) => t.organizationId.equals(orgId))
          ..orderBy([(t) => OrderingTerm.desc(t.createdAt)])
          ..limit(100))
        .get();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final session = ref.watch(sessionControllerProvider).valueOrNull;
    final summary = ref.watch(syncQueueSummaryProvider).valueOrNull;
    final online = ref.watch(onlineStatusProvider).valueOrNull ?? false;
    if (session == null) return const SizedBox.shrink();

    return Scaffold(
      appBar: AppBar(title: Text(s.syncCenter)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        online ? Icons.cloud_done_rounded : Icons.cloud_off_rounded,
                        color: online ? AppColors.statusPaid : AppColors.statusPartial,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        online ? 'Connected — Ready to Sync' : 'Offline Mode — All Writes Safe Locally',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (summary != null)
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        _SyncCount('Pending', summary.pendingCount, AppColors.cyanAccent),
                        _SyncCount('Synced', summary.syncedCount, AppColors.statusPaid),
                        _SyncCount('Failed', summary.failedCount, AppColors.statusDue),
                        _SyncCount('Conflict', summary.conflictCount, AppColors.statusPartial),
                      ],
                    ),
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: _syncing
                          ? null
                          : () async {
                              setState(() => _syncing = true);
                              try {
                                final report = await ref
                                    .read(syncEngineProvider)
                                    .syncPending(
                                      organizationId: session.organization.id,
                                      forceRetryNow: true,
                                    );
                                ref.read(dataRefreshTickProvider.notifier).state++;
                                if (context.mounted) {
                                  showAppSnackBar(
                                    context,
                                    report.skippedOffline
                                        ? 'Offline or Supabase not bound yet. All records remain safely persisted.'
                                        : 'Synced ${report.synced}, failed ${report.failed}, conflicts ${report.conflicts}.',
                                  );
                                }
                              } finally {
                                if (mounted) setState(() => _syncing = false);
                              }
                            },
                      icon: const Icon(Icons.sync_rounded),
                      label: Text(_syncing ? 'Synchronizing...' : s.syncNow),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          const SectionHeader(title: 'Persistent Synchronization Queue'),
          FutureBuilder<List<SyncQueueData>>(
            future: _loadQueue(session.organization.id),
            builder: (context, snap) {
              final items = snap.data ?? const [];
              if (items.isEmpty) {
                return const Card(
                  child: Padding(
                    padding: EdgeInsets.all(16),
                    child: Text('No queued operations.'),
                  ),
                );
              }
              return Column(
                children: items
                    .map((item) => Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Card(
                            child: ListTile(
                              title: Text(
                                '${item.entityType.toUpperCase()} • ${item.operation.toUpperCase()}',
                                style: const TextStyle(fontWeight: FontWeight.w700),
                              ),
                              subtitle: Text(
                                'Key: ${item.idempotencyKey}\nRetries: ${item.retryCount}${item.errorMessage != null ? ' • ${item.errorMessage}' : ''}',
                                style: const TextStyle(fontSize: 11.5),
                              ),
                              isThreeLine: true,
                              trailing: item.status == SyncQueueStatus.conflict
                                  ? PopupMenuButton<ConflictResolutionChoice>(
                                      child: StatusBadge.syncStatus(item.status),
                                      onSelected: (choice) async {
                                        await ref.read(syncEngineProvider).resolveConflict(
                                              queueItemId: item.id,
                                              choice: choice,
                                            );
                                        ref.read(dataRefreshTickProvider.notifier).state++;
                                        setState(() {});
                                      },
                                      itemBuilder: (_) => const [
                                        PopupMenuItem(
                                          value: ConflictResolutionChoice.keepLocal,
                                          child: Text('Keep Local & Re-sync'),
                                        ),
                                        PopupMenuItem(
                                          value: ConflictResolutionChoice.acceptServer,
                                          child: Text('Accept Server Version'),
                                        ),
                                      ],
                                    )
                                  : StatusBadge.syncStatus(item.status),
                            ),
                          ),
                        ))
                    .toList(),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _SyncCount extends StatelessWidget {
  const _SyncCount(this.label, this.count, this.color);

  final String label;
  final int count;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(
          '$count',
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: color),
        ),
        Text(label, style: const TextStyle(fontSize: 11, color: AppColors.slateText)),
      ],
    );
  }
}

class AuditLogsScreen extends ConsumerStatefulWidget {
  const AuditLogsScreen({super.key});

  @override
  ConsumerState<AuditLogsScreen> createState() => _AuditLogsScreenState();
}

class _AuditLogsScreenState extends ConsumerState<AuditLogsScreen> {
  int _tab = 0; // 0 = Audit Logs, 1 = Devices

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final session = ref.watch(sessionControllerProvider).valueOrNull;
    if (session == null) return const SizedBox.shrink();

    return Scaffold(
      appBar: AppBar(title: Text(s.auditLogs)),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: SegmentedButton<int>(
              segments: const [
                ButtonSegment(value: 0, label: Text('Audit Trail')),
                ButtonSegment(value: 1, label: Text('Devices & Sessions')),
              ],
              selected: {_tab},
              onSelectionChanged: (v) => setState(() => _tab = v.first),
            ),
          ),
          Expanded(
            child: _tab == 0
                ? FutureBuilder<List<AuditLog>>(
                    future: ref.read(staffRepositoryProvider).listAuditLogs(
                          session.organization.id,
                          rbac: session.rbac,
                        ),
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
                      final logs = snap.data ?? const [];
                      return ListView.separated(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                        itemCount: logs.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (ctx, i) {
                          final log = logs[i];
                          return Card(
                            child: ListTile(
                              leading: const Icon(Icons.verified_user_outlined,
                                  color: AppColors.cyanAccent),
                              title: Text(
                                log.action,
                                style: const TextStyle(fontWeight: FontWeight.w700),
                              ),
                              subtitle: Text(
                                '${log.entityType} (${log.entityId.length > 8 ? log.entityId.substring(0, 8) : log.entityId}) • Role: ${log.actorRole ?? '-'}\n${DateFormat('dd MMM yyyy, hh:mm:ss a').format(log.createdAt.toLocal())}',
                                style: const TextStyle(fontSize: 11.5),
                              ),
                              isThreeLine: true,
                            ),
                          );
                        },
                      );
                    },
                  )
                : FutureBuilder<List<Device>>(
                    future: ref
                        .read(staffRepositoryProvider)
                        .listDevices(session.organization.id),
                    builder: (context, snap) {
                      final devices = snap.data ?? const [];
                      return ListView.separated(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                        itemCount: devices.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (ctx, i) {
                          final d = devices[i];
                          final revoked = d.revokedAt != null;
                          return Card(
                            child: ListTile(
                              leading: Icon(
                                Icons.smartphone_rounded,
                                color: revoked
                                    ? AppColors.statusDue
                                    : AppColors.statusPaid,
                              ),
                              title: Text(d.deviceName),
                              subtitle: Text(
                                '${d.platform.toUpperCase()} • Last seen: ${DateFormat('dd MMM, hh:mm a').format(d.lastSeenAt.toLocal())}',
                                style: const TextStyle(fontSize: 12),
                              ),
                              trailing: revoked
                                  ? const StatusBadge(
                                      label: 'REVOKED',
                                      color: AppColors.statusDue,
                                      compact: true,
                                    )
                                  : TextButton(
                                      onPressed: () async {
                                        await ref
                                            .read(staffRepositoryProvider)
                                            .revokeDevice(
                                              organizationId: session.organization.id,
                                              deviceId: d.id,
                                              actorId: session.profile.id,
                                              rbac: session.rbac,
                                            );
                                        setState(() {});
                                      },
                                      child: const Text('Revoke'),
                                    ),
                            ),
                          );
                        },
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  late TextEditingController _orgNameCtrl;
  late TextEditingController _phoneCtrl;
  late TextEditingController _addressCtrl;
  late TextEditingController _cusPrefixCtrl;
  late TextEditingController _invPrefixCtrl;
  late TextEditingController _rcpPrefixCtrl;
  late TextEditingController _billDayCtrl;
  late TextEditingController _graceDaysCtrl;

  @override
  void initState() {
    super.initState();
    final org = ref.read(sessionControllerProvider).valueOrNull!.organization;
    _orgNameCtrl = TextEditingController(text: org.name);
    _phoneCtrl = TextEditingController(text: org.phone ?? '');
    _addressCtrl = TextEditingController(text: org.address ?? '');
    _cusPrefixCtrl = TextEditingController(text: org.customerIdPrefix);
    _invPrefixCtrl = TextEditingController(text: org.invoiceIdPrefix);
    _rcpPrefixCtrl = TextEditingController(text: org.receiptIdPrefix);
    _billDayCtrl = TextEditingController(text: '${org.defaultBillingDay}');
    _graceDaysCtrl = TextEditingController(text: '${org.defaultGraceDays}');
  }

  @override
  void dispose() {
    _orgNameCtrl.dispose();
    _phoneCtrl.dispose();
    _addressCtrl.dispose();
    _cusPrefixCtrl.dispose();
    _invPrefixCtrl.dispose();
    _rcpPrefixCtrl.dispose();
    _billDayCtrl.dispose();
    _graceDaysCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final session = ref.watch(sessionControllerProvider).valueOrNull;
    final themeMode = ref.watch(themeModeProvider);
    final locale = ref.watch(appLocaleProvider);
    if (session == null) return const SizedBox.shrink();

    final canManageSettings =
        session.rbac.hasPermission(AppPermissions.settingsManage);

    return Scaffold(
      appBar: AppBar(title: Text(s.settings)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const SectionHeader(title: 'Appearance & Language'),
          Card(
            child: Column(
              children: [
                SwitchListTile(
                  secondary: const Icon(Icons.dark_mode_outlined),
                  title: const Text('Premium Dark Mode'),
                  subtitle: const Text('Navy / Blue / Cyan enterprise palette'),
                  value: themeMode == ThemeMode.dark,
                  onChanged: (dark) => ref.read(themeModeProvider.notifier).state =
                      dark ? ThemeMode.dark : ThemeMode.light,
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.translate_rounded),
                  title: const Text('Application Language'),
                  subtitle: const Text('English / বাংলা (Bengali)'),
                  trailing: SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(value: 'en', label: Text('EN')),
                      ButtonSegment(value: 'bn', label: Text('বাংলা')),
                    ],
                    selected: {locale.languageCode},
                    onSelectionChanged: (v) => ref
                        .read(appLocaleProvider.notifier)
                        .state = Locale(v.first),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),

          SectionHeader(
            title: 'Organization Billing Config ${canManageSettings ? '' : '(Owner Only)'}',
          ),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: _orgNameCtrl,
                    enabled: canManageSettings,
                    decoration: const InputDecoration(labelText: 'Organization Name'),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _phoneCtrl,
                    enabled: canManageSettings,
                    decoration: const InputDecoration(labelText: 'Business Phone'),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _addressCtrl,
                    enabled: canManageSettings,
                    decoration: const InputDecoration(labelText: 'Business Address'),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _cusPrefixCtrl,
                          enabled: canManageSettings,
                          decoration: const InputDecoration(labelText: 'Customer Prefix'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: _invPrefixCtrl,
                          enabled: canManageSettings,
                          decoration: const InputDecoration(labelText: 'Invoice Prefix'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: _rcpPrefixCtrl,
                          enabled: canManageSettings,
                          decoration: const InputDecoration(labelText: 'Receipt Prefix'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _billDayCtrl,
                          enabled: canManageSettings,
                          keyboardType: TextInputType.number,
                          decoration:
                              const InputDecoration(labelText: 'Default Billing Day'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: _graceDaysCtrl,
                          enabled: canManageSettings,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(labelText: 'Due Grace Days'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  const Text(
                    'Currency: BDT (৳) • Default Billing Timezone: Asia/Dhaka',
                    style: TextStyle(fontSize: 12, color: AppColors.slateText),
                  ),
                  if (canManageSettings) ...[
                    const SizedBox(height: 14),
                    FilledButton(
                      onPressed: () async {
                        try {
                          await ref
                              .read(settingsRepositoryProvider)
                              .updateOrganizationSettings(
                                organizationId: session.organization.id,
                                name: _orgNameCtrl.text,
                                phone: _phoneCtrl.text,
                                email: session.organization.email,
                                address: _addressCtrl.text,
                                customerIdPrefix: _cusPrefixCtrl.text,
                                invoiceIdPrefix: _invPrefixCtrl.text,
                                receiptIdPrefix: _rcpPrefixCtrl.text,
                                defaultBillingDay:
                                    int.tryParse(_billDayCtrl.text) ?? 1,
                                defaultGraceDays:
                                    int.tryParse(_graceDaysCtrl.text) ?? 7,
                                timezone: 'Asia/Dhaka',
                                actorId: session.profile.id,
                                rbac: session.rbac,
                              );
                          await ref
                              .read(sessionControllerProvider.notifier)
                              .refreshSession();
                          if (context.mounted) {
                            showAppSnackBar(
                              context,
                              'Organization settings updated.',
                            );
                          }
                        } catch (e) {
                          if (context.mounted) {
                            showAppSnackBar(context, e.toString(), isError: true);
                          }
                        }
                      },
                      child: const Text('Save Organization Settings'),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 18),

          const SectionHeader(title: 'About Ghost & Legal'),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: const [
                  Text(
                    '${AppBrand.appName} v${AppBrand.appVersion}',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                  ),
                  SizedBox(height: 4),
                  Text(
                    AppBrand.tagline,
                    style: TextStyle(fontSize: 12, color: AppColors.slateText),
                  ),
                  SizedBox(height: 8),
                  Text(
                    AppBrand.copyrightNotice,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.cyanAccent,
                    ),
                  ),
                  SizedBox(height: 6),
                  Text(
                    'Proprietary software owned exclusively by Mostakim. Unauthorized copying, reverse engineering, modification, or redistribution is strictly prohibited.',
                    style: TextStyle(fontSize: 11.5, color: AppColors.slateText),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 18),

          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.statusDue,
              side: const BorderSide(color: AppColors.statusDue),
              padding: const EdgeInsets.symmetric(vertical: 14),
            ),
            icon: const Icon(Icons.logout_rounded),
            label: const Text('Sign Out'),
            onPressed: () async {
              final ok = await showConfirmDialog(
                context,
                title: 'Sign Out?',
                message: 'Your offline SQLite data and pending sync queue remain safely preserved.',
                confirmLabel: 'Sign Out',
                destructive: true,
              );
              if (!ok) return;
              await ref.read(sessionControllerProvider.notifier).signOut();
              if (context.mounted) {
                Navigator.of(context).popUntil((route) => route.isFirst);
              }
            },
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}
