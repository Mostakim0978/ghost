// Copyright (c) 2026 Mostakim. All Rights Reserved.
// Proprietary and confidential.

import 'package:billmaster_pro/core/l10n/app_localizations.dart';
import 'package:billmaster_pro/core/utils/validators.dart';
import 'package:billmaster_pro/shared/providers/app_providers.dart';
import 'package:billmaster_pro/shared/themes/app_theme.dart';
import 'package:billmaster_pro/shared/widgets/common_widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class OrganizationsScreen extends ConsumerWidget {
  const OrganizationsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = AppStrings.of(context);
    final session = ref.watch(sessionControllerProvider).valueOrNull;
    if (session == null) return const SizedBox.shrink();

    return Scaffold(
      appBar: AppBar(title: Text(s.organizations)),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _createOrgDialog(context, ref),
        icon: const Icon(Icons.add_business_rounded),
        label: const Text('New Organization'),
      ),
      body: ListView.separated(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 90),
        itemCount: session.organizations.length,
        separatorBuilder: (_, _) => const SizedBox(height: 10),
        itemBuilder: (ctx, i) {
          final org = session.organizations[i];
          final active = org.id == session.organization.id;
          return Card(
            child: ListTile(
              leading: CircleAvatar(
                backgroundColor:
                    (active ? AppColors.cyanAccent : AppColors.bluePrimary)
                        .withValues(alpha: 0.16),
                child: Icon(
                  Icons.business_rounded,
                  color: active ? AppColors.cyanAccent : AppColors.blueLight,
                ),
              ),
              title: Text(
                org.name,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: Text(
                '${org.currencyCode} (${org.currencySymbol}) • ${org.timezone} • Prefix: ${org.customerIdPrefix}/${org.invoiceIdPrefix}',
                style: const TextStyle(fontSize: 12),
              ),
              trailing: active
                  ? const StatusBadge(
                      label: 'ACTIVE',
                      color: AppColors.statusPaid,
                      compact: true,
                    )
                  : TextButton(
                      onPressed: () async {
                        await ref
                            .read(sessionControllerProvider.notifier)
                            .switchOrganization(org.id);
                        ref.read(dataRefreshTickProvider.notifier).state++;
                        if (context.mounted) {
                          showAppSnackBar(context, 'Switched to ${org.name}');
                        }
                      },
                      child: const Text('Switch'),
                    ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _createOrgDialog(BuildContext context, WidgetRef ref) async {
    final formKey = GlobalKey<FormState>();
    final nameCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final addressCtrl = TextEditingController();

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Create New Organization'),
        content: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: nameCtrl,
                decoration: const InputDecoration(labelText: 'Organization Name *'),
                validator: (v) =>
                    Validators.requiredText(v, fieldName: 'Organization name'),
              ),
              const SizedBox(height: 10),
              TextFormField(
                controller: phoneCtrl,
                decoration: const InputDecoration(labelText: 'Phone'),
              ),
              const SizedBox(height: 10),
              TextFormField(
                controller: addressCtrl,
                decoration: const InputDecoration(labelText: 'Address'),
              ),
            ],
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
            child: const Text('Create'),
          ),
        ],
      ),
    );

    if (ok != true) return;
    await ref.read(sessionControllerProvider.notifier).createOrganization(
          name: nameCtrl.text,
          phone: phoneCtrl.text,
          address: addressCtrl.text,
        );
    ref.read(dataRefreshTickProvider.notifier).state++;
    if (context.mounted) {
      showAppSnackBar(context, 'Organization created with strict data isolation.');
    }
  }
}
