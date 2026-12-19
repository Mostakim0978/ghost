// Copyright (c) 2026 Mostakim. All Rights Reserved.
// Proprietary and confidential.

import 'package:billmaster_pro/core/errors/app_exception.dart';
import 'package:intl/intl.dart';

/// Immutable monetary value represented strictly as integer paisa.
/// 1 BDT (৳) = 100 paisa. Floating-point arithmetic is never used.
class Money implements Comparable<Money> {
  const Money(this.paisa);

  static const Money zero = Money(0);
  static const String currencyCode = 'BDT';
  static const String currencySymbol = '৳';

  final int paisa;

  factory Money.fromTaka(int taka) => Money(taka * 100);

  /// Parses a human-entered BDT string such as "1250", "1,250.50", or "-50.25"
  /// strictly using integer parsing to guarantee zero floating-point drift.
  factory Money.parseBdt(String raw) {
    final cleaned = raw
        .trim()
        .replaceAll(currencySymbol, '')
        .replaceAll(',', '')
        .replaceAll(' ', '');
    if (cleaned.isEmpty) {
      throw const ValidationException('Amount cannot be empty.');
    }

    final isNegative = cleaned.startsWith('-');
    final unsigned = isNegative ? cleaned.substring(1) : cleaned;
    final parts = unsigned.split('.');
    if (parts.length > 2) {
      throw ValidationException('Invalid BDT amount format: "$raw"');
    }

    final takaPart = parts[0].isEmpty ? 0 : int.tryParse(parts[0]);
    if (takaPart == null || takaPart < 0) {
      throw ValidationException('Invalid BDT amount: "$raw"');
    }

    int paisaPart = 0;
    if (parts.length == 2 && parts[1].isNotEmpty) {
      final frac = parts[1];
      if (frac.length > 2 || !RegExp(r'^\d+$').hasMatch(frac)) {
        throw ValidationException('Amount supports at most 2 decimal places (paisa): "$raw"');
      }
      paisaPart = frac.length == 1 ? int.parse(frac) * 10 : int.parse(frac);
    }

    final total = takaPart * 100 + paisaPart;
    return Money(isNegative ? -total : total);
  }

  static int? tryParseBdtToPaisa(String raw) {
    try {
      return Money.parseBdt(raw).paisa;
    } catch (_) {
      return null;
    }
  }

  bool get isZero => paisa == 0;
  bool get isPositive => paisa > 0;
  bool get isNegative => paisa < 0;

  Money operator +(Money other) => Money(paisa + other.paisa);
  Money operator -(Money other) => Money(paisa - other.paisa);
  Money operator -() => Money(-paisa);
  Money multiplyInt(int factor) => Money(paisa * factor);
  Money abs() => Money(paisa.abs());

  /// Formats integer paisa as BDT string (e.g., ৳1,250 or ৳1,250.50).
  String format({bool showDecimalsWhenZero = false, bool includeSymbol = true}) {
    final negative = paisa < 0;
    final absPaisa = paisa.abs();
    final wholeTaka = absPaisa ~/ 100;
    final remPaisa = absPaisa % 100;

    final wholeFormatted = NumberFormat('#,##,##0', 'en_IN').format(wholeTaka);
    final decimals = (remPaisa > 0 || showDecimalsWhenZero)
        ? '.${remPaisa.toString().padLeft(2, '0')}'
        : '';
    final sign = negative ? '-' : '';
    final sym = includeSymbol ? currencySymbol : '';
    return '$sign$sym$wholeFormatted$decimals';
  }

  /// Plain decimal string suitable for text field initial values ("1250.50" or "1250").
  String toInputString() {
    final negative = paisa < 0;
    final absPaisa = paisa.abs();
    final wholeTaka = absPaisa ~/ 100;
    final remPaisa = absPaisa % 100;
    final sign = negative ? '-' : '';
    if (remPaisa == 0) return '$sign$wholeTaka';
    return '$sign$wholeTaka.${remPaisa.toString().padLeft(2, '0')}';
  }

  @override
  int compareTo(Money other) => paisa.compareTo(other.paisa);

  @override
  bool operator ==(Object other) => other is Money && other.paisa == paisa;

  @override
  int get hashCode => paisa.hashCode;

  @override
  String toString() => format(showDecimalsWhenZero: true);
}

/// Extension helpers for concise BDT formatting directly on integer paisa fields.
extension PaisaFormatting on int {
  Money get asMoney => Money(this);
  String formatBdt({bool showDecimals = false}) =>
      Money(this).format(showDecimalsWhenZero: showDecimals);
}
