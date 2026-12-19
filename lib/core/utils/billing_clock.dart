// Copyright (c) 2026 Mostakim. All Rights Reserved.
// Proprietary and confidential.

import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

/// Calendar date representation in the organization's billing timezone (default: Asia/Dhaka).
class BillingDate implements Comparable<BillingDate> {
  const BillingDate(this.year, this.month, this.day);

  final int year;
  final int month;
  final int day;

  String get periodKey =>
      '${year.toString().padLeft(4, '0')}-${month.toString().padLeft(2, '0')}';

  String get isoDate =>
      '${year.toString().padLeft(4, '0')}-${month.toString().padLeft(2, '0')}-${day.toString().padLeft(2, '0')}';

  BillingDate addDays(int days) {
    final dt = DateTime.utc(year, month, day).add(Duration(days: days));
    return BillingDate(dt.year, dt.month, dt.day);
  }

  int differenceInDays(BillingDate other) {
    final a = DateTime.utc(year, month, day);
    final b = DateTime.utc(other.year, other.month, other.day);
    return a.difference(b).inDays;
  }

  @override
  int compareTo(BillingDate other) {
    if (year != other.year) return year.compareTo(other.year);
    if (month != other.month) return month.compareTo(other.month);
    return day.compareTo(other.day);
  }

  bool operator <(BillingDate other) => compareTo(other) < 0;
  bool operator <=(BillingDate other) => compareTo(other) <= 0;
  bool operator >(BillingDate other) => compareTo(other) > 0;
  bool operator >=(BillingDate other) => compareTo(other) >= 0;

  @override
  bool operator ==(Object other) =>
      other is BillingDate &&
      other.year == year &&
      other.month == month &&
      other.day == day;

  @override
  int get hashCode => Object.hash(year, month, day);

  @override
  String toString() => isoDate;
}

/// Timezone-aware billing clock defaulting to Asia/Dhaka (UTC+6).
/// Injectable [nowUtcProvider] enables deterministic unit tests across leap years,
/// month-end dates, and timezone boundary transitions.
class BillingClock {
  BillingClock({
    this.timeZoneName = defaultTimeZone,
    DateTime Function()? nowUtcProvider,
  }) : _nowUtcProvider = nowUtcProvider ?? (() => DateTime.now().toUtc()) {
    ensureInitialized();
  }

  static const String defaultTimeZone = 'Asia/Dhaka';
  static bool _tzInitialized = false;

  final String timeZoneName;
  final DateTime Function() _nowUtcProvider;

  static void ensureInitialized() {
    if (!_tzInitialized) {
      tz_data.initializeTimeZones();
      _tzInitialized = true;
    }
  }

  tz.Location get location {
    ensureInitialized();
    try {
      return tz.getLocation(timeZoneName);
    } catch (_) {
      return tz.getLocation(defaultTimeZone);
    }
  }

  DateTime nowUtc() => _nowUtcProvider().toUtc();

  tz.TZDateTime nowInZone() => tz.TZDateTime.from(nowUtc(), location);

  BillingDate today() {
    final local = nowInZone();
    return BillingDate(local.year, local.month, local.day);
  }

  BillingDate toBillingDate(DateTime utcInstant) {
    final local = tz.TZDateTime.from(utcInstant.toUtc(), location);
    return BillingDate(local.year, local.month, local.day);
  }

  /// Converts a billing calendar date in [timeZoneName] to UTC midnight of that zone day.
  DateTime startOfDayUtc(BillingDate date) {
    final zoned = tz.TZDateTime(location, date.year, date.month, date.day);
    return zoned.toUtc();
  }

  /// Converts a billing calendar date in [timeZoneName] to 23:59:59.999 of that zone day in UTC.
  DateTime endOfDayUtc(BillingDate date) {
    final zoned = tz.TZDateTime(
      location,
      date.year,
      date.month,
      date.day,
      23,
      59,
      59,
      999,
    );
    return zoned.toUtc();
  }

  static bool isLeapYear(int year) =>
      (year % 4 == 0 && year % 100 != 0) || (year % 400 == 0);

  static int daysInMonth(int year, int month) {
    assert(month >= 1 && month <= 12);
    const days = [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31];
    if (month == 2 && isLeapYear(year)) return 29;
    return days[month - 1];
  }

  /// Clamps billing day (1..31) safely to the target month's last calendar day.
  /// Example: billingDay=31 in Feb 2024 (leap) -> 29; Feb 2026 -> 28; Apr -> 30.
  static int clampBillingDay(int year, int month, int requestedDay) {
    final maxDay = daysInMonth(year, month);
    if (requestedDay < 1) return 1;
    if (requestedDay > maxDay) return maxDay;
    return requestedDay;
  }

  static BillingDate resolveBillingDate(int year, int month, int billingDay) {
    return BillingDate(year, month, clampBillingDay(year, month, billingDay));
  }
}
