// Copyright (c) 2026 Mostakim. All Rights Reserved.
// Proprietary and confidential.

import 'package:billmaster_pro/core/l10n/app_localizations.dart';
import 'package:billmaster_pro/core/utils/money.dart';
import 'package:billmaster_pro/features/payments/domain/payment_engine.dart';
import 'package:billmaster_pro/features/reports/domain/report_engine.dart';
import 'package:billmaster_pro/shared/providers/app_providers.dart';
import 'package:billmaster_pro/shared/themes/app_theme.dart';
import 'package:billmaster_pro/shared/widgets/common_widgets.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

class DashboardScreen extends ConsumerStatefulWidget {
  const DashboardScreen({
    super.key,
    required this.onNavigateTab,
    required this.onOpenSyncCenter,
    required this.onOpenOrganizations,
  });

  final ValueChanged<int> onNavigateTab;
  final VoidCallback onOpenSyncCenter;
  final VoidCallback onOpenOrganizations;

  @override
  ConsumerState<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends ConsumerState<DashboardScreen> {
  int _chartHorizon = 0; // 0 = Daily, 1 = Monthly, 2 = Yearly

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final session = ref.watch(sessionControllerProvider).valueOrNull;
    final analyticsAsync = ref.watch(dashboardAnalyticsProvider);
    final paymentsAsync = ref.watch(paymentsStreamProvider);
    final syncSummary = ref.watch(syncQueueSummaryProvider).valueOrNull;
    final online = ref.watch(onlineStatusProvider).valueOrNull ?? false;

    if (session == null) return const SizedBox.shrink();

    return Scaffold(
      appBar: AppBar(
        title: InkWell(
          onTap: widget.onOpenOrganizations,
          borderRadius: BorderRadius.circular(8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Text(
                      session.organization.name,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                    ),
                  ),
                  const SizedBox(width: 4),
                  const Icon(Icons.keyboard_arrow_down_rounded, size: 18),
                ],
              ),
              Text(
                '${session.profile.fullName} • ${session.member.roleCode.toUpperCase()} • BDT (৳)',
                style: const TextStyle(
                  fontSize: 11,
                  color: AppColors.cyanSoft,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
        actions: [
          InkWell(
            onTap: widget.onOpenSyncCenter,
            borderRadius: BorderRadius.circular(20),
            child: Container(
              margin: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: (online ? AppColors.statusPaid : AppColors.statusPartial)
                    .withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: (online ? AppColors.statusPaid : AppColors.statusPartial)
                      .withValues(alpha: 0.5),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    online ? Icons.cloud_done_rounded : Icons.cloud_off_rounded,
                    size: 14,
                    color: online ? AppColors.statusPaid : AppColors.statusPartial,
                  ),
                  const SizedBox(width: 5),
                  Text(
                    syncSummary != null && syncSummary.unsyncedTotal > 0
                        ? '${syncSummary.unsyncedTotal} queued'
                        : (online ? 'Online' : 'Offline'),
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: online ? AppColors.statusPaid : AppColors.statusPartial,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.read(dataRefreshTickProvider.notifier).state++;
          await ref
              .read(billingEngineProvider)
              .refreshOverdueStatuses(session.organization.id);
        },
        child: analyticsAsync.when(
          loading: () => const SkeletonListLoader(itemCount: 6),
          error: (e, _) => ErrorRetryView(
            error: e,
            onRetry: () => ref.read(dataRefreshTickProvider.notifier).state++,
          ),
          data: (analytics) {
            if (analytics == null) return const SkeletonListLoader();
            final recentPayments = (paymentsAsync.valueOrNull ?? const [])
                .take(5)
                .toList();

            return LayoutBuilder(
              builder: (context, constraints) {
                final cols = constraints.maxWidth >= 900
                    ? 4
                    : constraints.maxWidth >= 600
                        ? 3
                        : 2;

                return ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    // Hero Financial Banner
                    _HeroFinancialCard(
                      analytics: analytics,
                      s: s,
                      onCollectTap: () => widget.onNavigateTab(3),
                      onBillsTap: () => widget.onNavigateTab(2),
                    ),
                    const SizedBox(height: 16),

                    // KPI Grid covering all 12 core numerical dashboard metrics
                    GridView.count(
                      crossAxisCount: cols,
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      mainAxisSpacing: 10,
                      crossAxisSpacing: 10,
                      childAspectRatio: 1.42,
                      children: [
                        KpiMetricCard(
                          title: s.todaysCollection,
                          value: analytics.todaysCollectionPaisa.formatBdt(),
                          icon: Icons.today_rounded,
                          accentColor: AppColors.statusPaid,
                          onTap: () => widget.onNavigateTab(3),
                        ),
                        KpiMetricCard(
                          title: s.monthlyCollection,
                          value: analytics.monthlyCollectionPaisa.formatBdt(),
                          icon: Icons.account_balance_wallet_rounded,
                          accentColor: AppColors.cyanAccent,
                          onTap: () => widget.onNavigateTab(3),
                        ),
                        KpiMetricCard(
                          title: s.totalOutstanding,
                          value: analytics.totalOutstandingPaisa.formatBdt(),
                          icon: Icons.pending_actions_rounded,
                          accentColor: AppColors.statusDue,
                          onTap: () => widget.onNavigateTab(2),
                        ),
                        KpiMetricCard(
                          title: s.monthlyExpenses,
                          value: analytics.monthlyExpensesPaisa.formatBdt(),
                          icon: Icons.trending_down_rounded,
                          accentColor: AppColors.statusPartial,
                        ),
                        KpiMetricCard(
                          title: s.upcomingDue,
                          value: analytics.upcomingDuePaisa.formatBdt(),
                          icon: Icons.event_available_rounded,
                          accentColor: AppColors.blueLight,
                          onTap: () => widget.onNavigateTab(2),
                        ),
                        KpiMetricCard(
                          title: s.totalCustomers,
                          value: '${analytics.totalCustomers}',
                          subtitle: '${analytics.activeCustomers} ${s.activeCustomers}',
                          icon: Icons.people_alt_rounded,
                          accentColor: AppColors.bluePrimary,
                          onTap: () => widget.onNavigateTab(1),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),

                    // Invoice Status Breakdown Strip
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SectionHeader(
                              title: '${s.totalInvoices} (${analytics.totalInvoices})',
                              trailing: TextButton(
                                onPressed: () => widget.onNavigateTab(2),
                                child: const Text('View Bills'),
                              ),
                            ),
                            Row(
                              children: [
                                _InvoiceStatPill(
                                  label: s.paidInvoices,
                                  count: analytics.paidInvoices,
                                  color: AppColors.statusPaid,
                                ),
                                const SizedBox(width: 8),
                                _InvoiceStatPill(
                                  label: s.partialInvoices,
                                  count: analytics.partialInvoices,
                                  color: AppColors.statusPartial,
                                ),
                                const SizedBox(width: 8),
                                _InvoiceStatPill(
                                  label: s.dueInvoices,
                                  count: analytics.dueInvoices,
                                  color: AppColors.blueLight,
                                ),
                                const SizedBox(width: 8),
                                _InvoiceStatPill(
                                  label: s.overdueInvoices,
                                  count: analytics.overdueInvoices,
                                  color: AppColors.statusDue,
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),

                    // Daily / Monthly / Yearly Performance Chart
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SectionHeader(
                              title: s.performance,
                              trailing: SegmentedButton<int>(
                                style: const ButtonStyle(
                                  visualDensity: VisualDensity.compact,
                                ),
                                segments: const [
                                  ButtonSegment(value: 0, label: Text('Daily')),
                                  ButtonSegment(value: 1, label: Text('Monthly')),
                                  ButtonSegment(value: 2, label: Text('Yearly')),
                                ],
                                selected: {_chartHorizon},
                                onSelectionChanged: (v) =>
                                    setState(() => _chartHorizon = v.first),
                              ),
                            ),
                            const SizedBox(height: 12),
                            SizedBox(
                              height: 200,
                              child: _PerformanceBarChart(
                                points: switch (_chartHorizon) {
                                  0 => analytics.dailyTrendPaisa,
                                  1 => analytics.monthlyTrendPaisa,
                                  _ => analytics.yearlyTrendPaisa,
                                },
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),

                    // Staff Collection Summary
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SectionHeader(title: s.staffSummary),
                            if (analytics.staffSummary.isEmpty)
                              const Text(
                                'No staff collections recorded this month yet.',
                                style: TextStyle(color: AppColors.slateText),
                              )
                            else
                              ...analytics.staffSummary.map(
                                (st) => ListTile(
                                  contentPadding: EdgeInsets.zero,
                                  leading: CircleAvatar(
                                    backgroundColor:
                                        AppColors.bluePrimary.withValues(alpha: 0.15),
                                    child: Text(
                                      st.staffName.isEmpty
                                          ? 'S'
                                          : st.staffName[0].toUpperCase(),
                                      style: const TextStyle(
                                        color: AppColors.cyanAccent,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                  title: Text(
                                    st.staffName,
                                    style: const TextStyle(fontWeight: FontWeight.w600),
                                  ),
                                  subtitle: Text(
                                    '${st.roleCode.toUpperCase()} • ${st.paymentCount} receipts',
                                    style: const TextStyle(fontSize: 12),
                                  ),
                                  trailing: Text(
                                    st.totalCollectedPaisa.formatBdt(),
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                      color: AppColors.statusPaid,
                                      fontSize: 14,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),

                    // Recent Payments
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SectionHeader(
                              title: s.recentPayments,
                              trailing: TextButton(
                                onPressed: () => widget.onNavigateTab(3),
                                child: const Text('See All'),
                              ),
                            ),
                            if (recentPayments.isEmpty)
                              const Text(
                                'No payments recorded yet. Collect a payment to view recent activity.',
                                style: TextStyle(color: AppColors.slateText),
                              )
                            else
                              ...recentPayments.map((p) {
                                final isRev = p.entryType == 'reversal';
                                return ListTile(
                                  contentPadding: EdgeInsets.zero,
                                  leading: Icon(
                                    isRev
                                        ? Icons.undo_rounded
                                        : Icons.payments_rounded,
                                    color: isRev
                                        ? AppColors.statusDue
                                        : AppColors.statusPaid,
                                  ),
                                  title: Text(
                                    p.receiptNumber,
                                    style: const TextStyle(fontWeight: FontWeight.w600),
                                  ),
                                  subtitle: Text(
                                    '${PaymentMethod.fromCode(p.paymentMethod).label} • ${DateFormat('dd MMM, hh:mm a').format(p.paymentDate.toLocal())}',
                                    style: const TextStyle(fontSize: 12),
                                  ),
                                  trailing: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    crossAxisAlignment: CrossAxisAlignment.end,
                                    children: [
                                      Text(
                                        p.amountPaisa.formatBdt(),
                                        style: TextStyle(
                                          fontWeight: FontWeight.w800,
                                          color: isRev
                                              ? AppColors.statusDue
                                              : AppColors.statusPaid,
                                        ),
                                      ),
                                      StatusBadge.syncStatus(p.syncStatus),
                                    ],
                                  ),
                                );
                              }),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 24),
                  ],
                );
              },
            );
          },
        ),
      ),
    );
  }
}

class _HeroFinancialCard extends StatelessWidget {
  const _HeroFinancialCard({
    required this.analytics,
    required this.s,
    required this.onCollectTap,
    required this.onBillsTap,
  });

  final DashboardAnalytics analytics;
  final AppStrings s;
  final VoidCallback onCollectTap;
  final VoidCallback onBillsTap;

  @override
  Widget build(BuildContext context) {
    final netCash =
        analytics.monthlyCollectionPaisa - analytics.monthlyExpensesPaisa;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [AppColors.navy800, AppColors.bluePrimary],
        ),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.cyanAccent.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Monthly Net Cash Position',
                style: TextStyle(
                  color: Color(0xFFCBD5E1),
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Text(
                  'Asia/Dhaka',
                  style: TextStyle(color: Colors.white, fontSize: 10.5),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            netCash.formatBdt(),
            style: const TextStyle(
              color: Colors.white,
              fontSize: 28,
              fontWeight: FontWeight.w800,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.cyanAccent,
                    foregroundColor: AppColors.navy950,
                  ),
                  onPressed: onCollectTap,
                  icon: const Icon(Icons.payments_rounded, size: 18),
                  label: Text(s.collectPayment),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    side: BorderSide(color: Colors.white.withValues(alpha: 0.45)),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onPressed: onBillsTap,
                  icon: const Icon(Icons.receipt_long_rounded, size: 18),
                  label: Text(s.generateBills),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _InvoiceStatPill extends StatelessWidget {
  const _InvoiceStatPill({
    required this.label,
    required this.count,
    required this.color,
  });

  final String label;
  final int count;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withValues(alpha: 0.35)),
        ),
        child: Column(
          children: [
            Text(
              '$count',
              style: TextStyle(
                color: color,
                fontSize: 18,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: color,
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PerformanceBarChart extends StatelessWidget {
  const _PerformanceBarChart({required this.points});

  final List<({String label, int amountPaisa})> points;

  @override
  Widget build(BuildContext context) {
    final maxPaisa = points.fold<int>(
      10000,
      (m, p) => p.amountPaisa > m ? p.amountPaisa : m,
    );
    final maxTaka = (maxPaisa / 100.0) * 1.15;

    return BarChart(
      BarChartData(
        maxY: maxTaka,
        alignment: BarChartAlignment.spaceAround,
        gridData: FlGridData(
          show: true,
          drawVerticalLine: false,
          getDrawingHorizontalLine: (_) => FlLine(
            color: AppColors.slateText.withValues(alpha: 0.18),
            strokeWidth: 1,
          ),
        ),
        borderData: FlBorderData(show: false),
        titlesData: FlTitlesData(
          topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 48,
              getTitlesWidget: (val, _) => Text(
                '৳${val.toInt()}',
                style: const TextStyle(fontSize: 10, color: AppColors.slateText),
              ),
            ),
          ),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              getTitlesWidget: (val, _) {
                final idx = val.toInt();
                if (idx < 0 || idx >= points.length) return const SizedBox.shrink();
                return Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    points[idx].label,
                    style: const TextStyle(fontSize: 10, color: AppColors.slateText),
                  ),
                );
              },
            ),
          ),
        ),
        barGroups: [
          for (int i = 0; i < points.length; i++)
            BarChartGroupData(
              x: i,
              barRods: [
                BarChartRodData(
                  toY: points[i].amountPaisa / 100.0,
                  width: 18,
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(6)),
                  gradient: const LinearGradient(
                    begin: Alignment.bottomCenter,
                    end: Alignment.topCenter,
                    colors: [AppColors.bluePrimary, AppColors.cyanAccent],
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}
