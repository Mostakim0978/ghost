// Copyright (c) 2026 Mostakim. All Rights Reserved.
// Proprietary and confidential.

import 'package:billmaster_pro/core/database/app_database.dart';
import 'package:billmaster_pro/core/l10n/app_localizations.dart';
import 'package:billmaster_pro/core/security/rbac.dart';
import 'package:billmaster_pro/core/utils/money.dart';
import 'package:billmaster_pro/core/utils/validators.dart';
import 'package:billmaster_pro/shared/providers/app_providers.dart';
import 'package:billmaster_pro/shared/themes/app_theme.dart';
import 'package:billmaster_pro/shared/widgets/common_widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class ServicesScreen extends ConsumerWidget {
  const ServicesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = AppStrings.of(context);
    final session = ref.watch(sessionControllerProvider).valueOrNull;
    final servicesAsync = ref.watch(servicesStreamProvider);
    if (session == null) return const SizedBox.shrink();

    final canWrite = session.rbac.hasPermission(AppPermissions.servicesWrite);

    return Scaffold(
      appBar: AppBar(title: Text(s.services)),
      floatingActionButton: canWrite
          ? FloatingActionButton.extended(
              onPressed: () => _openServiceDialog(context, ref),
              icon: const Icon(Icons.add_rounded),
              label: const Text('Add Service'),
            )
          : null,
      body: servicesAsync.when(
        loading: () => const SkeletonListLoader(),
        error: (e, _) => ErrorRetryView(
          error: e,
          onRetry: () => ref.invalidate(servicesStreamProvider),
        ),
        data: (services) {
          if (services.isEmpty) {
            return EmptyStateView(
              icon: Icons.wifi_rounded,
              title: 'No services configured',
              message: 'Add WiFi, Dish/DTH, Internet Packages, or unlimited custom services.',
              actionLabel: canWrite ? 'Add Service' : null,
              onAction: canWrite ? () => _openServiceDialog(context, ref) : null,
            );
          }

          return ListView.separated(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 90),
            itemCount: services.length,
            separatorBuilder: (_, _) => const SizedBox(height: 10),
            itemBuilder: (ctx, i) {
              final svc = services[i];
              return Card(
                child: ListTile(
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                  leading: CircleAvatar(
                    backgroundColor: (svc.isActive
                            ? AppColors.cyanAccent
                            : AppColors.statusCancelled)
                        .withValues(alpha: 0.16),
                    child: Icon(
                      Icons.router_rounded,
                      color: svc.isActive
                          ? AppColors.cyanAccent
                          : AppColors.statusCancelled,
                    ),
                  ),
                  title: Row(
                    children: [
                      Expanded(
                        child: Text(
                          svc.name,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                      Text(
                        '${svc.monthlyPricePaisa.formatBdt()}/mo',
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          color: AppColors.cyanAccent,
                        ),
                      ),
                    ],
                  ),
                  subtitle: Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${svc.serviceCode}  •  Billing Day ${svc.billingDay}  •  ${svc.billingCycle.toUpperCase()}',
                          style: const TextStyle(fontSize: 12),
                        ),
                        if (svc.description.isNotEmpty)
                          Text(
                            svc.description,
                            style: const TextStyle(
                              fontSize: 11.5,
                              color: AppColors.slateText,
                            ),
                          ),
                      ],
                    ),
                  ),
                  trailing: canWrite
                      ? IconButton(
                          icon: const Icon(Icons.edit_outlined),
                          onPressed: () =>
                              _openServiceDialog(context, ref, editing: svc),
                        )
                      : StatusBadge(
                          label: svc.isActive ? 'ACTIVE' : 'INACTIVE',
                          color: svc.isActive
                              ? AppColors.statusPaid
                              : AppColors.statusCancelled,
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

  Future<void> _openServiceDialog(
    BuildContext context,
    WidgetRef ref, {
    Service? editing,
  }) async {
    final formKey = GlobalKey<FormState>();
    final nameCtrl = TextEditingController(text: editing?.name ?? '');
    final priceCtrl = TextEditingController(
      text: editing == null ? '' : Money(editing.monthlyPricePaisa).toInputString(),
    );
    final dayCtrl = TextEditingController(text: '${editing?.billingDay ?? 1}');
    final descCtrl = TextEditingController(text: editing?.description ?? '');
    String cycle = editing?.billingCycle ?? 'monthly';
    bool active = editing?.isActive ?? true;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDState) => AlertDialog(
          title: Text(editing == null ? 'Add Custom Service' : 'Edit Service'),
          content: Form(
            key: formKey,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextFormField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(labelText: 'Service Name *'),
                    validator: (v) =>
                        Validators.requiredText(v, fieldName: 'Service name'),
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: priceCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'Monthly Price (BDT) *',
                      prefixText: '৳ ',
                    ),
                    validator: (v) => Validators.nonNegativeBdtAmount(v),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextFormField(
                          controller: dayCtrl,
                          keyboardType: TextInputType.number,
                          decoration:
                              const InputDecoration(labelText: 'Billing Day (1-31)'),
                          validator: Validators.billingDay,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          initialValue: cycle,
                          decoration: const InputDecoration(labelText: 'Cycle'),
                          items: const [
                            DropdownMenuItem(value: 'monthly', child: Text('Monthly')),
                            DropdownMenuItem(value: 'quarterly', child: Text('Quarterly')),
                            DropdownMenuItem(value: 'yearly', child: Text('Yearly')),
                            DropdownMenuItem(value: 'custom', child: Text('Custom')),
                          ],
                          onChanged: (v) => setDState(() => cycle = v ?? 'monthly'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: descCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(labelText: 'Description'),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Active Service'),
                    value: active,
                    onChanged: (v) => setDState(() => active = v),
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
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );

    if (ok != true) return;
    final session = ref.read(sessionControllerProvider).valueOrNull!;
    try {
      final paisa = Money.parseBdt(priceCtrl.text).paisa;
      final day = int.parse(dayCtrl.text.trim());
      final repo = ref.read(serviceRepositoryProvider);
      if (editing == null) {
        await repo.createService(
          organizationId: session.organization.id,
          name: nameCtrl.text,
          monthlyPricePaisa: paisa,
          billingDay: day,
          billingCycle: cycle,
          description: descCtrl.text,
          isActive: active,
          actorId: session.profile.id,
          rbac: session.rbac,
        );
      } else {
        await repo.updateService(
          organizationId: session.organization.id,
          serviceId: editing.id,
          name: nameCtrl.text,
          monthlyPricePaisa: paisa,
          billingDay: day,
          billingCycle: cycle,
          description: descCtrl.text,
          isActive: active,
          actorId: session.profile.id,
          rbac: session.rbac,
        );
      }
      if (context.mounted) showAppSnackBar(context, 'Service saved.');
    } catch (e) {
      if (context.mounted) showAppSnackBar(context, e.toString(), isError: true);
    }
  }
}
