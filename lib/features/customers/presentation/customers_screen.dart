// Copyright (c) 2026 Mostakim. All Rights Reserved.
// Proprietary and confidential.

import 'package:billmaster_pro/core/database/app_database.dart';
import 'package:billmaster_pro/core/l10n/app_localizations.dart';
import 'package:billmaster_pro/core/security/rbac.dart';
import 'package:billmaster_pro/core/utils/money.dart';
import 'package:billmaster_pro/core/utils/validators.dart';
import 'package:billmaster_pro/features/customers/data/customer_repository.dart';
import 'package:billmaster_pro/shared/providers/app_providers.dart';
import 'package:billmaster_pro/shared/themes/app_theme.dart';
import 'package:billmaster_pro/shared/widgets/common_widgets.dart';
import 'package:drift/drift.dart' show BooleanExpressionOperators;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

class CustomersScreen extends ConsumerStatefulWidget {
  const CustomersScreen({super.key});

  @override
  ConsumerState<CustomersScreen> createState() => _CustomersScreenState();
}

class _CustomersScreenState extends ConsumerState<CustomersScreen> {
  final _searchCtrl = TextEditingController();
  String _statusFilter = 'all';
  String? _serviceFilterId;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final session = ref.watch(sessionControllerProvider).valueOrNull;
    final customersAsync = ref.watch(customersStreamProvider);
    final services = ref.watch(servicesStreamProvider).valueOrNull ?? const [];

    if (session == null) return const SizedBox.shrink();
    final canWrite = session.rbac.hasPermission(AppPermissions.customersWrite);

    return Scaffold(
      appBar: AppBar(
        title: Text(s.navCustomers),
        actions: [
          if (canWrite)
            IconButton(
              tooltip: s.addCustomer,
              icon: const Icon(Icons.person_add_alt_1_rounded),
              onPressed: () => _openCustomerForm(context, services: services),
            ),
        ],
      ),
      floatingActionButton: canWrite
          ? FloatingActionButton.extended(
              onPressed: () => _openCustomerForm(context, services: services),
              icon: const Icon(Icons.person_add_rounded),
              label: Text(s.addCustomer),
            )
          : null,
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: TextField(
              controller: _searchCtrl,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                hintText: 'Search by Name, CUS-ID, Phone, or Serial...',
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon: _searchCtrl.text.isEmpty
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.clear_rounded),
                        onPressed: () {
                          _searchCtrl.clear();
                          setState(() {});
                        },
                      ),
              ),
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Row(
              children: [
                for (final st in ['all', 'active', 'suspended', 'archived'])
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(st[0].toUpperCase() + st.substring(1)),
                      selected: _statusFilter == st,
                      onSelected: (_) => setState(() => _statusFilter = st),
                    ),
                  ),
                if (services.isNotEmpty)
                  PopupMenuButton<String?>(
                    initialValue: _serviceFilterId,
                    onSelected: (v) => setState(() => _serviceFilterId = v),
                    itemBuilder: (_) => [
                      const PopupMenuItem(value: null, child: Text('All Services')),
                      ...services.map(
                        (svc) => PopupMenuItem(value: svc.id, child: Text(svc.name)),
                      ),
                    ],
                    child: Chip(
                      avatar: const Icon(Icons.filter_list_rounded, size: 16),
                      label: Text(
                        _serviceFilterId == null
                            ? 'Service: All'
                            : services
                                    .where((e) => e.id == _serviceFilterId)
                                    .firstOrNull
                                    ?.name ??
                                'Service',
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: customersAsync.when(
              loading: () => const SkeletonListLoader(),
              error: (e, _) => ErrorRetryView(
                error: e,
                onRetry: () => ref.invalidate(customersStreamProvider),
              ),
              data: (allCustomers) {
                return FutureBuilder<Set<String>?>(
                  future: _serviceFilterId == null
                      ? Future.value(null)
                      : _loadCustomerIdsForService(
                          session.organization.id,
                          _serviceFilterId!,
                        ),
                  builder: (context, svcSnap) {
                    final allowedByService = svcSnap.data;
                    final q = _searchCtrl.text.trim().toLowerCase();
                    final filtered = allCustomers.where((c) {
                      if (_statusFilter != 'all' &&
                          c.accountStatus != _statusFilter) {
                        return false;
                      }
                      if (allowedByService != null &&
                          !allowedByService.contains(c.id)) {
                        return false;
                      }
                      if (q.isEmpty) return true;
                      return c.fullName.toLowerCase().contains(q) ||
                          c.customerCode.toLowerCase().contains(q) ||
                          c.phone.toLowerCase().contains(q) ||
                          c.serialNumber.toLowerCase().contains(q) ||
                          c.area.toLowerCase().contains(q);
                    }).toList();

                    if (filtered.isEmpty) {
                      return EmptyStateView(
                        icon: Icons.people_outline_rounded,
                        title: 'No customers found',
                        message:
                            'Add your first customer or adjust your search and status filters.',
                        actionLabel: canWrite ? s.addCustomer : null,
                        onAction: canWrite
                            ? () => _openCustomerForm(context, services: services)
                            : null,
                      );
                    }

                    return ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 90),
                      itemCount: filtered.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 10),
                      itemBuilder: (ctx, idx) {
                        final c = filtered[idx];
                        final statusColor = switch (c.accountStatus) {
                          'active' => AppColors.statusPaid,
                          'suspended' => AppColors.statusPartial,
                          _ => AppColors.statusCancelled,
                        };
                        return Card(
                          child: ListTile(
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 8,
                            ),
                            leading: CircleAvatar(
                              backgroundColor: statusColor.withValues(alpha: 0.16),
                              child: Text(
                                c.fullName.isEmpty
                                    ? '?'
                                    : c.fullName[0].toUpperCase(),
                                style: TextStyle(
                                  color: statusColor,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            title: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    c.fullName,
                                    style: const TextStyle(fontWeight: FontWeight.w700),
                                  ),
                                ),
                                StatusBadge(
                                  label: c.accountStatus.toUpperCase(),
                                  color: statusColor,
                                  compact: true,
                                ),
                              ],
                            ),
                            subtitle: Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${c.customerCode}  •  SN: ${c.serialNumber}',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: AppColors.cyanAccent,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '${c.phone}${c.area.isNotEmpty ? '  •  ${c.area}' : ''}',
                                    style: const TextStyle(fontSize: 12),
                                  ),
                                ],
                              ),
                            ),
                            onTap: () => Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) =>
                                    CustomerDetailScreen(customerId: c.id),
                              ),
                            ),
                          ),
                        );
                      },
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

  Future<Set<String>> _loadCustomerIdsForService(
    String orgId,
    String serviceId,
  ) async {
    final db = ref.read(appDatabaseProvider);
    final rows = await (db.select(db.customerServices)
          ..where((t) =>
              t.organizationId.equals(orgId) &
              t.serviceId.equals(serviceId) &
              t.status.equals('active')))
        .get();
    return rows.map((r) => r.customerId).toSet();
  }

  Future<void> _openCustomerForm(
    BuildContext context, {
    required List<Service> services,
    Customer? editing,
  }) async {
    final session = ref.read(sessionControllerProvider).valueOrNull;
    if (session == null) return;

    final formKey = GlobalKey<FormState>();
    final nameCtrl = TextEditingController(text: editing?.fullName ?? '');
    final phoneCtrl = TextEditingController(text: editing?.phone ?? '');
    final altPhoneCtrl = TextEditingController(text: editing?.alternatePhone ?? '');
    final serialCtrl = TextEditingController(text: editing?.serialNumber ?? '');
    final addressCtrl = TextEditingController(text: editing?.address ?? '');
    final areaCtrl = TextEditingController(text: editing?.area ?? '');
    final notesCtrl = TextEditingController(text: editing?.notes ?? '');
    String status = editing?.accountStatus ?? 'active';

    // Multi-service selection with optional custom per-customer pricing
    final selectedServiceIds = <String>{};
    final customPriceCtrls = <String, TextEditingController>{
      for (final svc in services)
        svc.id: TextEditingController(
          text: Money(svc.monthlyPricePaisa).toInputString(),
        ),
    };

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => Padding(
          padding: EdgeInsets.only(
            left: 16,
            right: 16,
            top: 16,
            bottom: MediaQuery.of(ctx).viewInsets.bottom + 20,
          ),
          child: Form(
            key: formKey,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    editing == null ? 'Add Customer' : 'Edit Customer (${editing.customerCode})',
                    style: Theme.of(ctx).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 14),
                  TextFormField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(labelText: 'Full Name *'),
                    validator: (v) => Validators.requiredText(v, fieldName: 'Full name'),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextFormField(
                          controller: phoneCtrl,
                          keyboardType: TextInputType.phone,
                          decoration: const InputDecoration(labelText: 'Phone *'),
                          validator: Validators.phone,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextFormField(
                          controller: altPhoneCtrl,
                          keyboardType: TextInputType.phone,
                          decoration: const InputDecoration(labelText: 'Alternate Phone'),
                          validator: (v) => Validators.phone(v, required: false),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextFormField(
                          controller: serialCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Serial Number (Auto if blank)',
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextFormField(
                          controller: areaCtrl,
                          decoration: const InputDecoration(labelText: 'Area / Zone'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: addressCtrl,
                    decoration: const InputDecoration(labelText: 'Address'),
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: notesCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(labelText: 'Notes'),
                  ),
                  if (editing != null) ...[
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String>(
                      initialValue: status,
                      decoration: const InputDecoration(labelText: 'Account Status'),
                      items: const [
                        DropdownMenuItem(value: 'active', child: Text('Active')),
                        DropdownMenuItem(value: 'suspended', child: Text('Suspended')),
                        DropdownMenuItem(value: 'archived', child: Text('Archived')),
                      ],
                      onChanged: (v) => setModalState(() => status = v ?? 'active'),
                    ),
                  ],
                  if (editing == null && services.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    Text(
                      'Subscribe Services (Optional custom price per customer)',
                      style: Theme.of(ctx)
                          .textTheme
                          .titleSmall
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 6),
                    ...services.where((s) => s.isActive).map((svc) {
                      final checked = selectedServiceIds.contains(svc.id);
                      return Column(
                        children: [
                          CheckboxListTile(
                            contentPadding: EdgeInsets.zero,
                            value: checked,
                            title: Text(svc.name),
                            subtitle: Text(
                              'Default: ${svc.monthlyPricePaisa.formatBdt()}/mo • Day ${svc.billingDay}',
                            ),
                            onChanged: (val) => setModalState(() {
                              if (val == true) {
                                selectedServiceIds.add(svc.id);
                              } else {
                                selectedServiceIds.remove(svc.id);
                              }
                            }),
                          ),
                          if (checked)
                            Padding(
                              padding: const EdgeInsets.only(left: 16, bottom: 8),
                              child: TextFormField(
                                controller: customPriceCtrls[svc.id],
                                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                decoration: InputDecoration(
                                  labelText: 'Custom Monthly Price for ${svc.name} (৳)',
                                  prefixText: '৳ ',
                                ),
                                validator: (v) => Validators.nonNegativeBdtAmount(v),
                              ),
                            ),
                        ],
                      );
                    }),
                  ],
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: () async {
                      if (!formKey.currentState!.validate()) return;
                      try {
                        final repo = ref.read(customerRepositoryProvider);
                        if (editing == null) {
                          final initialServices = selectedServiceIds.map((id) {
                            final svc = services.firstWhere((s) => s.id == id);
                            final customPaisa = Money.tryParseBdtToPaisa(
                              customPriceCtrls[id]?.text ?? '',
                            );
                            return (
                              serviceId: id,
                              customPricePaisa: customPaisa == svc.monthlyPricePaisa
                                  ? null
                                  : customPaisa,
                              billingDayOverride: null,
                            );
                          }).toList();

                          await repo.createCustomer(
                            organizationId: session.organization.id,
                            fullName: nameCtrl.text,
                            phone: phoneCtrl.text,
                            alternatePhone: altPhoneCtrl.text,
                            serialNumber: serialCtrl.text,
                            address: addressCtrl.text,
                            area: areaCtrl.text,
                            notes: notesCtrl.text,
                            initialServices: initialServices,
                            actorId: session.profile.id,
                            rbac: session.rbac,
                          );
                        } else {
                          await repo.updateCustomer(
                            organizationId: session.organization.id,
                            customerId: editing.id,
                            fullName: nameCtrl.text,
                            phone: phoneCtrl.text,
                            alternatePhone: altPhoneCtrl.text,
                            serialNumber: serialCtrl.text,
                            address: addressCtrl.text,
                            area: areaCtrl.text,
                            notes: notesCtrl.text,
                            accountStatus: status,
                            actorId: session.profile.id,
                            rbac: session.rbac,
                          );
                        }
                        ref.read(dataRefreshTickProvider.notifier).state++;
                        if (ctx.mounted) Navigator.of(ctx).pop();
                        if (context.mounted) {
                          showAppSnackBar(
                            context,
                            editing == null
                                ? 'Customer created & saved offline.'
                                : 'Customer updated.',
                          );
                        }
                      } catch (e) {
                        if (context.mounted) {
                          showAppSnackBar(context, e.toString(), isError: true);
                        }
                      }
                    },
                    child: Text(editing == null ? 'Save Customer' : 'Update Customer'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class CustomerDetailScreen extends ConsumerStatefulWidget {
  const CustomerDetailScreen({super.key, required this.customerId});

  final String customerId;

  @override
  ConsumerState<CustomerDetailScreen> createState() => _CustomerDetailScreenState();
}

class _CustomerDetailScreenState extends ConsumerState<CustomerDetailScreen> {
  Future<CustomerHistoryBundle> _load() async {
    final session = ref.read(sessionControllerProvider).valueOrNull!;
    return ref.read(customerRepositoryProvider).getCustomerHistory(
          organizationId: session.organization.id,
          customerId: widget.customerId,
        );
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionControllerProvider).valueOrNull;
    final services = ref.watch(servicesStreamProvider).valueOrNull ?? const [];
    if (session == null) return const SizedBox.shrink();
    final canWrite = session.rbac.hasPermission(AppPermissions.customersWrite);

    return Scaffold(
      appBar: AppBar(title: const Text('Customer Profile & History')),
      body: FutureBuilder<CustomerHistoryBundle>(
        future: _load(),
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
          final bundle = snap.data!;
          final c = bundle.customer;

          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              // Header Card
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  c.fullName,
                                  style: Theme.of(context)
                                      .textTheme
                                      .titleLarge
                                      ?.copyWith(fontWeight: FontWeight.w800),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '${c.customerCode}  •  SN: ${c.serialNumber}',
                                  style: const TextStyle(
                                    color: AppColors.cyanAccent,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          StatusBadge(
                            label: c.accountStatus.toUpperCase(),
                            color: c.accountStatus == 'active'
                                ? AppColors.statusPaid
                                : AppColors.statusPartial,
                          ),
                        ],
                      ),
                      const Divider(height: 22),
                      Text('Phone: ${c.phone}${c.alternatePhone != null ? ' / ${c.alternatePhone}' : ''}'),
                      if (c.address.isNotEmpty || c.area.isNotEmpty)
                        Text('Address: ${c.address}${c.area.isNotEmpty ? ' (${c.area})' : ''}'),
                      Text(
                        'Registered: ${DateFormat('dd MMM yyyy').format(c.registrationDate.toLocal())}',
                      ),
                      if (c.notes.isNotEmpty) Text('Notes: ${c.notes}'),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          _MiniSummary('Total Billed', bundle.totalBilledPaisa.formatBdt(), AppColors.blueLight),
                          const SizedBox(width: 8),
                          _MiniSummary('Total Paid', bundle.totalPaidPaisa.formatBdt(), AppColors.statusPaid),
                          const SizedBox(width: 8),
                          _MiniSummary('Outstanding', bundle.currentOutstandingPaisa.formatBdt(), AppColors.statusDue),
                        ],
                      ),
                      if (canWrite) ...[
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 8,
                          children: [
                            if (c.accountStatus != 'archived')
                              OutlinedButton.icon(
                                icon: const Icon(Icons.archive_outlined, size: 16),
                                label: const Text('Archive'),
                                onPressed: () async {
                                  final ok = await showConfirmDialog(
                                    context,
                                    title: 'Archive Customer?',
                                    message: 'Archived customers are excluded from future billing while preserving history.',
                                    confirmLabel: 'Archive',
                                  );
                                  if (!ok) return;
                                  await ref.read(customerRepositoryProvider).archiveCustomer(
                                        organizationId: session.organization.id,
                                        customerId: c.id,
                                        actorId: session.profile.id,
                                        rbac: session.rbac,
                                      );
                                  setState(() {});
                                },
                              )
                            else
                              FilledButton.icon(
                                icon: const Icon(Icons.restore_rounded, size: 16),
                                label: const Text('Restore Customer'),
                                onPressed: () async {
                                  await ref.read(customerRepositoryProvider).restoreCustomer(
                                        organizationId: session.organization.id,
                                        customerId: c.id,
                                        actorId: session.profile.id,
                                        rbac: session.rbac,
                                      );
                                  setState(() {});
                                },
                              ),
                            OutlinedButton.icon(
                              icon: const Icon(Icons.add_link_rounded, size: 16),
                              label: const Text('Assign Service'),
                              onPressed: () => _assignServiceDialog(
                                context,
                                services: services,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),

              // Subscribed Services
              SectionHeader(title: 'Subscribed Services (${bundle.subscriptions.length})'),
              if (bundle.subscriptions.isEmpty)
                const Card(
                  child: Padding(
                    padding: EdgeInsets.all(16),
                    child: Text('No services subscribed yet.'),
                  ),
                )
              else
                ...bundle.subscriptions.map((sub) => Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Card(
                        child: ListTile(
                          title: Text(
                            sub.service.name,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          subtitle: Text(
                            '${sub.effectivePricePaisa.formatBdt()}/mo • Billing Day ${sub.effectiveBillingDay} • ${sub.subscription.status.toUpperCase()}',
                          ),
                          trailing: canWrite
                              ? PopupMenuButton<String>(
                                  onSelected: (st) async {
                                    await ref
                                        .read(customerRepositoryProvider)
                                        .updateSubscriptionStatus(
                                          organizationId: session.organization.id,
                                          subscriptionId: sub.subscription.id,
                                          status: st,
                                          actorId: session.profile.id,
                                          rbac: session.rbac,
                                        );
                                    setState(() {});
                                  },
                                  itemBuilder: (_) => const [
                                    PopupMenuItem(value: 'active', child: Text('Mark Active')),
                                    PopupMenuItem(value: 'suspended', child: Text('Suspend Service')),
                                    PopupMenuItem(value: 'cancelled', child: Text('Cancel Service')),
                                  ],
                                )
                              : null,
                        ),
                      ),
                    )),
              const SizedBox(height: 16),

              // Invoices History
              SectionHeader(title: 'Invoice History (${bundle.invoices.length})'),
              if (bundle.invoices.isEmpty)
                const Card(
                  child: Padding(
                    padding: EdgeInsets.all(16),
                    child: Text('No invoices generated yet.'),
                  ),
                )
              else
                ...bundle.invoices.map((inv) => Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Card(
                        child: ListTile(
                          title: Text(
                            inv.invoiceNumber,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          subtitle: Text(
                            'Total: ${inv.totalPaisa.formatBdt()} • Paid: ${inv.paidPaisa.formatBdt()} • Due: ${inv.remainingPaisa.formatBdt()}',
                          ),
                          trailing: StatusBadge.invoiceStatus(inv.status),
                        ),
                      ),
                    )),
              const SizedBox(height: 16),

              // Payments History
              SectionHeader(title: 'Payment Ledger (${bundle.payments.length})'),
              if (bundle.payments.isEmpty)
                const Card(
                  child: Padding(
                    padding: EdgeInsets.all(16),
                    child: Text('No payments recorded yet.'),
                  ),
                )
              else
                ...bundle.payments.map((p) => Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Card(
                        child: ListTile(
                          title: Text(p.receiptNumber),
                          subtitle: Text(
                            '${p.paymentMethod.toUpperCase()} • ${DateFormat('dd MMM yyyy').format(p.paymentDate.toLocal())}${p.note.isNotEmpty ? ' • ${p.note}' : ''}',
                          ),
                          trailing: Text(
                            p.amountPaisa.formatBdt(),
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              color: p.amountPaisa >= 0
                                  ? AppColors.statusPaid
                                  : AppColors.statusDue,
                            ),
                          ),
                        ),
                      ),
                    )),
            ],
          );
        },
      ),
    );
  }

  Future<void> _assignServiceDialog(
    BuildContext context, {
    required List<Service> services,
  }) async {
    final activeServices = services.where((s) => s.isActive).toList();
    if (activeServices.isEmpty) {
      showAppSnackBar(context, 'Create an active service first.', isError: true);
      return;
    }
    Service selected = activeServices.first;
    final priceCtrl =
        TextEditingController(text: Money(selected.monthlyPricePaisa).toInputString());
    final dayCtrl = TextEditingController(text: '${selected.billingDay}');

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDState) => AlertDialog(
          title: const Text('Assign Service'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<Service>(
                initialValue: selected,
                items: activeServices
                    .map((s) => DropdownMenuItem(value: s, child: Text(s.name)))
                    .toList(),
                onChanged: (v) {
                  if (v == null) return;
                  setDState(() {
                    selected = v;
                    priceCtrl.text = Money(v.monthlyPricePaisa).toInputString();
                    dayCtrl.text = '${v.billingDay}';
                  });
                },
              ),
              const SizedBox(height: 10),
              TextField(
                controller: priceCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'Custom Monthly Price (৳)',
                  prefixText: '৳ ',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: dayCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Billing Day (1–31)'),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Assign'),
            ),
          ],
        ),
      ),
    );

    if (confirmed != true) return;
    final session = ref.read(sessionControllerProvider).valueOrNull!;
    try {
      final paisa = Money.parseBdt(priceCtrl.text).paisa;
      final day = int.tryParse(dayCtrl.text);
      await ref.read(customerRepositoryProvider).assignServiceToCustomer(
            organizationId: session.organization.id,
            customerId: widget.customerId,
            serviceId: selected.id,
            customPricePaisa: paisa,
            billingDayOverride: day,
            actorId: session.profile.id,
            rbac: session.rbac,
          );
      setState(() {});
      if (context.mounted) showAppSnackBar(context, 'Service assigned.');
    } catch (e) {
      if (context.mounted) showAppSnackBar(context, e.toString(), isError: true);
    }
  }
}

class _MiniSummary extends StatelessWidget {
  const _MiniSummary(this.label, this.value, this.color);

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: TextStyle(fontSize: 10.5, color: color)),
            const SizedBox(height: 2),
            Text(
              value,
              style: TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 13,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
