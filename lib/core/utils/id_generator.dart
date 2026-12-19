// Copyright (c) 2026 Mostakim. All Rights Reserved.
// Proprietary and confidential.

import 'package:uuid/uuid.dart';

class IdGenerator {
  IdGenerator._();

  static const Uuid _uuid = Uuid();

  static String uuid() => _uuid.v4();

  static String customerCode(int sequence, {String prefix = 'CUS'}) {
    return '$prefix-${sequence.toString().padLeft(6, '0')}';
  }

  static String serialNumber(int sequence, {String prefix = 'SN'}) {
    return '$prefix-${sequence.toString().padLeft(5, '0')}';
  }

  static String serviceCode(int sequence, {String prefix = 'SRV'}) {
    return '$prefix-${sequence.toString().padLeft(4, '0')}';
  }

  static String invoiceNumber({
    required int year,
    required int month,
    required int sequence,
    String prefix = 'INV',
  }) {
    final ym = '${year.toString().padLeft(4, '0')}${month.toString().padLeft(2, '0')}';
    return '$prefix-$ym-${sequence.toString().padLeft(6, '0')}';
  }

  static String receiptNumber({
    required int year,
    required int month,
    required int sequence,
    String prefix = 'RCP',
  }) {
    final ym = '${year.toString().padLeft(4, '0')}${month.toString().padLeft(2, '0')}';
    return '$prefix-$ym-${sequence.toString().padLeft(6, '0')}';
  }

  static String invoiceIdempotencyKey({
    required String organizationId,
    required String customerId,
    required String periodKey,
  }) => 'inv:$organizationId:$customerId:$periodKey';

  static String paymentIdempotencyKey({
    required String organizationId,
    required String invoiceId,
    String? clientNonce,
  }) => 'pay:$organizationId:$invoiceId:${clientNonce ?? _uuid.v4()}';

  static String reversalIdempotencyKey({
    required String organizationId,
    required String originalPaymentId,
  }) => 'rev:$organizationId:$originalPaymentId';

  static String adjustmentIdempotencyKey({
    required String organizationId,
    required String invoiceId,
    String? clientNonce,
  }) => 'adj:$organizationId:$invoiceId:${clientNonce ?? _uuid.v4()}';
}
