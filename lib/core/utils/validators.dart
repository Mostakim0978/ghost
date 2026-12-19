// Copyright (c) 2026 Mostakim. All Rights Reserved.
// Proprietary and confidential.

import 'package:billmaster_pro/core/utils/money.dart';

class Validators {
  Validators._();

  static String? requiredText(String? value, {String fieldName = 'This field'}) {
    if (value == null || value.trim().isEmpty) {
      return '$fieldName is required';
    }
    return null;
  }

  static String? phone(String? value, {bool required = true}) {
    final trimmed = value?.trim() ?? '';
    if (trimmed.isEmpty) {
      return required ? 'Phone number is required' : null;
    }
    final digits = trimmed.replaceAll(RegExp(r'[\s\-+()]'), '');
    if (digits.length < 7 || digits.length > 15 || !RegExp(r'^\d+$').hasMatch(digits)) {
      return 'Enter a valid phone number (7-15 digits)';
    }
    return null;
  }

  static String? email(String? value, {bool required = true}) {
    final trimmed = value?.trim() ?? '';
    if (trimmed.isEmpty) {
      return required ? 'Email is required' : null;
    }
    final emailRegex = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');
    if (!emailRegex.hasMatch(trimmed)) {
      return 'Enter a valid email address';
    }
    return null;
  }

  static String? positiveBdtAmount(String? value, {String fieldName = 'Amount'}) {
    final trimmed = value?.trim() ?? '';
    if (trimmed.isEmpty) return '$fieldName is required';
    final paisa = Money.tryParseBdtToPaisa(trimmed);
    if (paisa == null) return 'Enter a valid BDT amount (max 2 decimals)';
    if (paisa <= 0) return '$fieldName must be greater than ৳0';
    return null;
  }

  static String? nonNegativeBdtAmount(String? value, {String fieldName = 'Amount'}) {
    final trimmed = value?.trim() ?? '';
    if (trimmed.isEmpty) return '$fieldName is required';
    final paisa = Money.tryParseBdtToPaisa(trimmed);
    if (paisa == null) return 'Enter a valid BDT amount (max 2 decimals)';
    if (paisa < 0) return '$fieldName cannot be negative';
    return null;
  }

  static String? billingDay(String? value) {
    final parsed = int.tryParse(value?.trim() ?? '');
    if (parsed == null || parsed < 1 || parsed > 31) {
      return 'Billing day must be between 1 and 31';
    }
    return null;
  }
}
