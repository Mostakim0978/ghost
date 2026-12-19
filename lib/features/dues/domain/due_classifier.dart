// Copyright (c) 2026 Mostakim. All Rights Reserved.
// Proprietary and confidential.

import 'package:billmaster_pro/core/database/app_database.dart';
import 'package:billmaster_pro/core/utils/billing_clock.dart';
import 'package:billmaster_pro/features/billing/domain/billing_engine.dart';

enum DueBucket {
  todaysDue('todays_due', "Today's Due"),
  tomorrowsDue('tomorrows_due', "Tomorrow's Due"),
  upcomingDue('upcoming_due', 'Upcoming Due'),
  overdue('overdue', 'Overdue Customers'),
  partialPayments('partial', 'Partial Payments'),
  oldOutstanding('old_outstanding', 'Old Outstanding'),
  paid('paid', 'Paid Customers');

  const DueBucket(this.code, this.label);
  final String code;
  final String label;
}

class DueRecord {
  const DueRecord({
    required this.invoice,
    required this.customer,
    required this.serviceNames,
    required this.buckets,
    required this.daysOverdue,
  });

  final Invoice invoice;
  final Customer customer;
  final List<String> serviceNames;
  final Set<DueBucket> buckets;
  final int daysOverdue;

  String get servicesSummary =>
      serviceNames.isEmpty ? 'General Service' : serviceNames.join(', ');
}

/// Classifies invoices into the 7 Due Management buckets strictly using Asia/Dhaka dates.
class DueClassifier {
  DueClassifier({BillingClock? clock, this.oldOutstandingThresholdDays = 30})
      : clock = clock ?? BillingClock();

  final BillingClock clock;
  final int oldOutstandingThresholdDays;

  Set<DueBucket> classifyInvoice(Invoice invoice) {
    if (invoice.status == InvoiceStatus.cancelled) return const {};

    final buckets = <DueBucket>{};
    if (invoice.status == InvoiceStatus.paid || invoice.remainingPaisa == 0) {
      buckets.add(DueBucket.paid);
      return buckets;
    }

    if (invoice.status == InvoiceStatus.partial || invoice.paidPaisa > 0) {
      buckets.add(DueBucket.partialPayments);
    }

    final today = clock.today();
    final tomorrow = today.addDays(1);
    final dueDate = clock.toBillingDate(invoice.dueDate);
    final daysPastDue = today.differenceInDays(dueDate);

    if (dueDate == today) {
      buckets.add(DueBucket.todaysDue);
    } else if (dueDate == tomorrow) {
      buckets.add(DueBucket.tomorrowsDue);
    } else if (dueDate > tomorrow) {
      buckets.add(DueBucket.upcomingDue);
    } else {
      // dueDate < today
      buckets.add(DueBucket.overdue);
      if (daysPastDue >= oldOutstandingThresholdDays) {
        buckets.add(DueBucket.oldOutstanding);
      }
    }

    return buckets;
  }

  int computeDaysOverdue(Invoice invoice) {
    if (invoice.remainingPaisa <= 0 ||
        invoice.status == InvoiceStatus.paid ||
        invoice.status == InvoiceStatus.cancelled) {
      return 0;
    }
    final diff = clock.today().differenceInDays(clock.toBillingDate(invoice.dueDate));
    return diff > 0 ? diff : 0;
  }
}
