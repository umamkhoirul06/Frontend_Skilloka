class ScheduleInfo {
  final String? id;
  final String? courseId;
  final String? courseTitle;
  final String? courseImageUrl;
  final String? lpkName;
  final String? lpkLogoUrl;
  final String? categoryName;
  final String? startDate;
  final String? endDate;

  const ScheduleInfo({
    this.id,
    this.courseId,
    this.courseTitle,
    this.courseImageUrl,
    this.lpkName,
    this.lpkLogoUrl,
    this.categoryName,
    this.startDate,
    this.endDate,
  });

  factory ScheduleInfo.fromJson(Map<String, dynamic> json) {
    return ScheduleInfo(
      id: json['id']?.toString(),
      // ✅ FIX: Laravel returns snake_case, dengan fallback ke camelCase
      courseId: (json['course_id'] ?? json['courseId'])?.toString(),
      courseTitle: (json['course_title'] ?? json['courseTitle'] ??
          json['course']?['title'])?.toString(),
      courseImageUrl: (json['course_image_url'] ?? json['courseImageUrl'] ??
          json['course']?['image'])?.toString(),
      lpkName: (json['lpk_name'] ?? json['lpkName'] ??
          json['course']?['lpk']?['name'])?.toString(),
      lpkLogoUrl: (json['lpk_logo_url'] ?? json['lpkLogoUrl'] ??
          json['course']?['lpk']?['logo'])?.toString(),
      categoryName: (json['category_name'] ?? json['categoryName'] ??
          json['course']?['category']?['name'])?.toString(),
      startDate: (json['start_date'] ?? json['startDate'])?.toString(),
      endDate: (json['end_date'] ?? json['endDate'])?.toString(),
    );
  }
}

class BookingModel {
  final String id;
  final String code;
  final String status;
  final String? paymentStatus;
  final String? paymentMethod;
  final double amount;
  final String? expiresAt;
  final String? createdAt;
  final ScheduleInfo? schedule;

  const BookingModel({
    required this.id,
    required this.code,
    required this.status,
    this.paymentStatus,
    this.paymentMethod,
    required this.amount,
    this.expiresAt,
    this.createdAt,
    this.schedule,
  });

  factory BookingModel.fromJson(Map<String, dynamic> json) {
    final rawAmount = json['amount'] ?? json['total_price'] ?? 0;
    final parsedAmount = rawAmount is num
        ? rawAmount.toDouble()
        : (double.tryParse(rawAmount.toString()) ?? 0.0);
    final nestedPayment =
        json['payment'] is Map ? json['payment'] as Map : null;

    return BookingModel(
      id: json['id']?.toString() ?? '',
      code: json['code']?.toString() ?? json['id']?.toString() ?? '',
      status: (json['status']?.toString() ?? 'pending').toLowerCase().trim(),
      paymentStatus: (json['payment_status'] ?? nestedPayment?['status'])
          ?.toString()
          .toLowerCase()
          .trim(),
      paymentMethod: (json['payment_method'] ??
              nestedPayment?['payment_method'] ??
              nestedPayment?['method'])
          ?.toString()
          .toLowerCase()
          .trim(),
      amount: parsedAmount,
      expiresAt: json['expires_at']?.toString(),
      createdAt: json['created_at']?.toString(),
      schedule: json['schedule'] is Map
          ? ScheduleInfo.fromJson(Map<String, dynamic>.from(json['schedule'] as Map))
          : null,
    );
  }

  static const _confirmedTokens = {
    'confirmed',
    'approved',
    'paid',
    'lunas',
    'settlement',
    'capture',
    'success',
    'disetujui',
    'dikonfirmasi',
    'active',
    'ongoing',
  };

  static const _unpaidTokens = {
    'pending',
    'unpaid',
    'waiting',
    'waiting_payment',
    'pending_payment',
    'menunggu',
    'menunggu_pembayaran',
    'belum_bayar',
    'belum_dibayar',
    'initiated',
    'created',
    'challenge',
  };

  static const _cancelledTokens = {
    'cancelled',
    'canceled',
    'rejected',
    'dibatalkan',
    'ditolak',
    'expire',
    'expired',
    'deny',
  };

  bool get isCompleted => status == 'completed' || status == 'selesai';
  bool get isCancelled => _cancelledTokens.contains(status);
  bool get isConfirmed {
    if (isCancelled || isCompleted) return false;
    if (paymentMethod == 'midtrans' &&
        paymentStatus != null &&
        _unpaidTokens.contains(paymentStatus)) {
      return false;
    }
    return _confirmedTokens.contains(status) ||
        (paymentStatus != null && _confirmedTokens.contains(paymentStatus));
  }

  bool get isPending => !isCancelled && !isCompleted && !isConfirmed;

  String get statusLabel {
    if (isCompleted) return 'Selesai';
    if (isCancelled) return 'Dibatalkan';
    if (isConfirmed) return 'Dikonfirmasi';
    return 'Menunggu';
  }
}
