import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';

import '../models/receipt_data.dart';

enum ReceiptPdfFormat {
  thermal58,
  thermal80,
  a4,
}

extension ReceiptPdfFormatMeta on ReceiptPdfFormat {
  String get label {
    switch (this) {
      case ReceiptPdfFormat.thermal58:
        return 'Thermal Kecil (58mm)';
      case ReceiptPdfFormat.thermal80:
        return 'Thermal Besar (80mm)';
      case ReceiptPdfFormat.a4:
        return 'Faktur Resmi (A4)';
    }
  }

  String get shortTag {
    switch (this) {
      case ReceiptPdfFormat.thermal58:
        return '58mm';
      case ReceiptPdfFormat.thermal80:
        return '80mm';
      case ReceiptPdfFormat.a4:
        return 'A4';
    }
  }

  PdfPageFormat get pageFormat {
    switch (this) {
      case ReceiptPdfFormat.thermal58:
        return const PdfPageFormat(
          58 * PdfPageFormat.mm,
          double.infinity,
          marginAll: 3.5 * PdfPageFormat.mm,
        );
      case ReceiptPdfFormat.thermal80:
        return const PdfPageFormat(
          80 * PdfPageFormat.mm,
          double.infinity,
          marginAll: 5 * PdfPageFormat.mm,
        );
      case ReceiptPdfFormat.a4:
        return PdfPageFormat.a4.copyWith(
          marginTop: 18 * PdfPageFormat.mm,
          marginBottom: 18 * PdfPageFormat.mm,
          marginLeft: 16 * PdfPageFormat.mm,
          marginRight: 16 * PdfPageFormat.mm,
        );
    }
  }
}

/// Generates mobile PDF receipts (58mm thermal, 80mm thermal, and A4 invoice),
/// triggers system print dialogs, and shares PDFs/text to WhatsApp & other apps.
class ReceiptPdfService {
  const ReceiptPdfService();

  Future<Uint8List> generatePdfBytes(
    ReceiptData receipt,
    ReceiptPdfFormat format,
  ) async {
    final doc = pw.Document(
      title: 'Struk Skilloka ${receipt.bookingCode}',
      author: 'Skilloka Indonesia',
    );

    if (format == ReceiptPdfFormat.a4) {
      doc.addPage(_buildA4InvoicePage(receipt, format.pageFormat));
    } else {
      doc.addPage(_buildThermalRollPage(receipt, format));
    }

    return doc.save();
  }

  String buildFilename(ReceiptData receipt, ReceiptPdfFormat format) {
    final prefix =
        format == ReceiptPdfFormat.a4 ? 'Faktur_Skilloka' : 'Struk_Skilloka';
    return '${prefix}_${receipt.safeFileCode}_${format.shortTag}.pdf';
  }

  Future<bool> printViaSystemDialog(
    ReceiptData receipt,
    ReceiptPdfFormat format,
  ) async {
    return Printing.layoutPdf(
      name: buildFilename(receipt, format),
      format: format.pageFormat,
      usePrinterSettings: true,
      onLayout: (_) => generatePdfBytes(receipt, format),
    );
  }

  Future<void> sharePdf(
    ReceiptData receipt,
    ReceiptPdfFormat format,
  ) async {
    final bytes = await generatePdfBytes(receipt, format);
    final filename = buildFilename(receipt, format);

    if (kIsWeb) {
      await Printing.sharePdf(bytes: bytes, filename: filename);
      return;
    }

    try {
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/$filename');
      await file.writeAsBytes(bytes, flush: true);

      await Share.shareXFiles(
        [XFile(file.path, mimeType: 'application/pdf', name: filename)],
        subject: 'Struk Pembayaran Skilloka #${receipt.bookingCode.toUpperCase()}',
        text: receipt.toShareCaption(),
      );
    } catch (_) {
      // Fallback via printing plugin share sheet
      await Printing.sharePdf(bytes: bytes, filename: filename);
    }
  }

  Future<void> sharePlainText(ReceiptData receipt) async {
    await Share.share(
      receipt.toPlainText(),
      subject: 'Struk Skilloka #${receipt.bookingCode.toUpperCase()}',
    );
  }

  pw.Page _buildThermalRollPage(
    ReceiptData receipt,
    ReceiptPdfFormat format,
  ) {
    final isSmall = format == ReceiptPdfFormat.thermal58;
    final mono = pw.Font.courier();
    final monoBold = pw.Font.courierBold();
    final double bodySize = isSmall ? 7.5 : 8.8;
    final double smallSize = isSmall ? 6.8 : 7.8;
    final double titleSize = isSmall ? 10.5 : 12.5;
    final double totalSize = isSmall ? 9.5 : 11.0;
    final double qrSize = isSmall ? 68 : 88;

    String s(String text) => ReceiptData.toSafeLatinText(text);

    return pw.Page(
      pageFormat: format.pageFormat,
      build: (context) {
        return pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.center,
          children: [
            pw.Text(
              'SKILLOKA INDONESIA',
              style: pw.TextStyle(
                font: monoBold,
                fontSize: titleSize,
                letterSpacing: 0.8,
              ),
              textAlign: pw.TextAlign.center,
            ),
            pw.SizedBox(height: 2),
            pw.Text(
              'Pusat Pelatihan Vokasi Indramayu\nWebsite: skilloka.my.id',
              style: pw.TextStyle(font: mono, fontSize: smallSize),
              textAlign: pw.TextAlign.center,
            ),
            pw.SizedBox(height: 6),
            _pdfDashedDivider(),
            pw.SizedBox(height: 5),
            _pdfThermalRow(
              'NO BUKTI',
              '#${s(receipt.bookingCode).toUpperCase()}',
              mono,
              monoBold,
              bodySize,
            ),
            _pdfThermalRow('TANGGAL', s(receipt.paidAt), mono, monoBold, bodySize),
            _pdfThermalRow('KASIR', 'ONLINE / MIDTRANS', mono, monoBold, bodySize),
            _pdfThermalRow(
              'SISWA',
              s(receipt.userName).toUpperCase(),
              mono,
              monoBold,
              bodySize,
            ),
            _pdfThermalRow('NO HP', s(receipt.userPhone), mono, monoBold, bodySize),
            pw.SizedBox(height: 5),
            _pdfDashedDivider(),
            pw.SizedBox(height: 5),
            pw.Align(
              alignment: pw.Alignment.centerLeft,
              child: pw.Text(
                s(receipt.courseTitle),
                style: pw.TextStyle(font: monoBold, fontSize: bodySize + 0.5),
              ),
            ),
            pw.SizedBox(height: 2),
            pw.Align(
              alignment: pw.Alignment.centerLeft,
              child: pw.Text(
                'Mitra: ${s(receipt.lpkName)}',
                style: pw.TextStyle(font: mono, fontSize: smallSize),
              ),
            ),
            pw.SizedBox(height: 4),
            _pdfThermalRow(
              '1 x Kursus Reguler',
              ReceiptData.formatRupiah(receipt.coursePrice),
              mono,
              monoBold,
              bodySize,
            ),
            if (receipt.subscriptionFee > 0)
              _pdfThermalRow(
                'Langganan Materi',
                ReceiptData.formatRupiah(receipt.subscriptionFee),
                mono,
                monoBold,
                bodySize,
              ),
            _pdfThermalRow(
              'Biaya Admin',
              ReceiptData.formatRupiah(receipt.adminFee),
              mono,
              monoBold,
              bodySize,
            ),
            pw.SizedBox(height: 5),
            _pdfDashedDivider(),
            pw.SizedBox(height: 5),
            _pdfThermalRow(
              'TOTAL BAYAR',
              ReceiptData.formatRupiah(receipt.totalAmount),
              monoBold,
              monoBold,
              totalSize,
            ),
            _pdfThermalRow(
              'METODE',
              s(receipt.paymentMethod),
              mono,
              monoBold,
              bodySize,
            ),
            pw.SizedBox(height: 8),
            pw.Container(
              padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: pw.BoxDecoration(
                border: pw.Border.all(color: PdfColors.black, width: 1.4),
                borderRadius: pw.BorderRadius.circular(3),
              ),
              child: pw.Text(
                '*** L U N A S ***',
                style: pw.TextStyle(
                  font: monoBold,
                  fontSize: totalSize,
                  letterSpacing: 1.2,
                ),
              ),
            ),
            pw.SizedBox(height: 10),
            pw.SizedBox(
              width: qrSize,
              height: qrSize,
              child: pw.BarcodeWidget(
                barcode: pw.Barcode.qrCode(),
                data: s(receipt.posQrPayload),
                color: PdfColors.black,
              ),
            ),
            pw.SizedBox(height: 4),
            pw.Text(
              'KODE REF: ${s(receipt.bookingCode)}',
              style: pw.TextStyle(font: monoBold, fontSize: smallSize),
              textAlign: pw.TextAlign.center,
            ),
            pw.SizedBox(height: 6),
            _pdfDashedDivider(),
            pw.SizedBox(height: 5),
            pw.Text(
              'Simpan struk ini sebagai bukti pembayaran sah.\n'
              'Tunjukkan ke admin LPK saat hari pelatihan.\n'
              '-- LAYANAN KONSUMEN: 0812-3456-7890 --',
              style: pw.TextStyle(font: mono, fontSize: smallSize - 0.3),
              textAlign: pw.TextAlign.center,
            ),
          ],
        );
      },
    );
  }

  pw.Page _buildA4InvoicePage(
    ReceiptData receipt,
    PdfPageFormat pageFormat,
  ) {
    final sans = pw.Font.helvetica();
    final sansBold = pw.Font.helveticaBold();
    final monoBold = pw.Font.courierBold();
    const brandBlue = PdfColor.fromInt(0xFF2563EB);
    const slate900 = PdfColor.fromInt(0xFF0F172A);
    const slate600 = PdfColor.fromInt(0xFF475569);
    const slate500 = PdfColor.fromInt(0xFF64748B);
    const slate100 = PdfColor.fromInt(0xFFF1F5F9);
    const slate50 = PdfColor.fromInt(0xFFF8FAFC);
    const borderGrey = PdfColor.fromInt(0xFFCBD5E1);
    const emeraldDark = PdfColor.fromInt(0xFF047857);
    const emeraldBg = PdfColor.fromInt(0xFFECFDF5);
    const emeraldBorder = PdfColor.fromInt(0xFFA7F3D0);

    String s(String text) => ReceiptData.toSafeLatinText(text);

    return pw.Page(
      pageFormat: pageFormat,
      build: (context) {
        return pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            // Header
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(
                      'SKILLOKA INDONESIA',
                      style: pw.TextStyle(
                        font: sansBold,
                        fontSize: 20,
                        color: slate900,
                      ),
                    ),
                    pw.SizedBox(height: 4),
                    pw.Text(
                      'Platform Kursus & Pelatihan Vokasi Resmi\n'
                      'Indramayu, Jawa Barat - support@skilloka.my.id',
                      style: pw.TextStyle(
                        font: sans,
                        fontSize: 10,
                        color: slate500,
                      ),
                    ),
                  ],
                ),
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.end,
                  children: [
                    pw.Text(
                      'FAKTUR RESMI',
                      style: pw.TextStyle(
                        font: sansBold,
                        fontSize: 16,
                        color: brandBlue,
                      ),
                    ),
                    pw.SizedBox(height: 4),
                    pw.Text(
                      s(receipt.invoiceCode),
                      style: pw.TextStyle(
                        font: monoBold,
                        fontSize: 11,
                        color: slate600,
                      ),
                    ),
                  ],
                ),
              ],
            ),
            pw.SizedBox(height: 16),
            pw.Divider(color: borderGrey, thickness: 1.2),
            pw.SizedBox(height: 14),

            // Recipient & Transaction Details
            pw.Container(
              padding: const pw.EdgeInsets.all(14),
              decoration: pw.BoxDecoration(
                color: slate50,
                borderRadius: pw.BorderRadius.circular(8),
                border: pw.Border.all(color: borderGrey),
              ),
              child: pw.Row(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Expanded(
                    child: pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Text(
                          'DITUJUKAN KEPADA:',
                          style: pw.TextStyle(
                            font: sansBold,
                            fontSize: 9,
                            color: slate500,
                          ),
                        ),
                        pw.SizedBox(height: 5),
                        pw.Text(
                          s(receipt.userName),
                          style: pw.TextStyle(
                            font: sansBold,
                            fontSize: 13,
                            color: slate900,
                          ),
                        ),
                        pw.SizedBox(height: 3),
                        pw.Text(
                          'No. HP: ${s(receipt.userPhone)}',
                          style: pw.TextStyle(font: sans, fontSize: 10.5, color: slate600),
                        ),
                        pw.SizedBox(height: 3),
                        pw.Text(
                          'Status: Terverifikasi',
                          style: pw.TextStyle(
                            font: sansBold,
                            fontSize: 10.5,
                            color: emeraldDark,
                          ),
                        ),
                      ],
                    ),
                  ),
                  pw.SizedBox(width: 20),
                  pw.Expanded(
                    child: pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Text(
                          'RINCIAN TRANSAKSI:',
                          style: pw.TextStyle(
                            font: sansBold,
                            fontSize: 9,
                            color: slate500,
                          ),
                        ),
                        pw.SizedBox(height: 5),
                        pw.Text(
                          'Tgl: ${s(receipt.paidAt)}',
                          style: pw.TextStyle(font: sans, fontSize: 10.5, color: slate900),
                        ),
                        pw.SizedBox(height: 3),
                        pw.Text(
                          'Metode: ${s(receipt.paymentMethod)}',
                          style: pw.TextStyle(font: sans, fontSize: 10.5, color: slate900),
                        ),
                        pw.SizedBox(height: 3),
                        pw.Text(
                          'Jadwal: ${s(receipt.scheduleDate)}',
                          style: pw.TextStyle(font: sans, fontSize: 10.5, color: slate900),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            pw.SizedBox(height: 18),

            // Table
            pw.Container(
              decoration: pw.BoxDecoration(
                borderRadius: pw.BorderRadius.circular(6),
                border: pw.Border.all(color: borderGrey),
              ),
              child: pw.Column(
                children: [
                  pw.Container(
                    padding: const pw.EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    color: slate100,
                    child: pw.Row(
                      children: [
                        pw.SizedBox(
                          width: 28,
                          child: pw.Text(
                            'NO',
                            style: pw.TextStyle(
                              font: sansBold,
                              fontSize: 9.5,
                              color: slate600,
                            ),
                          ),
                        ),
                        pw.Expanded(
                          flex: 5,
                          child: pw.Text(
                            'DESKRIPSI KURSUS',
                            style: pw.TextStyle(
                              font: sansBold,
                              fontSize: 9.5,
                              color: slate600,
                            ),
                          ),
                        ),
                        pw.Expanded(
                          flex: 3,
                          child: pw.Text(
                            'MITRA LPK',
                            style: pw.TextStyle(
                              font: sansBold,
                              fontSize: 9.5,
                              color: slate600,
                            ),
                          ),
                        ),
                        pw.Expanded(
                          flex: 3,
                          child: pw.Text(
                            'TOTAL',
                            textAlign: pw.TextAlign.right,
                            style: pw.TextStyle(
                              font: sansBold,
                              fontSize: 9.5,
                              color: slate600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  pw.Divider(height: 1, color: borderGrey),
                  pw.Padding(
                    padding: const pw.EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 12,
                    ),
                    child: pw.Row(
                      crossAxisAlignment: pw.CrossAxisAlignment.center,
                      children: [
                        pw.SizedBox(
                          width: 28,
                          child: pw.Text(
                            '1',
                            style: pw.TextStyle(font: sans, fontSize: 11, color: slate900),
                          ),
                        ),
                        pw.Expanded(
                          flex: 5,
                          child: pw.Column(
                            crossAxisAlignment: pw.CrossAxisAlignment.start,
                            children: [
                              pw.Text(
                                s(receipt.courseTitle),
                                style: pw.TextStyle(
                                  font: sansBold,
                                  fontSize: 11.5,
                                  color: slate900,
                                ),
                              ),
                              pw.SizedBox(height: 2),
                              pw.Text(
                                receipt.hasSubscription
                                    ? 'Paket Pelatihan + Langganan Premium & Sertifikat'
                                    : 'Paket Pelatihan + Sertifikat Resmi',
                                style: pw.TextStyle(
                                  font: sans,
                                  fontSize: 9.5,
                                  color: slate500,
                                ),
                              ),
                            ],
                          ),
                        ),
                        pw.Expanded(
                          flex: 3,
                          child: pw.Text(
                            s(receipt.lpkName),
                            style: pw.TextStyle(font: sans, fontSize: 10.5, color: slate600),
                          ),
                        ),
                        pw.Expanded(
                          flex: 3,
                          child: pw.Text(
                            ReceiptData.formatRupiah(receipt.coursePrice),
                            textAlign: pw.TextAlign.right,
                            style: pw.TextStyle(
                              font: sansBold,
                              fontSize: 11.5,
                              color: slate900,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            pw.SizedBox(height: 16),

            // Totals Box
            pw.Container(
              padding: const pw.EdgeInsets.all(14),
              decoration: pw.BoxDecoration(
                color: slate50,
                borderRadius: pw.BorderRadius.circular(6),
                border: pw.Border.all(color: borderGrey),
              ),
              child: pw.Column(
                children: [
                  _pdfA4SummaryRow(
                    'Subtotal Biaya Kursus:',
                    ReceiptData.formatRupiah(receipt.coursePrice),
                    sans,
                    sansBold,
                    slate500,
                    slate900,
                  ),
                  if (receipt.subscriptionFee > 0)
                    _pdfA4SummaryRow(
                      'Fitur Langganan (Materi & Absensi):',
                      ReceiptData.formatRupiah(receipt.subscriptionFee),
                      sans,
                      sansBold,
                      slate500,
                      slate900,
                    ),
                  _pdfA4SummaryRow(
                    'Biaya Administrasi & Gateway:',
                    ReceiptData.formatRupiah(receipt.adminFee),
                    sans,
                    sansBold,
                    slate500,
                    slate900,
                  ),
                  _pdfA4SummaryRow(
                    'Pajak PPN (0%):',
                    'Rp 0',
                    sans,
                    sansBold,
                    slate500,
                    slate900,
                  ),
                  pw.Padding(
                    padding: const pw.EdgeInsets.symmetric(vertical: 6),
                    child: pw.Divider(color: borderGrey),
                  ),
                  pw.Row(
                    mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                    children: [
                      pw.Text(
                        'TOTAL PEMBAYARAN:',
                        style: pw.TextStyle(
                          font: sansBold,
                          fontSize: 12.5,
                          color: slate900,
                        ),
                      ),
                      pw.Text(
                        ReceiptData.formatRupiah(receipt.totalAmount),
                        style: pw.TextStyle(
                          font: sansBold,
                          fontSize: 15,
                          color: brandBlue,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            pw.SizedBox(height: 18),

            // Verification Strip with QR Code
            pw.Container(
              padding: const pw.EdgeInsets.all(12),
              decoration: pw.BoxDecoration(
                color: emeraldBg,
                borderRadius: pw.BorderRadius.circular(8),
                border: pw.Border.all(color: emeraldBorder),
              ),
              child: pw.Row(
                children: [
                  pw.SizedBox(
                    width: 68,
                    height: 68,
                    child: pw.BarcodeWidget(
                      barcode: pw.Barcode.qrCode(),
                      data: s(receipt.invoiceVerifyUrl),
                      color: slate900,
                    ),
                  ),
                  pw.SizedBox(width: 14),
                  pw.Expanded(
                    child: pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Text(
                          'STATUS: LUNAS',
                          style: pw.TextStyle(
                            font: sansBold,
                            fontSize: 13,
                            color: emeraldDark,
                          ),
                        ),
                        pw.SizedBox(height: 3),
                        pw.Text(
                          'KODE REF: ${s(receipt.invoiceCode)}',
                          style: pw.TextStyle(
                            font: monoBold,
                            fontSize: 10,
                            color: emeraldDark,
                          ),
                        ),
                        pw.SizedBox(height: 2),
                        pw.Text(
                          'Diverifikasi secara digital oleh Skilloka Indonesia.',
                          style: pw.TextStyle(
                            font: sans,
                            fontSize: 9.5,
                            color: emeraldDark,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            pw.Spacer(),
            pw.Divider(color: borderGrey),
            pw.SizedBox(height: 10),

            // Footer
            pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.end,
              children: [
                pw.Expanded(
                  child: pw.Text(
                    'Catatan:\nDokumen ini merupakan bukti pembayaran resmi yang '
                    'diterbitkan secara otomatis oleh sistem Skilloka Indonesia '
                    'dan sah tanpa tanda tangan basah.',
                    style: pw.TextStyle(font: sans, fontSize: 9.5, color: slate500),
                  ),
                ),
                pw.SizedBox(width: 24),
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.center,
                  children: [
                    pw.Text(
                      'Pengelola Skilloka Indonesia,',
                      style: pw.TextStyle(font: sans, fontSize: 10, color: slate600),
                    ),
                    pw.SizedBox(height: 28),
                    pw.Container(width: 130, height: 1, color: slate600),
                    pw.SizedBox(height: 4),
                    pw.Text(
                      'Finance & Operations Dept.',
                      style: pw.TextStyle(
                        font: sansBold,
                        fontSize: 9.5,
                        color: slate900,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ],
        );
      },
    );
  }

  pw.Widget _pdfThermalRow(
    String label,
    String value,
    pw.Font labelFont,
    pw.Font valueFont,
    double fontSize,
  ) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 1.5),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Expanded(
            flex: 5,
            child: pw.Text(
              label,
              style: pw.TextStyle(font: labelFont, fontSize: fontSize),
            ),
          ),
          pw.SizedBox(width: 4),
          pw.Expanded(
            flex: 6,
            child: pw.Text(
              value,
              textAlign: pw.TextAlign.right,
              style: pw.TextStyle(font: valueFont, fontSize: fontSize),
            ),
          ),
        ],
      ),
    );
  }

  pw.Widget _pdfA4SummaryRow(
    String label,
    String value,
    pw.Font sans,
    pw.Font sansBold,
    PdfColor labelColor,
    PdfColor valueColor,
  ) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 3),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text(label, style: pw.TextStyle(font: sans, fontSize: 11, color: labelColor)),
          pw.Text(value, style: pw.TextStyle(font: sansBold, fontSize: 11, color: valueColor)),
        ],
      ),
    );
  }

  pw.Widget _pdfDashedDivider() {
    return pw.Divider(
      height: 1,
      thickness: 0.7,
      color: PdfColors.grey700,
      borderStyle: pw.BorderStyle.dashed,
    );
  }
}
