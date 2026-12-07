import 'package:intl/intl.dart';

/// Normalized immutable receipt data used across screen preview, PDF export,
/// WhatsApp/app sharing, and ESC/POS thermal printing (58mm & 80mm).
class ReceiptData {
  final String bookingId;
  final String bookingCode;
  final String courseTitle;
  final String lpkName;
  final String userName;
  final String userPhone;
  final double coursePrice;
  final double subscriptionFee;
  final double adminFee;
  final double totalAmount;
  final String paymentMethod;
  final String paidAt;
  final String scheduleDate;
  final bool hasSubscription;

  const ReceiptData({
    required this.bookingId,
    required this.bookingCode,
    required this.courseTitle,
    required this.lpkName,
    required this.userName,
    required this.userPhone,
    required this.coursePrice,
    required this.subscriptionFee,
    required this.adminFee,
    required this.totalAmount,
    required this.paymentMethod,
    required this.paidAt,
    required this.scheduleDate,
    required this.hasSubscription,
  });

  factory ReceiptData.initial({required String bookingId}) {
    final safeId = bookingId.replaceAll(':id', '').replaceAll(':', '');
    return ReceiptData(
      bookingId: safeId,
      bookingCode: safeId.isEmpty ? '-' : safeId,
      courseTitle: 'Pelatihan Vokasi',
      lpkName: 'LPK Mitra Skilloka',
      userName: 'Peserta Skilloka',
      userPhone: '-',
      coursePrice: 0,
      subscriptionFee: 0,
      adminFee: 5000,
      totalAmount: 5000,
      paymentMethod: 'QRIS / MIDTRANS',
      paidAt: _formatDateSafe(DateTime.now()),
      scheduleDate: 'Menyesuaikan Jadwal LPK',
      hasSubscription: false,
    );
  }

  factory ReceiptData.fromJson(
    Map<String, dynamic> data, {
    required String fallbackBookingId,
  }) {
    final safeFallbackId =
        fallbackBookingId.replaceAll(':id', '').replaceAll(':', '');

    final rawCourse = data['course'];
    final rawSchedule = data['schedule'];
    final Map<String, dynamic> courseMap = rawCourse is Map
        ? Map<String, dynamic>.from(rawCourse)
        : (rawSchedule is Map ? Map<String, dynamic>.from(rawSchedule) : {});
    final Map<String, dynamic> nestedScheduleCourse =
        (rawSchedule is Map && rawSchedule['course'] is Map)
            ? Map<String, dynamic>.from(rawSchedule['course'] as Map)
            : {};
    final Map<String, dynamic> userMap =
        data['user'] is Map ? Map<String, dynamic>.from(data['user'] as Map) : {};

    final courseTitle = _firstNonEmpty([
          courseMap['title'],
          courseMap['course_title'],
          courseMap['courseTitle'],
          nestedScheduleCourse['title'],
          data['course_title'],
        ]) ??
        'Kursus Pelatihan';

    final lpkName = _firstNonEmpty([
          courseMap['lpk'] is Map ? courseMap['lpk']['name'] : null,
          courseMap['lpk_name'],
          courseMap['lpkName'],
          nestedScheduleCourse['lpk'] is Map
              ? nestedScheduleCourse['lpk']['name']
              : null,
          data['lpk_name'],
        ]) ??
        'LPK Mitra';

    final bookingCode = _firstNonEmpty([
          data['code'],
          data['booking_code'],
          data['booking_id'],
          data['id'],
        ]) ??
        (safeFallbackId.isEmpty ? '-' : safeFallbackId);

    final userName = _firstNonEmpty([
          userMap['name'],
          data['student_name'],
          data['customer_name'],
          data['name'],
        ]) ??
        'Siswa';

    final userPhone = _firstNonEmpty([
          userMap['phone'],
          data['student_phone'],
          data['phone'],
        ]) ??
        '-';

    final scheduleDate = _firstNonEmpty([
          if (rawSchedule is Map && rawSchedule['start_date'] != null)
            rawSchedule['end_date'] != null
                ? '${rawSchedule['start_date']} - ${rawSchedule['end_date']}'
                : rawSchedule['start_date'].toString(),
          if (rawSchedule is Map && rawSchedule['date'] != null)
            rawSchedule['date'].toString(),
        ]) ??
        'Menyesuaikan Jadwal LPK';

    final rawPrice = _toDouble(
      data['course_price'] ??
          courseMap['price'] ??
          nestedScheduleCourse['price'],
    );
    final rawSubFee = _toDouble(data['subscription_fee']);
    final hasSubscription = data['service_type'] == 'subscription' ||
        data['include_subscription'] == true ||
        rawSubFee > 0;
    final rawTotal = _toDouble(
      data['total_price'] ?? data['amount'] ?? rawPrice,
    );
    final explicitAdminFee =
        data['admin_fee'] != null ? _toDouble(data['admin_fee']) : null;

    double adminFee;
    double resolvedPrice;

    if (explicitAdminFee != null) {
      adminFee = explicitAdminFee;
      resolvedPrice = rawPrice > 0
          ? rawPrice
          : (rawTotal - adminFee - rawSubFee).clamp(0, double.infinity);
    } else if (rawPrice > 0) {
      final remainder = rawTotal - rawPrice - rawSubFee;
      adminFee = remainder > 0 ? remainder : 5000.0;
      resolvedPrice = rawPrice;
    } else if (rawTotal > 5000) {
      adminFee = 5000.0;
      resolvedPrice = (rawTotal - adminFee - rawSubFee).clamp(0, double.infinity);
    } else {
      adminFee = 5000.0;
      resolvedPrice = 0;
    }

    final resolvedTotal = rawTotal > 0
        ? rawTotal
        : (resolvedPrice + rawSubFee + adminFee);

    final payMethod = (_firstNonEmpty([data['payment_method']]) ?? 'QRIS MIDTRANS')
        .toUpperCase();

    final parsedDate =
        DateTime.tryParse((data['paid_at'] ?? data['created_at'] ?? '').toString());
    final paidAt = _formatDateSafe(parsedDate ?? DateTime.now());

    return ReceiptData(
      bookingId: safeFallbackId.isEmpty ? bookingCode : safeFallbackId,
      bookingCode: bookingCode,
      courseTitle: courseTitle,
      lpkName: lpkName,
      userName: userName,
      userPhone: userPhone,
      coursePrice: resolvedPrice,
      subscriptionFee: rawSubFee,
      adminFee: adminFee,
      totalAmount: resolvedTotal,
      paymentMethod: payMethod,
      paidAt: paidAt,
      scheduleDate: scheduleDate,
      hasSubscription: hasSubscription,
    );
  }

  String get posQrPayload =>
      'SKILLOKA-VERIFIED:$bookingCode:${totalAmount.toStringAsFixed(0)}';

  String get invoiceVerifyUrl =>
      'https://skilloka.my.id/verify-invoice/$bookingCode';

  String get invoiceCode => '#INV-${bookingCode.toUpperCase()}';

  String get safeFileCode => bookingCode
      .replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_')
      .replaceAll(RegExp(r'_+'), '_');

  static String formatRupiah(double amount) {
    final rounded = amount.round();
    final formatted = rounded.toString().replaceAllMapped(
          RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'),
          (m) => '${m[1]}.',
        );
    return 'Rp $formatted';
  }

  /// Normalizes Unicode punctuation/symbols so standard PDF Type-1 fonts and
  /// ESC/POS thermal codepages never fail or print garbled characters.
  static String toSafeLatinText(String input) {
    final normalized = input
        .replaceAll('\u2022', '-') // bullet
        .replaceAll('\u2013', '-') // en-dash
        .replaceAll('\u2014', '-') // em-dash
        .replaceAll('\u2018', "'")
        .replaceAll('\u2019', "'")
        .replaceAll('\u201C', '"')
        .replaceAll('\u201D', '"')
        .replaceAll('\u00A0', ' ');
    return normalized.replaceAll(RegExp(r'[^\x20-\x7E\n]'), '');
  }

  String toPlainText() {
    final buffer = StringBuffer()
      ..writeln('================================')
      ..writeln('      SKILLOKA INDONESIA')
      ..writeln(' Pusat Pelatihan Vokasi Indramayu')
      ..writeln('      Website: skilloka.my.id')
      ..writeln('================================')
      ..writeln('No. Bukti : #${bookingCode.toUpperCase()}')
      ..writeln('Tanggal   : $paidAt')
      ..writeln('Siswa     : ${userName.toUpperCase()}')
      ..writeln('No. HP    : $userPhone')
      ..writeln('--------------------------------')
      ..writeln('Kursus    : $courseTitle')
      ..writeln('Mitra LPK : $lpkName')
      ..writeln('Jadwal    : $scheduleDate')
      ..writeln('Biaya     : ${formatRupiah(coursePrice)}');
    if (subscriptionFee > 0) {
      buffer.writeln('Langganan : ${formatRupiah(subscriptionFee)}');
    }
    buffer
      ..writeln('Admin     : ${formatRupiah(adminFee)}')
      ..writeln('--------------------------------')
      ..writeln('TOTAL     : ${formatRupiah(totalAmount)}')
      ..writeln('Metode    : $paymentMethod')
      ..writeln('Status    : LUNAS (Terverifikasi)')
      ..writeln('--------------------------------')
      ..writeln('Verifikasi: $invoiceVerifyUrl')
      ..writeln('Simpan struk ini sebagai bukti pembayaran sah.');
    return buffer.toString().trim();
  }

  String toShareCaption() {
    return 'Bukti Pembayaran Skilloka (#${bookingCode.toUpperCase()}) - '
        '$courseTitle ($lpkName) | Total: ${formatRupiah(totalAmount)} [LUNAS]';
  }

  static String _formatDateSafe(DateTime dt) {
    try {
      return DateFormat('dd MMM yyyy, HH:mm', 'id_ID').format(dt);
    } catch (_) {
      return DateFormat('dd MMM yyyy, HH:mm').format(dt);
    }
  }

  static String? _firstNonEmpty(List<dynamic> candidates) {
    for (final value in candidates) {
      if (value == null) continue;
      final s = value.toString().trim();
      if (s.isNotEmpty && s.toLowerCase() != 'null') {
        return s;
      }
    }
    return null;
  }

  static double _toDouble(dynamic value) {
    if (value == null) return 0;
    if (value is num) return value.toDouble();
    return double.tryParse(value.toString()) ?? 0;
  }
}
