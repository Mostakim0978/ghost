// Copyright (c) 2026 Mostakim. All Rights Reserved.
// Proprietary and confidential.

import 'package:billmaster_pro/core/database/app_database.dart';
import 'package:billmaster_pro/core/utils/billing_clock.dart';
import 'package:billmaster_pro/core/utils/money.dart';
import 'package:billmaster_pro/features/billing/domain/billing_engine.dart';
import 'package:billmaster_pro/features/payments/domain/payment_engine.dart';
import 'package:drift/drift.dart';
import 'package:excel/excel.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

enum ReportType {
  dailyCollection('Daily Collection Report'),
  monthlyCollection('Monthly Collection Report'),
  yearlyCollection('Yearly Collection Report'),
  customerDue('Customer Due Report'),
  serviceRevenue('Service-wise Revenue Report'),
  staffCollection('Staff-wise Collection Report'),
  paymentMethod('Payment Method Report'),
  expenseReport('Expense Report'),
  outstandingReport('Outstanding Report');

  const ReportType(this.title);
  final String title;
}

/// Explicitly separates Collected Cash, Recognized Revenue (Billed),
/// Outstanding Balances, and Expenses so accounting figures are never conflated.
class FinancialSummaryMetrics {
  const FinancialSummaryMetrics({
    required this.collectedCashPaisa,
    required this.recognizedRevenuePaisa,
    required this.outstandingBalancePaisa,
    required this.totalExpensesPaisa,
    required this.netCashFlowPaisa,
  });

  final int collectedCashPaisa;
  final int recognizedRevenuePaisa;
  final int outstandingBalancePaisa;
  final int totalExpensesPaisa;
  final int netCashFlowPaisa;
}

class ReportTableRow {
  const ReportTableRow(this.cells);
  final List<String> cells;
}

class GeneratedReport {
  const GeneratedReport({
    required this.type,
    required this.periodLabel,
    required this.summary,
    required this.headers,
    required this.rows,
  });

  final ReportType type;
  final String periodLabel;
  final FinancialSummaryMetrics summary;
  final List<String> headers;
  final List<ReportTableRow> rows;
}

class StaffCollectionStat {
  const StaffCollectionStat({
    required this.staffId,
    required this.staffName,
    required this.roleCode,
    required this.paymentCount,
    required this.totalCollectedPaisa,
    required this.byMethodPaisa,
  });

  final String staffId;
  final String staffName;
  final String roleCode;
  final int paymentCount;
  final int totalCollectedPaisa;
  final Map<String, int> byMethodPaisa;
}

class DashboardAnalytics {
  const DashboardAnalytics({
    required this.totalCustomers,
    required this.activeCustomers,
    required this.totalInvoices,
    required this.paidInvoices,
    required this.partialInvoices,
    required this.dueInvoices,
    required this.overdueInvoices,
    required this.todaysCollectionPaisa,
    required this.monthlyCollectionPaisa,
    required this.totalOutstandingPaisa,
    required this.monthlyExpensesPaisa,
    required this.upcomingDuePaisa,
    required this.dailyTrendPaisa,
    required this.monthlyTrendPaisa,
    required this.yearlyTrendPaisa,
    required this.staffSummary,
  });

  final int totalCustomers;
  final int activeCustomers;
  final int totalInvoices;
  final int paidInvoices;
  final int partialInvoices;
  final int dueInvoices;
  final int overdueInvoices;
  final int todaysCollectionPaisa;
  final int monthlyCollectionPaisa;
  final int totalOutstandingPaisa;
  final int monthlyExpensesPaisa;
  final int upcomingDuePaisa;
  final List<({String label, int amountPaisa})> dailyTrendPaisa;
  final List<({String label, int amountPaisa})> monthlyTrendPaisa;
  final List<({String label, int amountPaisa})> yearlyTrendPaisa;
  final List<StaffCollectionStat> staffSummary;
}

class ReportEngine {
  ReportEngine(this.db, {BillingClock? clock}) : clock = clock ?? BillingClock();

  final AppDatabase db;
  final BillingClock clock;

  Future<DashboardAnalytics> buildDashboardAnalytics(String organizationId) async {
    final org = await (db.select(db.organizations)
          ..where((t) => t.id.equals(organizationId)))
        .getSingleOrNull();
    final orgClock = BillingClock(
      timeZoneName: org?.timezone ?? BillingClock.defaultTimeZone,
      nowUtcProvider: clock.nowUtc,
    );
    final today = orgClock.today();

    final customers = await (db.select(db.customers)
          ..where((t) =>
              t.organizationId.equals(organizationId) & t.deletedAt.isNull()))
        .get();
    final activeCustomers =
        customers.where((c) => c.accountStatus == 'active').length;

    final invoices = await (db.select(db.invoices)
          ..where((t) =>
              t.organizationId.equals(organizationId) &
              t.status.equals(InvoiceStatus.cancelled).not()))
        .get();

    int paidCount = 0;
    int partialCount = 0;
    int dueCount = 0;
    int overdueCount = 0;
    int totalOutstanding = 0;
    int upcomingDue = 0;

    for (final inv in invoices) {
      totalOutstanding += inv.remainingPaisa;
      final dueDate = orgClock.toBillingDate(inv.dueDate);
      switch (inv.status) {
        case InvoiceStatus.paid:
          paidCount++;
        case InvoiceStatus.partial:
          partialCount++;
          if (dueDate >= today) upcomingDue += inv.remainingPaisa;
        case InvoiceStatus.overdue:
          overdueCount++;
        case InvoiceStatus.due:
          if (dueDate < today) {
            overdueCount++;
          } else {
            dueCount++;
            upcomingDue += inv.remainingPaisa;
          }
      }
    }

    final payments = await (db.select(db.payments)
          ..where((t) => t.organizationId.equals(organizationId)))
        .get();

    int todaysCollection = 0;
    int monthlyCollection = 0;

    for (final pay in payments) {
      final pDate = orgClock.toBillingDate(pay.paymentDate);
      if (pDate == today) {
        todaysCollection += pay.amountPaisa;
      }
      if (pDate.year == today.year && pDate.month == today.month) {
        monthlyCollection += pay.amountPaisa;
      }
    }

    final expenses = await (db.select(db.expenses)
          ..where((t) =>
              t.organizationId.equals(organizationId) & t.deletedAt.isNull()))
        .get();
    int monthlyExpenses = 0;
    for (final exp in expenses) {
      final eDate = orgClock.toBillingDate(exp.expenseDate);
      if (eDate.year == today.year && eDate.month == today.month) {
        monthlyExpenses += exp.amountPaisa;
      }
    }

    // Daily trend (last 7 days in Asia/Dhaka)
    final dailyTrend = <({String label, int amountPaisa})>[];
    for (int i = 6; i >= 0; i--) {
      final d = today.addDays(-i);
      final sum = payments
          .where((p) => orgClock.toBillingDate(p.paymentDate) == d)
          .fold<int>(0, (acc, p) => acc + p.amountPaisa);
      dailyTrend.add((label: '${d.day}/${d.month}', amountPaisa: sum > 0 ? sum : 0));
    }

    // Monthly trend (last 6 months)
    const monthNames = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
    ];
    final monthlyTrend = <({String label, int amountPaisa})>[];
    for (int i = 5; i >= 0; i--) {
      int m = today.month - i;
      int y = today.year;
      while (m <= 0) {
        m += 12;
        y -= 1;
      }
      final sum = payments.where((p) {
        final pd = orgClock.toBillingDate(p.paymentDate);
        return pd.year == y && pd.month == m;
      }).fold<int>(0, (acc, p) => acc + p.amountPaisa);
      monthlyTrend.add((label: monthNames[m - 1], amountPaisa: sum > 0 ? sum : 0));
    }

    // Yearly trend (last 3 years)
    final yearlyTrend = <({String label, int amountPaisa})>[];
    for (int i = 2; i >= 0; i--) {
      final y = today.year - i;
      final sum = payments
          .where((p) => orgClock.toBillingDate(p.paymentDate).year == y)
          .fold<int>(0, (acc, p) => acc + p.amountPaisa);
      yearlyTrend.add((label: '$y', amountPaisa: sum > 0 ? sum : 0));
    }

    final staffStats = await getStaffCollectionReport(
      organizationId: organizationId,
      fromDate: BillingDate(today.year, today.month, 1),
      toDate: BillingDate(
        today.year,
        today.month,
        BillingClock.daysInMonth(today.year, today.month),
      ),
    );

    return DashboardAnalytics(
      totalCustomers: customers.length,
      activeCustomers: activeCustomers,
      totalInvoices: invoices.length,
      paidInvoices: paidCount,
      partialInvoices: partialCount,
      dueInvoices: dueCount,
      overdueInvoices: overdueCount,
      todaysCollectionPaisa: todaysCollection < 0 ? 0 : todaysCollection,
      monthlyCollectionPaisa: monthlyCollection < 0 ? 0 : monthlyCollection,
      totalOutstandingPaisa: totalOutstanding,
      monthlyExpensesPaisa: monthlyExpenses,
      upcomingDuePaisa: upcomingDue,
      dailyTrendPaisa: dailyTrend,
      monthlyTrendPaisa: monthlyTrend,
      yearlyTrendPaisa: yearlyTrend,
      staffSummary: staffStats,
    );
  }

  Future<List<StaffCollectionStat>> getStaffCollectionReport({
    required String organizationId,
    required BillingDate fromDate,
    required BillingDate toDate,
  }) async {
    final members = await (db.select(db.organizationMembers)
          ..where((t) =>
              t.organizationId.equals(organizationId) & t.deletedAt.isNull()))
        .get();
    final profiles = await db.select(db.profiles).get();
    final profileMap = {for (final p in profiles) p.id: p};

    final payments = await (db.select(db.payments)
          ..where((t) => t.organizationId.equals(organizationId)))
        .get();

    final inRange = payments.where((p) {
      final d = clock.toBillingDate(p.paymentDate);
      return d >= fromDate && d <= toDate;
    }).toList();

    final grouped = <String, List<Payment>>{};
    for (final p in inRange) {
      grouped.putIfAbsent(p.receivedBy, () => []).add(p);
    }

    final stats = <StaffCollectionStat>[];
    final seenIds = <String>{};
    for (final m in members) {
      seenIds.add(m.userId);
      final list = grouped[m.userId] ?? const [];
      final byMethod = <String, int>{};
      int total = 0;
      for (final p in list) {
        total += p.amountPaisa;
        byMethod[p.paymentMethod] = (byMethod[p.paymentMethod] ?? 0) + p.amountPaisa;
      }
      stats.add(StaffCollectionStat(
        staffId: m.userId,
        staffName: profileMap[m.userId]?.fullName ?? 'Staff Member',
        roleCode: m.roleCode,
        paymentCount: list.where((p) => p.entryType == 'payment').length,
        totalCollectedPaisa: total,
        byMethodPaisa: byMethod,
      ));
    }

    // Include any historical collector not in current active members
    for (final entry in grouped.entries) {
      if (seenIds.contains(entry.key)) continue;
      final byMethod = <String, int>{};
      int total = 0;
      for (final p in entry.value) {
        total += p.amountPaisa;
        byMethod[p.paymentMethod] = (byMethod[p.paymentMethod] ?? 0) + p.amountPaisa;
      }
      stats.add(StaffCollectionStat(
        staffId: entry.key,
        staffName: profileMap[entry.key]?.fullName ?? 'Staff',
        roleCode: 'staff',
        paymentCount: entry.value.where((p) => p.entryType == 'payment').length,
        totalCollectedPaisa: total,
        byMethodPaisa: byMethod,
      ));
    }

    stats.sort((a, b) => b.totalCollectedPaisa.compareTo(a.totalCollectedPaisa));
    return stats;
  }

  Future<GeneratedReport> generateReport({
    required String organizationId,
    required ReportType type,
    required BillingDate fromDate,
    required BillingDate toDate,
  }) async {
    final periodLabel = '${fromDate.isoDate} to ${toDate.isoDate}';

    final allInvoices = await (db.select(db.invoices)
          ..where((t) =>
              t.organizationId.equals(organizationId) &
              t.status.equals(InvoiceStatus.cancelled).not()))
        .get();
    final allPayments = await (db.select(db.payments)
          ..where((t) => t.organizationId.equals(organizationId)))
        .get();
    final allExpenses = await (db.select(db.expenses)
          ..where((t) =>
              t.organizationId.equals(organizationId) & t.deletedAt.isNull()))
        .get();
    final allCustomers = await (db.select(db.customers)
          ..where((t) => t.organizationId.equals(organizationId)))
        .get();
    final custMap = {for (final c in allCustomers) c.id: c};

    final rangePayments = allPayments.where((p) {
      final d = clock.toBillingDate(p.paymentDate);
      return d >= fromDate && d <= toDate;
    }).toList();

    final rangeInvoices = allInvoices.where((i) {
      final d = clock.toBillingDate(i.issueDate);
      return d >= fromDate && d <= toDate;
    }).toList();

    final rangeExpenses = allExpenses.where((e) {
      final d = clock.toBillingDate(e.expenseDate);
      return d >= fromDate && d <= toDate;
    }).toList();

    final collectedCash =
        rangePayments.fold<int>(0, (s, p) => s + p.amountPaisa);
    // Recognized revenue = newly billed subtotal - discount + adjustment (excluding carryForward)
    final recognizedRevenue = rangeInvoices.fold<int>(
      0,
      (s, i) => s + (i.subtotalPaisa - i.discountPaisa + i.adjustmentPaisa),
    );
    final outstandingBalance =
        allInvoices.fold<int>(0, (s, i) => s + i.remainingPaisa);
    final totalExpenses =
        rangeExpenses.fold<int>(0, (s, e) => s + e.amountPaisa);

    final summary = FinancialSummaryMetrics(
      collectedCashPaisa: collectedCash,
      recognizedRevenuePaisa: recognizedRevenue,
      outstandingBalancePaisa: outstandingBalance,
      totalExpensesPaisa: totalExpenses,
      netCashFlowPaisa: collectedCash - totalExpenses,
    );

    final invMap = {for (final i in allInvoices) i.id: i};
    final profiles = await db.select(db.profiles).get();
    final profMap = {for (final p in profiles) p.id: p.fullName};

    switch (type) {
      case ReportType.dailyCollection:
      case ReportType.monthlyCollection:
      case ReportType.yearlyCollection:
        final headers = ['Date', 'Receipt #', 'Customer', 'Invoice #', 'Method', 'Staff', 'Amount'];
        final rows = rangePayments.map((p) {
          final cust = custMap[p.customerId];
          final inv = invMap[p.invoiceId];
          return ReportTableRow([
            clock.toBillingDate(p.paymentDate).isoDate,
            p.receiptNumber,
            cust != null ? '${cust.fullName} (${cust.customerCode})' : p.customerId,
            inv?.invoiceNumber ?? '-',
            PaymentMethod.fromCode(p.paymentMethod).label,
            profMap[p.receivedBy] ?? '-',
            p.amountPaisa.formatBdt(),
          ]);
        }).toList();
        return GeneratedReport(
          type: type,
          periodLabel: periodLabel,
          summary: summary,
          headers: headers,
          rows: rows,
        );

      case ReportType.customerDue:
      case ReportType.outstandingReport:
        final dueInvoices =
            allInvoices.where((i) => i.remainingPaisa > 0).toList()
              ..sort((a, b) => a.dueDate.compareTo(b.dueDate));
        final headers = [
          'Customer ID',
          'Customer Name',
          'Phone',
          'Invoice #',
          'Due Date',
          'Total Bill',
          'Paid',
          'Remaining Due',
          'Status',
        ];
        final rows = dueInvoices.map((i) {
          final c = custMap[i.customerId];
          return ReportTableRow([
            c?.customerCode ?? '-',
            c?.fullName ?? '-',
            c?.phone ?? '-',
            i.invoiceNumber,
            clock.toBillingDate(i.dueDate).isoDate,
            i.totalPaisa.formatBdt(),
            i.paidPaisa.formatBdt(),
            i.remainingPaisa.formatBdt(),
            i.status,
          ]);
        }).toList();
        return GeneratedReport(
          type: type,
          periodLabel: periodLabel,
          summary: summary,
          headers: headers,
          rows: rows,
        );

      case ReportType.serviceRevenue:
        final services = await (db.select(db.services)
              ..where((t) => t.organizationId.equals(organizationId)))
            .get();
        final svcMap = {for (final s in services) s.id: s.name};
        final invIds = rangeInvoices.map((i) => i.id).toSet();
        final items = await (db.select(db.invoiceItems)
              ..where((t) => t.organizationId.equals(organizationId)))
            .get();
        final byService = <String, ({int count, int revenue})>{};
        for (final it in items) {
          if (!invIds.contains(it.invoiceId)) continue;
          final key = svcMap[it.serviceId] ?? it.description;
          final cur = byService[key] ?? (count: 0, revenue: 0);
          byService[key] = (
            count: cur.count + it.quantity,
            revenue: cur.revenue + it.lineTotalPaisa,
          );
        }
        final headers = ['Service', 'Billed Subscriptions', 'Recognized Revenue'];
        final rows = byService.entries
            .map((e) => ReportTableRow([
                  e.key,
                  e.value.count.toString(),
                  e.value.revenue.formatBdt(),
                ]))
            .toList();
        return GeneratedReport(
          type: type,
          periodLabel: periodLabel,
          summary: summary,
          headers: headers,
          rows: rows,
        );

      case ReportType.staffCollection:
        final staffStats = await getStaffCollectionReport(
          organizationId: organizationId,
          fromDate: fromDate,
          toDate: toDate,
        );
        final headers = ['Staff Name', 'Role', 'Receipts', 'Cash', 'MFS (bKash/Nagad/Rocket)', 'Bank/Other', 'Total Collected'];
        final rows = staffStats.map((s) {
          final cash = s.byMethodPaisa['cash'] ?? 0;
          final mfs = (s.byMethodPaisa['bkash'] ?? 0) +
              (s.byMethodPaisa['nagad'] ?? 0) +
              (s.byMethodPaisa['rocket'] ?? 0);
          final bankOther =
              (s.byMethodPaisa['bank'] ?? 0) + (s.byMethodPaisa['other'] ?? 0);
          return ReportTableRow([
            s.staffName,
            s.roleCode.toUpperCase(),
            s.paymentCount.toString(),
            cash.formatBdt(),
            mfs.formatBdt(),
            bankOther.formatBdt(),
            s.totalCollectedPaisa.formatBdt(),
          ]);
        }).toList();
        return GeneratedReport(
          type: type,
          periodLabel: periodLabel,
          summary: summary,
          headers: headers,
          rows: rows,
        );

      case ReportType.paymentMethod:
        final byMethod = <String, ({int count, int amount})>{};
        for (final p in rangePayments) {
          final cur = byMethod[p.paymentMethod] ?? (count: 0, amount: 0);
          byMethod[p.paymentMethod] = (
            count: cur.count + 1,
            amount: cur.amount + p.amountPaisa,
          );
        }
        final headers = ['Payment Method', 'Transactions', 'Total Collected'];
        final rows = PaymentMethod.values.map((m) {
          final stat = byMethod[m.code] ?? (count: 0, amount: 0);
          return ReportTableRow([
            m.label,
            stat.count.toString(),
            stat.amount.formatBdt(),
          ]);
        }).toList();
        return GeneratedReport(
          type: type,
          periodLabel: periodLabel,
          summary: summary,
          headers: headers,
          rows: rows,
        );

      case ReportType.expenseReport:
        final headers = ['Date', 'Category', 'Title', 'Vendor', 'Method', 'Amount'];
        final rows = rangeExpenses
            .map((e) => ReportTableRow([
                  clock.toBillingDate(e.expenseDate).isoDate,
                  e.category,
                  e.title,
                  e.vendor.isEmpty ? '-' : e.vendor,
                  PaymentMethod.fromCode(e.paymentMethod).label,
                  e.amountPaisa.formatBdt(),
                ]))
            .toList();
        return GeneratedReport(
          type: type,
          periodLabel: periodLabel,
          summary: summary,
          headers: headers,
          rows: rows,
        );
    }
  }

  Future<Uint8List> exportReportPdf({
    required Organization organization,
    required GeneratedReport report,
  }) async {
    final doc = pw.Document(title: report.type.title, author: organization.name);
    final navy = PdfColor.fromHex('#0B1F3A');
    final generatedAt = DateFormat('dd MMM yyyy, hh:mm a').format(DateTime.now());

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4.landscape,
        margin: const pw.EdgeInsets.all(24),
        build: (context) => [
          pw.Container(
            padding: const pw.EdgeInsets.all(14),
            decoration: pw.BoxDecoration(
              color: navy,
              borderRadius: pw.BorderRadius.circular(6),
            ),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(
                      organization.name,
                      style: pw.TextStyle(
                        color: PdfColors.white,
                        fontSize: 15,
                        fontWeight: pw.FontWeight.bold,
                      ),
                    ),
                    pw.Text(
                      report.type.title,
                      style: const pw.TextStyle(color: PdfColors.grey300, fontSize: 11),
                    ),
                  ],
                ),
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.end,
                  children: [
                    pw.Text(
                      'Period: ${report.periodLabel}',
                      style: const pw.TextStyle(color: PdfColors.white, fontSize: 10),
                    ),
                    pw.Text(
                      'Generated: $generatedAt',
                      style: const pw.TextStyle(color: PdfColors.grey300, fontSize: 9),
                    ),
                  ],
                ),
              ],
            ),
          ),
          pw.SizedBox(height: 12),
          pw.Row(
            children: [
              _kpiBox('Collected Cash', 'BDT ${Money(report.summary.collectedCashPaisa).format(includeSymbol: false)}'),
              pw.SizedBox(width: 8),
              _kpiBox('Recognized Revenue', 'BDT ${Money(report.summary.recognizedRevenuePaisa).format(includeSymbol: false)}'),
              pw.SizedBox(width: 8),
              _kpiBox('Outstanding Due', 'BDT ${Money(report.summary.outstandingBalancePaisa).format(includeSymbol: false)}'),
              pw.SizedBox(width: 8),
              _kpiBox('Expenses', 'BDT ${Money(report.summary.totalExpensesPaisa).format(includeSymbol: false)}'),
            ],
          ),
          pw.SizedBox(height: 14),
          pw.TableHelper.fromTextArray(
            headers: report.headers,
            data: report.rows
                .map((r) => r.cells.map((c) => c.replaceAll('৳', 'BDT ')).toList())
                .toList(),
            headerDecoration: pw.BoxDecoration(color: navy),
            headerStyle: pw.TextStyle(
              color: PdfColors.white,
              fontWeight: pw.FontWeight.bold,
              fontSize: 9,
            ),
            cellStyle: const pw.TextStyle(fontSize: 8.5),
            cellPadding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 5),
          ),
          pw.SizedBox(height: 10),
          pw.Text(
            'Generated by Ghost | (c) 2026 Mostakim. All Rights Reserved.',
            style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey600),
          ),
        ],
      ),
    );

    return doc.save();
  }

  pw.Widget _kpiBox(String label, String value) {
    return pw.Expanded(
      child: pw.Container(
        padding: const pw.EdgeInsets.all(8),
        decoration: pw.BoxDecoration(
          border: pw.Border.all(color: PdfColors.grey300),
          borderRadius: pw.BorderRadius.circular(4),
        ),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text(label, style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey700)),
            pw.SizedBox(height: 2),
            pw.Text(value, style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold)),
          ],
        ),
      ),
    );
  }

  Uint8List exportReportExcel({
    required Organization organization,
    required GeneratedReport report,
  }) {
    final excel = Excel.createExcel();
    final sheetName = 'Report';
    final sheet = excel[sheetName];
    excel.setDefaultSheet(sheetName);
    if (excel.sheets.containsKey('Sheet1')) {
      excel.delete('Sheet1');
    }

    sheet.appendRow([TextCellValue('${organization.name} — ${report.type.title} (Ghost)')]);
    sheet.appendRow([TextCellValue('Period: ${report.periodLabel} | © 2026 Mostakim. All Rights Reserved.')]);
    sheet.appendRow([
      TextCellValue('Collected Cash (BDT): ${Money(report.summary.collectedCashPaisa).toInputString()}'),
      TextCellValue('Recognized Revenue (BDT): ${Money(report.summary.recognizedRevenuePaisa).toInputString()}'),
      TextCellValue('Outstanding Due (BDT): ${Money(report.summary.outstandingBalancePaisa).toInputString()}'),
      TextCellValue('Expenses (BDT): ${Money(report.summary.totalExpensesPaisa).toInputString()}'),
    ]);
    sheet.appendRow([TextCellValue('')]);
    sheet.appendRow(report.headers.map((h) => TextCellValue(h)).toList());

    for (final row in report.rows) {
      sheet.appendRow(row.cells.map((c) => TextCellValue(c)).toList());
    }

    final encoded = excel.encode();
    return Uint8List.fromList(encoded ?? const <int>[]);
  }
}
