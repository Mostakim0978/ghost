// Copyright (c) 2026 Mostakim. All Rights Reserved.
// Proprietary and confidential.

import 'package:billmaster_pro/core/database/app_database.dart';
import 'package:billmaster_pro/core/l10n/app_localizations.dart';
import 'package:billmaster_pro/core/security/rbac.dart';
import 'package:billmaster_pro/core/utils/money.dart';
import 'package:billmaster_pro/features/billing/domain/billing_engine.dart';
import 'package:billmaster_pro/features/payments/domain/payment_engine.dart';
import 'package:billmaster_pro/shared/providers/app_providers.dart';
import 'package:billmaster_pro/shared/themes/app_theme.dart';
import 'package:billmaster_pro/shared/widgets/common_widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:printing/printing.dart';

class PaymentsScreen extends ConsumerStatefulWidget {
  const PaymentsScreen({super.key});

  @override
  ConsumerState<PaymentsScreen> createState() => _PaymentsScreenState();
}

class _PaymentsScreenState extends ConsumerState<PaymentsScreen> {
  String _methodFilter = 'all';

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final session = ref.watch(sessionControllerProvider).valueOrNull;
    final paymentsAsync = ref.watch(paymentsStreamProvider);
    final customers = ref.watch(customersStreamProvider).valueOrNull ?? const [];
    final invoices = ref.watch(invoicesStreamProvider).valueOrNull ?? const [];

    if (session == null) return const SizedBox.shrink();
    final canCollect = session.rbac.hasPermission(AppPermissions.paymentsCollect);
    final canReverse = session.rbac.hasPermission(AppPermissions.paymentsReverse);
    final custMap = {for (final c in customers) c.id: c};
    final invMap = {for (final i in invoices) i.id: i};

    return Scaffold(
      appBar: AppBar(
        title: Text(s.navPayments),
        actions: [
          if (canCollect)
            IconButton(
              tooltip: s.collectPayment,
              icon: const Icon(Icons.add_card_rounded),
              onPressed: () => _openCollectSheet(context, invoices, custMap),
            ),
        ],
      ),
      floatingActionButton: canCollect
          ? FloatingActionButton.extended(
              onPressed: () => _openCollectSheet(context, invoices, custMap),
              icon: const Icon(Icons.payments_rounded),
              label: Text(s.collectPayment),
            )
          : null,
      body: Column(
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
            child: Row(
              children: [
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: const Text('All Methods'),
                    selected: _methodFilter == 'all',
                    onSelected: (_) => setState(() => _methodFilter = 'all'),
                  ),
                ),
                for (final m in PaymentMethod.values)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(m.label),
                      selected: _methodFilter == m.code,
                      onSelected: (_) => setState(() => _methodFilter = m.code),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: paymentsAsync.when(
              loading: () => const SkeletonListLoader(),
              error: (e, _) => ErrorRetryView(
                error: e,
                onRetry: () => ref.invalidate(paymentsStreamProvider),
              ),
              data: (allPayments) {
                final filtered = _methodFilter == 'all'
                    ? allPayments
                    : allPayments
                        .where((p) => p.paymentMethod == _methodFilter)
                        .toList();

                if (filtered.isEmpty) {
                  return EmptyStateView(
                    icon: Icons.payments_outlined,
                    title: 'No payments recorded',
                    message:
                        'Collect payments against open invoices to generate PDF receipts automatically.',
                    actionLabel: canCollect ? s.collectPayment : null,
                    onAction: canCollect
                        ? () => _openCollectSheet(context, invoices, custMap)
                        : null,
                  );
                }

                return ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 90),
                  itemCount: filtered.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (ctx, idx) {
                    final pay = filtered[idx];
                    final cust = custMap[pay.customerId];
                    final inv = invMap[pay.invoiceId];
                    final isReversal = pay.entryType == 'reversal';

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
                                    cust?.fullName ?? 'Customer',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 15,
                                    ),
                                  ),
                                ),
                                Text(
                                  pay.amountPaisa.formatBdt(),
                                  style: TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 16,
                                    color: isReversal
                                        ? AppColors.statusDue
                                        : AppColors.statusPaid,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${pay.receiptNumber}  •  ${inv?.invoiceNumber ?? ''}  •  ${PaymentMethod.fromCode(pay.paymentMethod).label}',
                              style: const TextStyle(
                                fontSize: 12,
                                color: AppColors.cyanAccent,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              '${DateFormat('dd MMM yyyy, hh:mm a').format(pay.paymentDate.toLocal())}${pay.transactionReference.isNotEmpty ? ' • Ref: ${pay.transactionReference}' : ''}',
                              style: const TextStyle(
                                fontSize: 12,
                                color: AppColors.slateText,
                              ),
                            ),
                            if (pay.note.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Text(
                                  pay.note,
                                  style: const TextStyle(fontSize: 12),
                                ),
                              ),
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                StatusBadge.syncStatus(pay.syncStatus),
                                if (pay.isReversed) ...[
                                  const SizedBox(width: 6),
                                  const StatusBadge(
                                    label: 'REVERSED',
                                    color: AppColors.statusPartial,
                                    compact: true,
                                  ),
                                ],
                                const Spacer(),
                                TextButton.icon(
                                  icon: const Icon(Icons.picture_as_pdf_rounded, size: 16),
                                  label: const Text('PDF Receipt'),
                                  onPressed: () => _openReceiptPdf(context, pay, cust, inv),
                                ),
                                if (canReverse && !isReversal && !pay.isReversed)
                                  TextButton.icon(
                                    style: TextButton.styleFrom(
                                      foregroundColor: AppColors.statusDue,
                                    ),
                                    icon: const Icon(Icons.undo_rounded, size: 16),
                                    label: const Text('Reverse'),
                                    onPressed: () => _reversePaymentDialog(context, pay),
                                  ),
                              ],
                            ),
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
      ),
    );
  }

  Future<void> _openCollectSheet(
    BuildContext context,
    List<Invoice> allInvoices,
    Map<String, Customer> custMap,
  ) async {
    final openInvoices = allInvoices
        .where((i) =>
            i.status != InvoiceStatus.cancelled && i.remainingPaisa > 0)
        .toList();
    if (openInvoices.isEmpty) {
      showAppSnackBar(
        context,
        'No unpaid invoices available. Generate monthly bills first.',
      );
      return;
    }

    Invoice selectedInv = openInvoices.first;
    final amountCtrl = TextEditingController(
      text: Money(selectedInv.remainingPaisa).toInputString(),
    );
    final refCtrl = TextEditingController();
    final noteCtrl = TextEditingController();
    PaymentMethod method = PaymentMethod.cash;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setMState) => Padding(
          padding: EdgeInsets.only(
            left: 16,
            right: 16,
            top: 16,
            bottom: MediaQuery.of(ctx).viewInsets.bottom + 20,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Collect Payment',
                  style: Theme.of(ctx)
                      .textTheme
                      .titleLarge
                      ?.copyWith(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<Invoice>(
                  initialValue: selectedInv,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Select Open Invoice *'),
                  items: openInvoices.map((i) {
                    final c = custMap[i.customerId];
                    return DropdownMenuItem(
                      value: i,
                      child: Text(
                        '${c?.fullName ?? i.customerId} • ${i.invoiceNumber} (Due ${i.remainingPaisa.formatBdt()})',
                        overflow: TextOverflow.ellipsis,
                      ),
                    );
                  }).toList(),
                  onChanged: (v) {
                    if (v == null) return;
                    setMState(() {
                      selectedInv = v;
                      amountCtrl.text = Money(v.remainingPaisa).toInputString();
                    });
                  },
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: amountCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'Amount (BDT — Full or Partial) *',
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
                  onChanged: (v) => setMState(() => method = v ?? PaymentMethod.cash),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: refCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Transaction Reference (bKash / Nagad / Rocket / Bank)',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: noteCtrl,
                  decoration: const InputDecoration(labelText: 'Note'),
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  icon: const Icon(Icons.check_circle_rounded),
                  label: const Text('Confirm & Generate Receipt'),
                  onPressed: () async {
                    final session =
                        ref.read(sessionControllerProvider).valueOrNull!;
                    try {
                      final paisa = Money.parseBdt(amountCtrl.text).paisa;
                      final res = await ref.read(paymentEngineProvider).recordPayment(
                            organizationId: session.organization.id,
                            invoiceId: selectedInv.id,
                            amountPaisa: paisa,
                            method: method,
                            receivedBy: session.profile.id,
                            rbac: session.rbac,
                            transactionReference: refCtrl.text,
                            note: noteCtrl.text,
                          );
                      ref.read(dataRefreshTickProvider.notifier).state++;
                      if (ctx.mounted) Navigator.of(ctx).pop();
                      if (context.mounted) {
                        showAppSnackBar(
                          context,
                          'Receipt ${res.receipt.receiptNumber} issued (${res.payment.amountPaisa.formatBdt()}).',
                        );
                      }
                    } catch (e) {
                      if (context.mounted) {
                        showAppSnackBar(context, e.toString(), isError: true);
                      }
                    }
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _openReceiptPdf(
    BuildContext context,
    Payment pay,
    Customer? cust,
    Invoice? inv,
  ) async {
    if (cust == null || inv == null) return;
    final session = ref.read(sessionControllerProvider).valueOrNull!;
    final db = ref.read(appDatabaseProvider);
    final items = await (db.select(db.invoiceItems)
          ..where((t) => t.invoiceId.equals(inv.id)))
        .get();
    final collector = await (db.select(db.profiles)
          ..where((t) => t.id.equals(pay.receivedBy)))
        .getSingleOrNull();

    final pdfDoc = await ref.read(receiptPdfServiceProvider).buildPaymentReceiptPdf(
          organization: session.organization,
          customer: cust,
          invoice: inv,
          items: items,
          payment: pay,
          collectorName: collector?.fullName ?? session.profile.fullName,
        );

    await Printing.layoutPdf(
      name: pdfDoc.fileName,
      onLayout: (_) async => pdfDoc.bytes,
    );
  }

  Future<void> _reversePaymentDialog(BuildContext context, Payment pay) async {
    final reasonCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Reverse ${pay.receiptNumber}?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Finalized payments are never deleted. This creates an append-only compensating reversal entry and restores the invoice balance.',
              style: TextStyle(fontSize: 13),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: reasonCtrl,
              decoration: const InputDecoration(labelText: 'Reversal Reason *'),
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
            child: const Text('Confirm Reversal'),
          ),
        ],
      ),
    );

    if (ok != true) return;
    final session = ref.read(sessionControllerProvider).valueOrNull!;
    try {
      await ref.read(paymentEngineProvider).reversePayment(
            organizationId: session.organization.id,
            originalPaymentId: pay.id,
            reason: reasonCtrl.text,
            actorId: session.profile.id,
            rbac: session.rbac,
          );
      ref.read(dataRefreshTickProvider.notifier).state++;
      if (context.mounted) {
        showAppSnackBar(context, 'Payment reversed with compensating ledger entry.');
      }
    } catch (e) {
      if (context.mounted) showAppSnackBar(context, e.toString(), isError: true);
    }
  }
}
