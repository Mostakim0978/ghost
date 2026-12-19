// Copyright (c) 2026 Mostakim. All Rights Reserved.
// Proprietary and confidential.

import 'dart:typed_data';

import 'package:billmaster_pro/core/database/app_database.dart';
import 'package:billmaster_pro/core/utils/money.dart';
import 'package:billmaster_pro/features/payments/domain/payment_engine.dart';
import 'package:crypto/crypto.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

class GeneratedPdfDocument {
  const GeneratedPdfDocument({
    required this.bytes,
    required this.sha256Checksum,
    required this.fileName,
  });

  final Uint8List bytes;
  final String sha256Checksum;
  final String fileName;
}

class ReceiptPdfService {
  Future<GeneratedPdfDocument> buildPaymentReceiptPdf({
    required Organization organization,
    required Customer customer,
    required Invoice invoice,
    required List<InvoiceItem> items,
    required Payment payment,
    required String collectorName,
  }) async {
    final doc = pw.Document(
      title: 'Payment Receipt ${payment.receiptNumber}',
      author: organization.name,
    );

    final dateFmt = DateFormat('dd MMM yyyy, hh:mm a');
    final methodLabel = PaymentMethod.fromCode(payment.paymentMethod).label;
    final navy = PdfColor.fromHex('#0B1F3A');
    final cyan = PdfColor.fromHex('#0891B2');
    final slate = PdfColor.fromHex('#475569');
    final lightBg = PdfColor.fromHex('#F1F5F9');

    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(32),
        build: (context) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            // Header Banner
            pw.Container(
              padding: const pw.EdgeInsets.all(20),
              decoration: pw.BoxDecoration(
                color: navy,
                borderRadius: pw.BorderRadius.circular(8),
              ),
              child: pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text(
                        organization.name.toUpperCase(),
                        style: pw.TextStyle(
                          color: PdfColors.white,
                          fontSize: 18,
                          fontWeight: pw.FontWeight.bold,
                        ),
                      ),
                      if ((organization.address ?? '').isNotEmpty)
                        pw.Text(
                          organization.address!,
                          style: const pw.TextStyle(
                            color: PdfColors.grey300,
                            fontSize: 10,
                          ),
                        ),
                      if ((organization.phone ?? '').isNotEmpty)
                        pw.Text(
                          'Phone: ${organization.phone}',
                          style: const pw.TextStyle(
                            color: PdfColors.grey300,
                            fontSize: 10,
                          ),
                        ),
                    ],
                  ),
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.end,
                    children: [
                      pw.Container(
                        padding: const pw.EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: pw.BoxDecoration(
                          color: cyan,
                          borderRadius: pw.BorderRadius.circular(4),
                        ),
                        child: pw.Text(
                          payment.entryType == 'reversal'
                              ? 'REVERSAL VOUCHER'
                              : 'PAYMENT RECEIPT',
                          style: pw.TextStyle(
                            color: PdfColors.white,
                            fontSize: 10,
                            fontWeight: pw.FontWeight.bold,
                          ),
                        ),
                      ),
                      pw.SizedBox(height: 6),
                      pw.Text(
                        payment.receiptNumber,
                        style: pw.TextStyle(
                          color: PdfColors.white,
                          fontSize: 13,
                          fontWeight: pw.FontWeight.bold,
                        ),
                      ),
                      pw.Text(
                        dateFmt.format(payment.paymentDate.toLocal()),
                        style: const pw.TextStyle(
                          color: PdfColors.grey300,
                          fontSize: 9,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            pw.SizedBox(height: 20),

            // Customer & Payment Info
            pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Expanded(
                  child: pw.Container(
                    padding: const pw.EdgeInsets.all(12),
                    decoration: pw.BoxDecoration(
                      color: lightBg,
                      borderRadius: pw.BorderRadius.circular(6),
                    ),
                    child: pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Text(
                          'RECEIVED FROM',
                          style: pw.TextStyle(
                            fontSize: 9,
                            color: slate,
                            fontWeight: pw.FontWeight.bold,
                          ),
                        ),
                        pw.SizedBox(height: 4),
                        pw.Text(
                          customer.fullName,
                          style: pw.TextStyle(
                            fontSize: 13,
                            fontWeight: pw.FontWeight.bold,
                          ),
                        ),
                        pw.Text(
                          'ID: ${customer.customerCode} | SN: ${customer.serialNumber}',
                          style: pw.TextStyle(fontSize: 10, color: slate),
                        ),
                        pw.Text(
                          'Phone: ${customer.phone}',
                          style: pw.TextStyle(fontSize: 10, color: slate),
                        ),
                        if (customer.address.isNotEmpty)
                          pw.Text(
                            'Address: ${customer.address}',
                            style: pw.TextStyle(fontSize: 10, color: slate),
                          ),
                      ],
                    ),
                  ),
                ),
                pw.SizedBox(width: 12),
                pw.Expanded(
                  child: pw.Container(
                    padding: const pw.EdgeInsets.all(12),
                    decoration: pw.BoxDecoration(
                      color: lightBg,
                      borderRadius: pw.BorderRadius.circular(6),
                    ),
                    child: pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Text(
                          'PAYMENT DETAILS',
                          style: pw.TextStyle(
                            fontSize: 9,
                            color: slate,
                            fontWeight: pw.FontWeight.bold,
                          ),
                        ),
                        pw.SizedBox(height: 4),
                        pw.Text(
                          'Invoice: ${invoice.invoiceNumber}',
                          style: pw.TextStyle(
                            fontSize: 11,
                            fontWeight: pw.FontWeight.bold,
                          ),
                        ),
                        pw.Text(
                          'Method: $methodLabel',
                          style: pw.TextStyle(fontSize: 10, color: slate),
                        ),
                        if (payment.transactionReference.isNotEmpty)
                          pw.Text(
                            'Tx Ref: ${payment.transactionReference}',
                            style: pw.TextStyle(fontSize: 10, color: slate),
                          ),
                        pw.Text(
                          'Received By: $collectorName',
                          style: pw.TextStyle(fontSize: 10, color: slate),
                        ),
                        pw.Text(
                          'Invoice Status: ${invoice.status}',
                          style: pw.TextStyle(
                            fontSize: 10,
                            fontWeight: pw.FontWeight.bold,
                            color: navy,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            pw.SizedBox(height: 20),

            // Line items table
            pw.TableHelper.fromTextArray(
              headerStyle: pw.TextStyle(
                color: PdfColors.white,
                fontWeight: pw.FontWeight.bold,
                fontSize: 10,
              ),
              headerDecoration: pw.BoxDecoration(color: navy),
              cellStyle: const pw.TextStyle(fontSize: 10),
              cellPadding: const pw.EdgeInsets.symmetric(
                horizontal: 8,
                vertical: 6,
              ),
              headers: ['Description', 'Qty', 'Unit Price (BDT)', 'Amount (BDT)'],
              data: [
                ...items.map(
                  (it) => [
                    it.description,
                    it.quantity.toString(),
                    Money(it.unitPricePaisa).format(includeSymbol: false),
                    Money(it.lineTotalPaisa).format(includeSymbol: false),
                  ],
                ),
                if (invoice.carryForwardPaisa > 0)
                  [
                    'Previous Unpaid Carry Forward',
                    '1',
                    Money(invoice.carryForwardPaisa).format(includeSymbol: false),
                    Money(invoice.carryForwardPaisa).format(includeSymbol: false),
                  ],
              ],
            ),
            pw.SizedBox(height: 16),

            // Financial Summary Box
            pw.Align(
              alignment: pw.Alignment.centerRight,
              child: pw.Container(
                width: 240,
                padding: const pw.EdgeInsets.all(12),
                decoration: pw.BoxDecoration(
                  border: pw.Border.all(color: PdfColors.grey300),
                  borderRadius: pw.BorderRadius.circular(6),
                ),
                child: pw.Column(
                  children: [
                    _summaryRow('Total Bill', 'BDT ${Money(invoice.totalPaisa).format(includeSymbol: false)}'),
                    if (invoice.discountPaisa > 0)
                      _summaryRow('Discount', '-BDT ${Money(invoice.discountPaisa).format(includeSymbol: false)}'),
                    _summaryRow(
                      'This Payment',
                      'BDT ${Money(payment.amountPaisa).format(includeSymbol: false)}',
                      bold: true,
                    ),
                    _summaryRow('Total Paid', 'BDT ${Money(invoice.paidPaisa).format(includeSymbol: false)}'),
                    pw.Divider(),
                    _summaryRow(
                      'Remaining Due',
                      'BDT ${Money(invoice.remainingPaisa).format(includeSymbol: false)}',
                      bold: true,
                    ),
                  ],
                ),
              ),
            ),

            if (payment.note.isNotEmpty) ...[
              pw.SizedBox(height: 16),
              pw.Text(
                'Note: ${payment.note}',
                style: pw.TextStyle(fontSize: 10, color: slate),
              ),
            ],

            pw.Spacer(),
            pw.Divider(),
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text(
                  'Generated by Ghost | Currency: BDT | (c) 2026 Mostakim. All Rights Reserved.',
                  style: pw.TextStyle(fontSize: 8.5, color: slate),
                ),
                pw.Text(
                  'Payment ID: ${payment.id.substring(0, 8)}',
                  style: pw.TextStyle(fontSize: 9, color: slate),
                ),
              ],
            ),
          ],
        ),
      ),
    );

    final bytes = await doc.save();
    final checksum = sha256.convert(bytes).toString();
    return GeneratedPdfDocument(
      bytes: bytes,
      sha256Checksum: checksum,
      fileName: '${payment.receiptNumber}.pdf',
    );
  }

  pw.Widget _summaryRow(String label, String value, {bool bold = false}) {
    final style = pw.TextStyle(
      fontSize: 10,
      fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
    );
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 2),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text(label, style: style),
          pw.Text(value, style: style),
        ],
      ),
    );
  }
}
