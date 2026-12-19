// Copyright (c) 2026 Mostakim. All Rights Reserved.
// Proprietary and confidential.

import 'dart:io';

import 'package:billmaster_pro/core/database/app_database.dart';
import 'package:billmaster_pro/core/l10n/app_localizations.dart';
import 'package:billmaster_pro/core/security/rbac.dart';
import 'package:billmaster_pro/shared/providers/app_providers.dart';
import 'package:billmaster_pro/shared/themes/app_theme.dart';
import 'package:billmaster_pro/shared/widgets/common_widgets.dart';
import 'package:drift/drift.dart' show OrderingTerm;
import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

class BackupScreen extends ConsumerStatefulWidget {
  const BackupScreen({super.key});

  @override
  ConsumerState<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends ConsumerState<BackupScreen> {
  bool _busy = false;

  Future<List<BackupLog>> _loadLogs(String orgId) {
    final db = ref.read(appDatabaseProvider);
    return (db.select(db.backupLogs)
          ..where((t) => t.organizationId.equals(orgId))
          ..orderBy([(t) => OrderingTerm.desc(t.createdAt)]))
        .get();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final session = ref.watch(sessionControllerProvider).valueOrNull;
    if (session == null) return const SizedBox.shrink();

    final canBackup = session.rbac.hasPermission(AppPermissions.backupsManage);
    final canRestore = session.rbac.hasPermission(AppPermissions.backupsRestore);

    return Scaffold(
      appBar: AppBar(title: Text(s.backupRestore)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      Icon(Icons.shield_outlined, color: AppColors.cyanAccent),
                      SizedBox(width: 8),
                      Text(
                        'AES-256-GCM Encrypted Backups',
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'All backups are encrypted with PBKDF2-HMAC-SHA256 + AES-256-GCM and signed with a SHA-256 integrity hash. Restore is restricted to Organization Owners.',
                    style: TextStyle(fontSize: 12.5, color: AppColors.slateText),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: _busy || !canBackup
                              ? null
                              : () => _createBackupFlow(context),
                          icon: const Icon(Icons.backup_rounded, size: 18),
                          label: const Text('Create Encrypted Backup'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _busy || !canRestore
                              ? null
                              : () => _restoreBackupFlow(context),
                          icon: const Icon(Icons.restore_page_rounded, size: 18),
                          label: Text(
                            canRestore
                                ? 'Verify & Restore Backup (Owner)'
                                : 'Restore (Owner Only)',
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 18),
          const SectionHeader(title: 'Backup & Restore History'),
          FutureBuilder<List<BackupLog>>(
            future: _loadLogs(session.organization.id),
            builder: (context, snap) {
              if (snap.connectionState == ConnectionState.waiting) {
                return const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: CircularProgressIndicator()),
                );
              }
              final logs = snap.data ?? const [];
              if (logs.isEmpty) {
                return const Card(
                  child: Padding(
                    padding: EdgeInsets.all(16),
                    child: Text('No backups created yet.'),
                  ),
                );
              }
              return Column(
                children: logs
                    .map((log) => Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: Card(
                            child: ListTile(
                              leading: Icon(
                                log.backupType == 'restore'
                                    ? Icons.restore_rounded
                                    : Icons.enhanced_encryption_rounded,
                                color: AppColors.cyanAccent,
                              ),
                              title: Text(
                                '${log.backupType.toUpperCase()} • ${(log.fileSizeBytes / 1024).toStringAsFixed(1)} KB',
                                style: const TextStyle(fontWeight: FontWeight.w700),
                              ),
                              subtitle: Text(
                                '${log.encryptionAlgorithm} • SHA-256: ${log.checksumSha256.substring(0, 14)}...\n${DateFormat('dd MMM yyyy, hh:mm a').format(log.createdAt.toLocal())}',
                                style: const TextStyle(fontSize: 11.5),
                              ),
                              isThreeLine: true,
                              trailing: StatusBadge(
                                label: log.status.toUpperCase(),
                                color: AppColors.statusPaid,
                                compact: true,
                              ),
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

  Future<void> _createBackupFlow(BuildContext context) async {
    final passCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Encrypt Backup'),
        content: TextField(
          controller: passCtrl,
          obscureText: true,
          decoration: const InputDecoration(
            labelText: 'Encryption Passphrase (min 6 chars) *',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Create Backup'),
          ),
        ],
      ),
    );

    if (ok != true) return;
    setState(() => _busy = true);
    try {
      final session = ref.read(sessionControllerProvider).valueOrNull!;
      final artifact = await ref.read(backupEngineProvider).createEncryptedBackup(
            organizationId: session.organization.id,
            passphrase: passCtrl.text,
            actorId: session.profile.id,
            rbac: session.rbac,
          );
      final dir = await getApplicationDocumentsDirectory();
      final outPath = p.join(dir.path, artifact.fileName);
      await File(outPath).writeAsBytes(artifact.bytes);
      await Share.shareXFiles([XFile(outPath)], subject: 'Ghost Encrypted Backup');
      if (context.mounted) {
        showAppSnackBar(
          context,
          'Encrypted backup saved (${artifact.fileName}) • SHA-256 verified.',
        );
      }
      setState(() {});
    } catch (e) {
      if (context.mounted) showAppSnackBar(context, e.toString(), isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _restoreBackupFlow(BuildContext context) async {
    final picked = await FilePicker.platform.pickFiles(type: FileType.any);
    if (picked == null || picked.files.single.path == null) return;

    final passCtrl = TextEditingController();
    if (!context.mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Verify & Restore Backup'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Restoring replaces current organization records with the verified snapshot inside an atomic database transaction.',
              style: TextStyle(fontSize: 13),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: passCtrl,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Backup Passphrase *'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.statusDue,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Verify & Restore'),
          ),
        ],
      ),
    );
    if (ok != true) return;

    setState(() => _busy = true);
    try {
      final bytes = await File(picked.files.single.path!).readAsBytes();
      final session = ref.read(sessionControllerProvider).valueOrNull!;
      final verified = await ref.read(backupEngineProvider).restoreEncryptedBackup(
            organizationId: session.organization.id,
            encryptedBytes: bytes,
            passphrase: passCtrl.text,
            actorId: session.profile.id,
            rbac: session.rbac,
          );
      ref.read(dataRefreshTickProvider.notifier).state++;
      if (context.mounted) {
        showAppSnackBar(
          context,
          'Backup verified & restored (SHA-256: ${verified.checksumSha256.substring(0, 12)}...).',
        );
      }
      setState(() {});
    } catch (e) {
      if (context.mounted) showAppSnackBar(context, e.toString(), isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
}
