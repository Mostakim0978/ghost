// Copyright (c) 2026 Mostakim. All Rights Reserved.
// Proprietary and confidential.

import 'dart:io';

import 'package:billmaster_pro/core/l10n/app_localizations.dart';
import 'package:billmaster_pro/core/security/rbac.dart';
import 'package:billmaster_pro/core/utils/billing_clock.dart';
import 'package:billmaster_pro/core/utils/money.dart';
import 'package:billmaster_pro/features/reports/domain/report_engine.dart';
import 'package:billmaster_pro/shared/providers/app_providers.dart';
import 'package:billmaster_pro/shared/themes/app_theme.dart';
import 'package:billmaster_pro/shared/widgets/common_widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';

class ReportsScreen extends ConsumerStatefulWidget {
  const ReportsScreen({super.key});

  @override
  ConsumerState<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends ConsumerState<ReportsScreen> {
  ReportType _selectedType = ReportType.monthlyCollection;
  late BillingDate _fromDate;
  late BillingDate _toDate;

  @override
  void initState() {
    super.initState();
    final today = BillingClock().today();
    _fromDate = BillingDate(today.year, today.month, 1);
    _toDate = BillingDate(
      today.year,
      today.month,
      BillingClock.daysInMonth(today.year, today.month),
    );
  }

  void _applyPreset(ReportType type) {
    final today = BillingClock().today();
    setState(() {
      _selectedType = type;
      if (type == ReportType.dailyCollection) {
        _fromDate = today;
        _toDate = today;
      } else if (type == ReportType.yearlyCollection) {
        _fromDate = BillingDate(today.year, 1, 1);
        _toDate = BillingDate(today.year, 12, 31);
      } else {
        _fromDate = BillingDate(today.year, today.month, 1);
        _toDate = BillingDate(
          today.year,
          today.month,
          BillingClock.daysInMonth(today.year, today.month),
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final session = ref.watch(sessionControllerProvider).valueOrNull;
    if (session == null) return const SizedBox.shrink();
    final canExport = session.rbac.hasPermission(AppPermissions.reportsExport);

    return Scaffold(
      appBar: AppBar(title: Text(s.reports)),
      body: FutureBuilder<GeneratedReport>(
        future: ref.read(reportEngineProvider).generateReport(
              organizationId: session.organization.id,
              type: _selectedType,
              fromDate: _fromDate,
              toDate: _toDate,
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
          final report = snap.data!;

          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              // Report Selector
              DropdownButtonFormField<ReportType>(
                initialValue: _selectedType,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Select Financial / Staff Report',
                  prefixIcon: Icon(Icons.analytics_outlined),
                ),
                items: ReportType.values
                    .map((t) => DropdownMenuItem(value: t, child: Text(t.title)))
                    .toList(),
                onChanged: (v) {
                  if (v != null) _applyPreset(v);
                },
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.date_range_rounded, size: 16),
                      label: Text('${_fromDate.isoDate} → ${_toDate.isoDate}'),
                      onPressed: () async {
                        final range = await showDateRangePicker(
                          context: context,
                          firstDate: DateTime(2020),
                          lastDate: DateTime(2035),
                          initialDateRange: DateTimeRange(
                            start: DateTime(_fromDate.year, _fromDate.month, _fromDate.day),
                            end: DateTime(_toDate.year, _toDate.month, _toDate.day),
                          ),
                        );
                        if (range != null) {
                          setState(() {
                            _fromDate = BillingDate(
                              range.start.year,
                              range.start.month,
                              range.start.day,
                            );
                            _toDate = BillingDate(
                              range.end.year,
                              range.end.month,
                              range.end.day,
                            );
                          });
                        }
                      },
                    ),
                  ),
                ],
              ),
              if (canExport) ...[
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        icon: const Icon(Icons.picture_as_pdf_rounded, size: 16),
                        label: Text(s.exportPdf),
                        onPressed: () async {
                          final bytes = await ref.read(reportEngineProvider).exportReportPdf(
                                organization: session.organization,
                                report: report,
                              );
                          await Printing.layoutPdf(
                            name: '${report.type.name}_${_fromDate.isoDate}.pdf',
                            onLayout: (_) async => bytes,
                          );
                        },
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: ElevatedButton.icon(
                        icon: const Icon(Icons.table_chart_rounded, size: 16),
                        label: Text(s.exportExcel),
                        onPressed: () async {
                          try {
                            final bytes = ref.read(reportEngineProvider).exportReportExcel(
                                  organization: session.organization,
                                  report: report,
                                );
                            final dir = await getApplicationDocumentsDirectory();
                            final filePath = p.join(
                              dir.path,
                              'ghost_${report.type.name}_${_fromDate.isoDate}.xlsx',
                            );
                            await File(filePath).writeAsBytes(bytes);
                            await Share.shareXFiles(
                              [XFile(filePath)],
                              subject: report.type.title,
                            );
                            if (context.mounted) {
                              showAppSnackBar(context, 'Excel exported to $filePath');
                            }
                          } catch (e) {
                            if (context.mounted) {
                              showAppSnackBar(context, e.toString(), isError: true);
                            }
                          }
                        },
                      ),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 14),

              // Separated Accounting Metrics (Collected Cash vs Recognized Revenue vs Outstanding)
              GridView.count(
                crossAxisCount: 2,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                crossAxisSpacing: 10,
                mainAxisSpacing: 10,
                childAspectRatio: 1.65,
                children: [
                  KpiMetricCard(
                    title: 'Collected Cash',
                    value: report.summary.collectedCashPaisa.formatBdt(),
                    icon: Icons.payments_rounded,
                    accentColor: AppColors.statusPaid,
                  ),
                  KpiMetricCard(
                    title: 'Recognized Revenue',
                    value: report.summary.recognizedRevenuePaisa.formatBdt(),
                    icon: Icons.receipt_long_rounded,
                    accentColor: AppColors.cyanAccent,
                  ),
                  KpiMetricCard(
                    title: 'Outstanding Balance',
                    value: report.summary.outstandingBalancePaisa.formatBdt(),
                    icon: Icons.warning_amber_rounded,
                    accentColor: AppColors.statusDue,
                  ),
                  KpiMetricCard(
                    title: 'Period Expenses',
                    value: report.summary.totalExpensesPaisa.formatBdt(),
                    subtitle: 'Net: ${report.summary.netCashFlowPaisa.formatBdt()}',
                    icon: Icons.trending_down_rounded,
                    accentColor: AppColors.statusPartial,
                  ),
                ],
              ),
              const SizedBox(height: 16),

              SectionHeader(title: '${report.type.title} (${report.rows.length} rows)'),
              if (report.rows.isEmpty)
                const Card(
                  child: Padding(
                    padding: EdgeInsets.all(20),
                    child: Text('No records found for this date range.'),
                  ),
                )
              else
                Card(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: DataTable(
                      columns: report.headers
                          .map((h) => DataColumn(
                                label: Text(
                                  h,
                                  style: const TextStyle(fontWeight: FontWeight.w700),
                                ),
                              ))
                          .toList(),
                      rows: report.rows
                          .map((r) => DataRow(
                                cells: r.cells.map((c) => DataCell(Text(c))).toList(),
                              ))
                          .toList(),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
