// Copyright (c) 2026 Mostakim. All Rights Reserved.
// Proprietary and confidential.

import 'package:billmaster_pro/core/l10n/app_localizations.dart';
import 'package:billmaster_pro/core/security/rbac.dart';
import 'package:billmaster_pro/core/utils/money.dart';
import 'package:billmaster_pro/core/utils/validators.dart';
import 'package:billmaster_pro/features/expenses/data/expense_repository.dart';
import 'package:billmaster_pro/features/payments/domain/payment_engine.dart';
import 'package:billmaster_pro/shared/providers/app_providers.dart';
import 'package:billmaster_pro/shared/themes/app_theme.dart';
import 'package:billmaster_pro/shared/widgets/common_widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

class ExpensesScreen extends ConsumerWidget {
  const ExpensesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = AppStrings.of(context);
    final session = ref.watch(sessionControllerProvider).valueOrNull;
    final expensesAsync = ref.watch(expensesStreamProvider);
    if (session == null) return const SizedBox.shrink();

    final canWrite = session.rbac.hasPermission(AppPermissions.expensesWrite);

    return Scaffold(
      appBar: AppBar(title: Text(s.expenses)),
      floatingActionButton: canWrite
          ? FloatingActionButton.extended(
              onPressed: () => _openAddExpenseDialog(context, ref),
              icon: const Icon(Icons.add_rounded),
              label: Text(s.addExpense),
            )
          : null,
      body: expensesAsync.when(
        loading: () => const SkeletonListLoader(),
        error: (e, _) => ErrorRetryView(
          error: e,
          onRetry: () => ref.invalidate(expensesStreamProvider),
        ),
        data: (expenses) {
          final totalPaisa = expenses.fold<int>(0, (sum, e) => sum + e.amountPaisa);

          if (expenses.isEmpty) {
            return EmptyStateView(
              icon: Icons.receipt_long_outlined,
              title: 'No expenses recorded',
              message:
                  'Track bandwidth, hardware, salaries, rent, and maintenance costs in BDT.',
              actionLabel: canWrite ? s.addExpense : null,
              onAction: canWrite ? () => _openAddExpenseDialog(context, ref) : null,
            );
          }

          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 90),
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Total Recorded Expenses',
                            style: TextStyle(color: AppColors.slateText, fontSize: 12),
                          ),
                          SizedBox(height: 2),
                          Text(
                            'Included in net cash flow reports',
                            style: TextStyle(fontSize: 11, color: AppColors.slateText),
                          ),
                        ],
                      ),
                      Text(
                        totalPaisa.formatBdt(),
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          color: AppColors.statusPartial,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              ...expenses.map((e) => Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Card(
                      child: ListTile(
                        title: Text(
                          e.title,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        subtitle: Text(
                          '${e.category} • ${PaymentMethod.fromCode(e.paymentMethod).label} • ${DateFormat('dd MMM yyyy').format(e.expenseDate.toLocal())}${e.vendor.isNotEmpty ? ' • ${e.vendor}' : ''}',
                          style: const TextStyle(fontSize: 12),
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              e.amountPaisa.formatBdt(),
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                color: AppColors.statusDue,
                              ),
                            ),
                            if (canWrite)
                              IconButton(
                                icon: const Icon(Icons.delete_outline_rounded, size: 18),
                                onPressed: () async {
                                  final ok = await showConfirmDialog(
                                    context,
                                    title: 'Delete Expense?',
                                    message: 'This soft-deletes the expense and logs the change in audit history.',
                                    confirmLabel: 'Delete',
                                    destructive: true,
                                  );
                                  if (!ok) return;
                                  await ref.read(expenseRepositoryProvider).softDeleteExpense(
                                        organizationId: session.organization.id,
                                        expenseId: e.id,
                                        actorId: session.profile.id,
                                        rbac: session.rbac,
                                      );
                                  ref.read(dataRefreshTickProvider.notifier).state++;
                                },
                              ),
                          ],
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

  Future<void> _openAddExpenseDialog(BuildContext context, WidgetRef ref) async {
    final formKey = GlobalKey<FormState>();
    final titleCtrl = TextEditingController();
    final amountCtrl = TextEditingController();
    final vendorCtrl = TextEditingController();
    final notesCtrl = TextEditingController();
    String category = ExpenseCategories.defaults.first;
    PaymentMethod method = PaymentMethod.cash;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDState) => AlertDialog(
          title: const Text('Record Expense'),
          content: Form(
            key: formKey,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButtonFormField<String>(
                    initialValue: category,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Category'),
                    items: ExpenseCategories.defaults
                        .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                        .toList(),
                    onChanged: (v) =>
                        setDState(() => category = v ?? ExpenseCategories.defaults.first),
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: titleCtrl,
                    decoration: const InputDecoration(labelText: 'Expense Title *'),
                    validator: (v) =>
                        Validators.requiredText(v, fieldName: 'Expense title'),
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: amountCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'Amount (BDT) *',
                      prefixText: '৳ ',
                    ),
                    validator: (v) => Validators.positiveBdtAmount(v),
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
                  TextFormField(
                    controller: vendorCtrl,
                    decoration: const InputDecoration(labelText: 'Vendor / Payee'),
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: notesCtrl,
                    decoration: const InputDecoration(labelText: 'Notes'),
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
      await ref.read(expenseRepositoryProvider).addExpense(
            organizationId: session.organization.id,
            category: category,
            title: titleCtrl.text,
            amountPaisa: Money.parseBdt(amountCtrl.text).paisa,
            paymentMethod: method,
            vendor: vendorCtrl.text,
            notes: notesCtrl.text,
            actorId: session.profile.id,
            rbac: session.rbac,
          );
      ref.read(dataRefreshTickProvider.notifier).state++;
      if (context.mounted) showAppSnackBar(context, 'Expense recorded.');
    } catch (e) {
      if (context.mounted) showAppSnackBar(context, e.toString(), isError: true);
    }
  }
}
