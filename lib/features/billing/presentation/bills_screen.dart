// Copyright (c) 2026 Mostakim. All Rights Reserved.
// Proprietary and confidential.

import 'package:billmaster_pro/core/database/app_database.dart';
import 'package:billmaster_pro/core/l10n/app_localizations.dart';
import 'package:billmaster_pro/core/security/rbac.dart';
import 'package:billmaster_pro/core/utils/billing_clock.dart';
import 'package:billmaster_pro/core/utils/money.dart';
import 'package:billmaster_pro/features/billing/domain/billing_engine.dart';
import 'package:billmaster_pro/features/dues/domain/due_classifier.dart';
import 'package:billmaster_pro/features/payments/domain/payment_engine.dart';
import 'package:billmaster_pro/shared/providers/app_providers.dart';
import 'package:billmaster_pro/shared/themes/app_theme.dart';
import 'package:billmaster_pro/shared/widgets/common_widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

class BillsScreen extends ConsumerStatefulWidget {
  const BillsScreen({super.key});

  @override
  ConsumerState<BillsScreen> createState() => _BillsScreenState();
}

class _BillsScreenState extends ConsumerState<BillsScreen> {
  int _sectionIndex = 0; // 0 = Invoices, 1 = Due Management (7 buckets)
  String _invoiceStatusFilter = 'ALL';
  DueBucket _selectedBucket = DueBucket.overdue;
  final _searchCtrl = TextEditingController();

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final session = ref.watch(sessionControllerProvider).valueOrNull;
    if (session == null) return const SizedBox.shrink();

    final canGenerate = session.rbac.hasPermission(AppPermissions.billingGenerate);

    return Scaffold(
      appBar: AppBar(
        title: Text(_sectionIndex == 0 ? s.navBills : s.dueManagement),
        actions: [
          if (canGenerate)
            TextButton.icon(
              style: TextButton.styleFrom(foregroundColor: AppColors.cyanSoft),
              icon: const Icon(Icons.auto_mode_rounded, size: 18),
              label: const Text('Run Billing'),
              onPressed: () => _openGenerateBillingDialog(context),
            ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: SegmentedButton<int>(
              segments: const [
                ButtonSegment(
                  value: 0,
                  label: Text('All Invoices'),
                  icon: Icon(Icons.receipt_long_rounded, size: 16),
                ),
                ButtonSegment(
                  value: 1,
                  label: Text('Due Manager (7 Views)'),
                  icon: Icon(Icons.warning_amber_rounded, size: 16),
                ),
              ],
              selected: {_sectionIndex},
              onSelectionChanged: (v) => setState(() => _sectionIndex = v.first),
            ),
          ),
          Expanded(
            child: _sectionIndex == 0
                ? _buildInvoicesView(context)
                : _buildDueManagerView(context),
          ),
        ],
      ),
    );
  }

  Widget _buildInvoicesView(BuildContext context) {
    final session = ref.watch(sessionControllerProvider).valueOrNull!;
    final invoicesAsync = ref.watch(invoicesStreamProvider);
    final customers = ref.watch(customersStreamProvider).valueOrNull ?? const [];
    final custMap = {for (final c in customers) c.id: c};

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: TextField(
            controller: _searchCtrl,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              hintText: 'Search invoice #, customer name, ID, or phone...',
              prefixIcon: Icon(Icons.search_rounded),
            ),
          ),
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          child: Row(
            children: [
              for (final st in ['ALL', ...InvoiceStatus.all])
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(st),
                    selected: _invoiceStatusFilter == st,
                    onSelected: (_) => setState(() => _invoiceStatusFilter = st),
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: invoicesAsync.when(
            loading: () => const SkeletonListLoader(),
            error: (e, _) => ErrorRetryView(
              error: e,
              onRetry: () => ref.invalidate(invoicesStreamProvider),
            ),
            data: (allInvoices) {
              final q = _searchCtrl.text.trim().toLowerCase();
              final filtered = allInvoices.where((inv) {
                if (_invoiceStatusFilter != 'ALL' &&
                    inv.status != _invoiceStatusFilter) {
                  return false;
                }
                if (q.isEmpty) return true;
                final cust = custMap[inv.customerId];
                return inv.invoiceNumber.toLowerCase().contains(q) ||
                    (cust?.fullName.toLowerCase().contains(q) ?? false) ||
                    (cust?.customerCode.toLowerCase().contains(q) ?? false) ||
                    (cust?.phone.toLowerCase().contains(q) ?? false);
              }).toList();

              if (filtered.isEmpty) {
                return EmptyStateView(
                  icon: Icons.receipt_outlined,
                  title: 'No invoices yet',
                  message:
                      'Run the Automatic Monthly Billing Engine to generate invoices for all active customer subscriptions.',
                  actionLabel: session.rbac.hasPermission(AppPermissions.billingGenerate)
                      ? 'Generate Monthly Bills'
                      : null,
                  onAction: session.rbac.hasPermission(AppPermissions.billingGenerate)
                      ? () => _openGenerateBillingDialog(context)
                      : null,
                );
              }

              return ListView.separated(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
                itemCount: filtered.length,
                separatorBuilder: (_, _) => const SizedBox(height: 10),
                itemBuilder: (ctx, i) {
                  final inv = filtered[i];
                  final cust = custMap[inv.customerId];
                  return Card(
                    child: InkWell(
                      borderRadius: BorderRadius.circular(16),
                      onTap: () => _openInvoiceActionsSheet(context, inv, cust),
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    cust?.fullName ?? 'Customer',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 15,
                                    ),
                                  ),
                                ),
                                StatusBadge.invoiceStatus(inv.status),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${inv.invoiceNumber}  •  ${cust?.customerCode ?? ''}  •  Due: ${DateFormat('dd MMM yyyy').format(inv.dueDate.toLocal())}',
                              style: const TextStyle(
                                fontSize: 12,
                                color: AppColors.slateText,
                              ),
                            ),
                            const SizedBox(height: 10),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                _MoneyCol('Total Bill', inv.totalPaisa.formatBdt()),
                                _MoneyCol('Paid', inv.paidPaisa.formatBdt(),
                                    color: AppColors.statusPaid),
                                _MoneyCol(
                                  'Remaining Due',
                                  inv.remainingPaisa.formatBdt(),
                                  color: inv.remainingPaisa > 0
                                      ? AppColors.statusDue
                                      : AppColors.statusPaid,
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildDueManagerView(BuildContext context) {
    final dueRecordsAsync = ref.watch(dueRecordsProvider);

    return Column(
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          child: Row(
            children: [
              for (final bucket in DueBucket.values)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(bucket.label),
                    selected: _selectedBucket == bucket,
                    onSelected: (_) => setState(() => _selectedBucket = bucket),
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: dueRecordsAsync.when(
            loading: () => const SkeletonListLoader(),
            error: (e, _) => ErrorRetryView(
              error: e,
              onRetry: () => ref.read(dataRefreshTickProvider.notifier).state++,
            ),
            data: (records) {
              final bucketList = records
                  .where((r) => r.buckets.contains(_selectedBucket))
                  .toList();

              if (bucketList.isEmpty) {
                return EmptyStateView(
                  icon: Icons.check_circle_outline_rounded,
                  title: 'No records in ${_selectedBucket.label}',
                  message: 'All accounts in this category are clear.',
                );
              }

              return ListView.separated(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
                itemCount: bucketList.length,
                separatorBuilder: (_, _) => const SizedBox(height: 10),
                itemBuilder: (ctx, i) {
                  final rec = bucketList[i];
                  final inv = rec.invoice;
                  final c = rec.customer;

                  return Card(
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  '${c.fullName} (${c.customerCode})',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 15,
                                  ),
                                ),
                              ),
                              StatusBadge.invoiceStatus(inv.status),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Phone: ${c.phone}  •  Service: ${rec.servicesSummary}',
                            style: const TextStyle(fontSize: 12),
                          ),
                          Text(
                            'Invoice: ${inv.invoiceNumber}  •  Due: ${DateFormat('dd MMM yyyy').format(inv.dueDate.toLocal())}${rec.daysOverdue > 0 ? ' (${rec.daysOverdue}d overdue)' : ''}',
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppColors.slateText,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              _MoneyCol('Total Bill', inv.totalPaisa.formatBdt()),
                              _MoneyCol('Paid', inv.paidPaisa.formatBdt(),
                                  color: AppColors.statusPaid),
                              _MoneyCol(
                                'Remaining Due',
                                inv.remainingPaisa.formatBdt(),
                                color: inv.remainingPaisa > 0
                                    ? AppColors.statusDue
                                    : AppColors.statusPaid,
                              ),
                            ],
                          ),
                          if (inv.remainingPaisa > 0) ...[
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                Expanded(
                                  child: FilledButton.icon(
                                    icon: const Icon(Icons.payments_rounded, size: 16),
                                    label: const Text('Collect'),
                                    onPressed: () =>
                                        _quickCollectDialog(context, inv, c),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                OutlinedButton.icon(
                                  icon: const Icon(Icons.notifications_active_outlined, size: 16),
                                  label: const Text('Remind'),
                                  onPressed: () async {
                                    final session = ref
                                        .read(sessionControllerProvider)
                                        .valueOrNull!;
                                    await ref
                                        .read(notificationServiceProvider)
                                        .createDueReminder(
                                          organizationId: session.organization.id,
                                          userId: session.profile.id,
                                          customer: c,
                                          invoice: inv,
                                        );
                                    if (context.mounted) {
                                      showAppSnackBar(
                                        context,
                                        'Due reminder queued for ${c.fullName}.',
                                      );
                                    }
                                  },
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }

  Future<void> _openGenerateBillingDialog(BuildContext context) async {
    final today = BillingClock().today();
    int year = today.year;
    int month = today.month;
    bool carryForward = true;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDState) => AlertDialog(
          title: const Text('Automatic Monthly Billing Engine'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Generates unique invoices for all active customers with active services in Asia/Dhaka timezone. Duplicate invoices are automatically prevented.',
                style: TextStyle(fontSize: 13),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<int>(
                      initialValue: month,
                      decoration: const InputDecoration(labelText: 'Month'),
                      items: [
                        for (int m = 1; m <= 12; m++)
                          DropdownMenuItem(
                            value: m,
                            child: Text(DateFormat.MMMM().format(DateTime(2026, m))),
                          ),
                      ],
                      onChanged: (v) => setDState(() => month = v ?? month),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: DropdownButtonFormField<int>(
                      initialValue: year,
                      decoration: const InputDecoration(labelText: 'Year'),
                      items: [
                        for (int y = today.year - 1; y <= today.year + 2; y++)
                          DropdownMenuItem(value: y, child: Text('$y')),
                      ],
                      onChanged: (v) => setDState(() => year = v ?? year),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Carry forward unpaid arrears'),
                value: carryForward,
                onChanged: (v) => setDState(() => carryForward = v),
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
              child: const Text('Generate Invoices'),
            ),
          ],
        ),
      ),
    );

    if (confirmed != true) return;
    final session = ref.read(sessionControllerProvider).valueOrNull!;
    try {
      final result = await ref.read(billingEngineProvider).generateMonthlyInvoices(
            organizationId: session.organization.id,
            year: year,
            month: month,
            actorId: session.profile.id,
            rbac: session.rbac,
            carryForwardUnpaid: carryForward,
          );
      ref.read(dataRefreshTickProvider.notifier).state++;
      if (context.mounted) {
        showAppSnackBar(
          context,
          'Generated ${result.createdCount} invoices (${result.totalBilledPaisa.formatBdt()}), skipped ${result.skippedCustomerCount}.',
        );
      }
    } catch (e) {
      if (context.mounted) showAppSnackBar(context, e.toString(), isError: true);
    }
  }

  Future<void> _openInvoiceActionsSheet(
    BuildContext context,
    Invoice inv,
    Customer? cust,
  ) async {
    final session = ref.read(sessionControllerProvider).valueOrNull!;
    final canCollect = session.rbac.hasPermission(AppPermissions.paymentsCollect);
    final canAdjust = session.rbac.hasPermission(AppPermissions.invoicesAdjust);
    final canCancel = session.rbac.hasPermission(AppPermissions.invoicesWrite);

    await showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '${inv.invoiceNumber} — ${cust?.fullName ?? ''}',
                style: Theme.of(ctx).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 6),
              Text(
                'Subtotal: ${inv.subtotalPaisa.formatBdt()}  •  Carry Forward: ${inv.carryForwardPaisa.formatBdt()}  •  Discount: ${inv.discountPaisa.formatBdt()}',
                style: const TextStyle(fontSize: 12),
              ),
              Text(
                'Total: ${inv.totalPaisa.formatBdt()}  •  Paid: ${inv.paidPaisa.formatBdt()}  •  Due: ${inv.remainingPaisa.formatBdt()}',
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 14),
              if (canCollect && inv.remainingPaisa > 0 && inv.status != InvoiceStatus.cancelled)
                ListTile(
                  leading: const Icon(Icons.payments_rounded, color: AppColors.statusPaid),
                  title: const Text('Collect Full / Partial Payment'),
                  onTap: () {
                    Navigator.of(ctx).pop();
                    _quickCollectDialog(context, inv, cust);
                  },
                ),
              if (canAdjust && inv.status != InvoiceStatus.cancelled)
                ListTile(
                  leading: const Icon(Icons.discount_outlined, color: AppColors.cyanAccent),
                  title: const Text('Apply Discount or Adjustment'),
                  onTap: () {
                    Navigator.of(ctx).pop();
                    _applyAdjustmentDialog(context, inv);
                  },
                ),
              if (canCancel && inv.status != InvoiceStatus.cancelled && inv.paidPaisa == 0)
                ListTile(
                  leading: const Icon(Icons.cancel_outlined, color: AppColors.statusDue),
                  title: const Text('Cancel Invoice (Preserve Record)'),
                  onTap: () async {
                    Navigator.of(ctx).pop();
                    final reasonCtrl = TextEditingController();
                    final ok = await showDialog<bool>(
                      context: context,
                      builder: (dctx) => AlertDialog(
                        title: const Text('Cancel Invoice'),
                        content: TextField(
                          controller: reasonCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Cancellation Reason *',
                          ),
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.of(dctx).pop(false),
                            child: const Text('Back'),
                          ),
                          FilledButton(
                            onPressed: () => Navigator.of(dctx).pop(true),
                            child: const Text('Cancel Invoice'),
                          ),
                        ],
                      ),
                    );
                    if (ok == true) {
                      try {
                        await ref.read(billingEngineProvider).cancelInvoice(
                              organizationId: session.organization.id,
                              invoiceId: inv.id,
                              reason: reasonCtrl.text,
                              actorId: session.profile.id,
                              rbac: session.rbac,
                            );
                        ref.read(dataRefreshTickProvider.notifier).state++;
                        if (context.mounted) {
                          showAppSnackBar(context, 'Invoice cancelled.');
                        }
                      } catch (e) {
                        if (context.mounted) {
                          showAppSnackBar(context, e.toString(), isError: true);
                        }
                      }
                    }
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _applyAdjustmentDialog(BuildContext context, Invoice inv) async {
    final amountCtrl = TextEditingController();
    final reasonCtrl = TextEditingController();
    String type = 'discount';

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDState) => AlertDialog(
          title: Text('Adjust ${inv.invoiceNumber}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                initialValue: type,
                decoration: const InputDecoration(labelText: 'Adjustment Type'),
                items: const [
                  DropdownMenuItem(value: 'discount', child: Text('Discount (-)')),
                  DropdownMenuItem(value: 'credit', child: Text('Credit Note (-)')),
                  DropdownMenuItem(value: 'late_fee', child: Text('Late Fee (+)')),
                  DropdownMenuItem(value: 'debit', child: Text('Extra Charge (+)')),
                ],
                onChanged: (v) => setDState(() => type = v ?? 'discount'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: amountCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'Amount (BDT) *',
                  prefixText: '৳ ',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: reasonCtrl,
                decoration: const InputDecoration(labelText: 'Reason *'),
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
              child: const Text('Apply'),
            ),
          ],
        ),
      ),
    );

    if (ok != true) return;
    final session = ref.read(sessionControllerProvider).valueOrNull!;
    try {
      final paisa = Money.parseBdt(amountCtrl.text).paisa;
      await ref.read(billingEngineProvider).applyAdjustment(
            organizationId: session.organization.id,
            invoiceId: inv.id,
            adjustmentType: type,
            amountPaisa: paisa,
            reason: reasonCtrl.text,
            actorId: session.profile.id,
            rbac: session.rbac,
          );
      ref.read(dataRefreshTickProvider.notifier).state++;
      if (context.mounted) showAppSnackBar(context, 'Adjustment applied.');
    } catch (e) {
      if (context.mounted) showAppSnackBar(context, e.toString(), isError: true);
    }
  }

  Future<void> _quickCollectDialog(
    BuildContext context,
    Invoice inv,
    Customer? cust,
  ) async {
    final amountCtrl =
        TextEditingController(text: Money(inv.remainingPaisa).toInputString());
    final txCtrl = TextEditingController();
    final noteCtrl = TextEditingController();
    PaymentMethod method = PaymentMethod.cash;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDState) => AlertDialog(
          title: Text('Collect — ${cust?.fullName ?? inv.invoiceNumber}'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Remaining Due: ${inv.remainingPaisa.formatBdt()} (Partial payment supported)',
                  style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: amountCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'Amount Received (৳) *',
                    prefixText: '৳ ',
                  ),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<PaymentMethod>(
                  initialValue: method,
                  decoration: const InputDecoration(labelText: 'Payment Method'),
                  items: PaymentMethod.values
                      .map((m) => DropdownMenuItem(value: m, child: Text(m.label)))
                      .toList(),
                  onChanged: (v) => setDState(() => method = v ?? PaymentMethod.cash),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: txCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Transaction Ref (bKash/Nagad/Bank TxID)',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: noteCtrl,
                  decoration: const InputDecoration(labelText: 'Note'),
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
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Record Payment'),
            ),
          ],
        ),
      ),
    );

    if (ok != true) return;
    final session = ref.read(sessionControllerProvider).valueOrNull!;
    try {
      final paisa = Money.parseBdt(amountCtrl.text).paisa;
      final res = await ref.read(paymentEngineProvider).recordPayment(
            organizationId: session.organization.id,
            invoiceId: inv.id,
            amountPaisa: paisa,
            method: method,
            receivedBy: session.profile.id,
            rbac: session.rbac,
            transactionReference: txCtrl.text,
            note: noteCtrl.text,
          );
      ref.read(dataRefreshTickProvider.notifier).state++;
      if (context.mounted) {
        showAppSnackBar(
          context,
          'Payment recorded (${res.receipt.receiptNumber}). Status: ${res.updatedInvoice.status}',
        );
      }
    } catch (e) {
      if (context.mounted) showAppSnackBar(context, e.toString(), isError: true);
    }
  }
}

class _MoneyCol extends StatelessWidget {
  const _MoneyCol(this.label, this.value, {this.color});

  final String label;
  final String value;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(fontSize: 10.5, color: AppColors.slateText),
        ),
        Text(
          value,
          style: TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w800,
            color: color,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}
