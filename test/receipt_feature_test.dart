import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:skilloka/features/booking/data/models/receipt_data.dart';
import 'package:skilloka/features/booking/data/services/receipt_pdf_service.dart';
import 'package:skilloka/features/booking/data/services/thermal_printer_service.dart';
import 'package:skilloka/features/booking/presentation/pages/digital_receipt_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await initializeDateFormatting('id_ID', null);
  });

  group('ReceiptData', () {
    test('parses standard booking JSON accurately', () {
      final receipt = ReceiptData.fromJson(
        {
          'id': 42,
          'code': 'SKL-2026-0042',
          'course_price': 500000,
          'subscription_fee': 50000,
          'total_price': 555000,
          'payment_method': 'qris',
          'created_at': '2026-12-01T10:30:00Z',
          'course': {
            'title': 'Pelatihan Las SMAW 3G',
            'lpk': {'name': 'LPK Maju Jaya Indramayu'},
          },
          'user': {
            'name': 'Budi Santoso',
            'phone': '081234567890',
          },
        },
        fallbackBookingId: '42',
      );

      expect(receipt.bookingCode, 'SKL-2026-0042');
      expect(receipt.courseTitle, 'Pelatihan Las SMAW 3G');
      expect(receipt.lpkName, 'LPK Maju Jaya Indramayu');
      expect(receipt.userName, 'Budi Santoso');
      expect(receipt.userPhone, '081234567890');
      expect(receipt.coursePrice, 500000);
      expect(receipt.subscriptionFee, 50000);
      expect(receipt.adminFee, 5000);
      expect(receipt.totalAmount, 555000);
      expect(receipt.paymentMethod, 'QRIS');
      expect(receipt.hasSubscription, isTrue);
    });

    test('parses nested schedule.course and handles zero course_price fallback', () {
      final receipt = ReceiptData.fromJson(
        {
          'id': 99,
          'amount': 255000,
          'name': 'Siti Aminah',
          'phone': '089876543210',
          'schedule': {
            'date': '2026-12-20',
            'course': {
              'title': 'Desain Grafis Pemula',
              'lpk': {'name': 'LPK Karya Digital'},
            },
          },
        },
        fallbackBookingId: '99',
      );

      expect(receipt.courseTitle, 'Desain Grafis Pemula');
      expect(receipt.lpkName, 'LPK Karya Digital');
      expect(receipt.coursePrice, 250000);
      expect(receipt.adminFee, 5000);
      expect(receipt.totalAmount, 255000);
      expect(receipt.scheduleDate, '2026-12-20');
    });

    test('normalizes Unicode and formats plain text receipt', () {
      expect(
        ReceiptData.toSafeLatinText('Kursus • Las – Pemula 🚀'),
        'Kursus - Las - Pemula ',
      );

      final receipt = ReceiptData.initial(bookingId: 'INV-123');
      final text = receipt.toPlainText();
      expect(text, contains('SKILLOKA INDONESIA'));
      expect(text, contains('#INV-123'));
      expect(text, contains('LUNAS'));
    });
  });

  group('ReceiptPdfService', () {
    const pdfService = ReceiptPdfService();
    final sampleReceipt = ReceiptData.fromJson(
      {
        'code': 'SKL-9001',
        'course_price': 1000000,
        'subscription_fee': 50000,
        'total_price': 1055000,
        'payment_method': 'midtrans',
        'course': {
          'title': 'Teknisi Otomotif • Injeksi – Level 1 🚀',
          'lpk': {'name': 'LPK Dharma Karya — Indramayu'},
        },
        'user': {'name': 'Ahmad Khoirul', 'phone': '08123456789'},
      },
      fallbackBookingId: '9001',
    );

    test('generates valid PDF bytes for 58mm, 80mm, and A4 formats', () async {
      for (final format in ReceiptPdfFormat.values) {
        final bytes = await pdfService.generatePdfBytes(sampleReceipt, format);
        expect(bytes.length, greaterThan(500), reason: 'Empty PDF for $format');
        final header = ascii.decode(bytes.sublist(0, 5));
        expect(header, '%PDF-', reason: 'Invalid PDF header for $format');
      }
    });

    test('builds clean filenames for each format', () {
      expect(
        pdfService.buildFilename(sampleReceipt, ReceiptPdfFormat.thermal58),
        'Struk_Skilloka_SKL-9001_58mm.pdf',
      );
      expect(
        pdfService.buildFilename(sampleReceipt, ReceiptPdfFormat.thermal80),
        'Struk_Skilloka_SKL-9001_80mm.pdf',
      );
      expect(
        pdfService.buildFilename(sampleReceipt, ReceiptPdfFormat.a4),
        'Faktur_Skilloka_SKL-9001_A4.pdf',
      );
    });
  });

  group('ThermalPrinterService ESC/POS bytes', () {
    final printerService = ThermalPrinterService();
    final sampleReceipt = ReceiptData.fromJson(
      {
        'code': 'POS-5880',
        'course_price': 750000,
        'total_price': 755000,
        'payment_method': 'qris',
        'course': {
          'title': 'Barista & Coffee Roastery • Pro 🚀',
          'lpk': {'name': 'LPK Kopi Indramayu — Pusat'},
        },
        'user': {'name': 'Dewi Lestari', 'phone': '081399887766'},
      },
      fallbackBookingId: '5880',
    );

    test('builds ESC/POS receipt bytes for both 58mm and 80mm without errors', () async {
      final bytes58 = await printerService.buildReceiptBytes(
        sampleReceipt,
        ThermalPaperWidth.mm58,
      );
      final bytes80 = await printerService.buildReceiptBytes(
        sampleReceipt,
        ThermalPaperWidth.mm80,
      );

      expect(bytes58, isNotEmpty);
      expect(bytes80, isNotEmpty);

      final text58 = latin1.decode(bytes58, allowInvalid: true);
      final text80 = latin1.decode(bytes80, allowInvalid: true);
      expect(text58, contains('SKILLOKA INDONESIA'));
      expect(text58, contains('POS-5880'));
      expect(text58, contains('L U N A S'));
      expect(text80, contains('SKILLOKA INDONESIA'));
      expect(text80, contains('POS-5880'));
    });

    test('builds ESC/POS test print bytes for 58mm and 80mm', () async {
      final test58 = await printerService.buildTestBytes(ThermalPaperWidth.mm58);
      final test80 = await printerService.buildTestBytes(ThermalPaperWidth.mm80);
      expect(test58, isNotEmpty);
      expect(test80, isNotEmpty);
      expect(latin1.decode(test58, allowInvalid: true), contains('SKILLOKA TEST PRINT'));
      expect(latin1.decode(test80, allowInvalid: true), contains('SKILLOKA TEST PRINT'));
    });
  });

  group('DigitalReceiptScreen Widget', () {
    testWidgets('renders 58mm/80mm toggle, A4 tab, and print/share sheets',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        MaterialApp(
          home: DigitalReceiptScreen(
            bookingId: '101',
            initialData: const {
              'code': 'SKL-101',
              'course_price': 400000,
              'total_price': 405000,
              'payment_method': 'qris',
              'course': {
                'title': 'Pemrograman Web Flutter',
                'lpk': {'name': 'LPK Tech Indramayu'},
              },
              'user': {'name': 'Rudi Hartono', 'phone': '081200011122'},
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Verifies thermal view elements & size toggle
      expect(find.text('Struk Thermal (POS)'), findsOneWidget);
      expect(find.text('Faktur A4 Resmi'), findsOneWidget);
      expect(find.text('Thermal Kecil (58mm)'), findsOneWidget);
      expect(find.text('Thermal Besar (80mm)'), findsOneWidget);
      expect(find.text('Pemrograman Web Flutter'), findsOneWidget);

      // Toggle 80mm
      await tester.tap(find.text('Thermal Besar (80mm)'));
      await tester.pumpAndSettle();

      // Switch to A4 tab
      await tester.tap(find.text('Faktur A4 Resmi'));
      await tester.pumpAndSettle();
      expect(find.text('FAKTUR RESMI'), findsOneWidget);
      expect(find.text('#INV-SKL-101'), findsOneWidget);

      // Open Bagikan PDF sheet
      await tester.tap(find.text('Bagikan PDF'));
      await tester.pumpAndSettle();
      expect(find.text('Bagikan & Ekspor Struk PDF'), findsOneWidget);
      expect(find.text('Salin Teks'), findsOneWidget);

      // Close sheet via Navigator pop
      Navigator.of(tester.element(find.text('Bagikan & Ekspor Struk PDF'))).pop();
      await tester.pumpAndSettle();

      // Open Cetak Struk sheet
      await tester.tap(find.text('Cetak Struk'));
      await tester.pumpAndSettle();
      expect(find.text('Cetak Struk Pesanan'), findsOneWidget);
      expect(find.text('1. Pilih Ukuran Kertas Mesin Thermal'), findsOneWidget);
      expect(find.text('PDF Thermal 58mm'), findsOneWidget);
      expect(find.text('PDF Thermal 80mm'), findsOneWidget);
      expect(find.text('PDF Faktur A4'), findsOneWidget);
    });
  });
}
