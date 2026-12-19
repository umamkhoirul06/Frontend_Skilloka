enum EnrollmentBucket { ongoing, completed, upcoming, cancelled }

/// Shared normalizer & deduplicator for bookings/enrollments across Home and MyCourses.
class CourseEnrollmentUtils {
  CourseEnrollmentUtils._();

  static List<Map<String, dynamic>> extractRawList(dynamic data) {
    List<dynamic> raw = const [];
    if (data is List) {
      raw = data;
    } else if (data is Map) {
      final nested = data['data'] ?? data['items'] ?? data['courses'];
      if (nested is List) {
        raw = nested;
      } else if (nested is Map && nested['data'] is List) {
        raw = nested['data'] as List;
      }
    }
    return raw
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
  }

  static String extractCourseId(Map<String, dynamic> item) {
    final nestedCourse = item['course'] is Map ? item['course'] as Map : null;
    final nestedSchedule =
        item['schedule'] is Map ? item['schedule'] as Map : null;
    final id = item['course_id'] ??
        nestedCourse?['id'] ??
        nestedSchedule?['course_id'];
    if (id != null && id.toString().trim().isNotEmpty) {
      return id.toString().trim();
    }
    // Some endpoints return course objects directly without booking_id wrapper.
    if (item['booking_id'] == null && item['id'] != null) {
      return item['id'].toString().trim();
    }
    return '';
  }

  static String extractBookingId(Map<String, dynamic> item) {
    final nestedBooking =
        item['booking'] is Map ? item['booking'] as Map : null;
    final id = item['booking_id'] ??
        item['latest_booking_id'] ??
        nestedBooking?['id'] ??
        item['id'];
    return id?.toString().trim() ?? '';
  }

  static String extractTitle(Map<String, dynamic> item) {
    final nestedCourse = item['course'] is Map ? item['course'] as Map : null;
    final nestedSchedule =
        item['schedule'] is Map ? item['schedule'] as Map : null;
    return (item['course_title'] ??
            item['title'] ??
            nestedCourse?['title'] ??
            nestedSchedule?['course_title'] ??
            'Kursus')
        .toString();
  }

  static String extractLpkName(Map<String, dynamic> item) {
    final nestedCourse = item['course'] is Map ? item['course'] as Map : null;
    final nestedLpk = item['lpk'] is Map
        ? item['lpk'] as Map
        : (nestedCourse?['lpk'] is Map ? nestedCourse!['lpk'] as Map : null);
    final nestedSchedule =
        item['schedule'] is Map ? item['schedule'] as Map : null;
    return (item['lpk_name'] ??
            nestedLpk?['name'] ??
            nestedSchedule?['lpk_name'] ??
            'LPK')
        .toString();
  }

  static const Set<String> _unpaidTokens = {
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

  static const Set<String> _paidTokens = {
    'paid',
    'lunas',
    'settlement',
    'capture',
    'success',
  };

  static const Set<String> _adminConfirmedTokens = {
    'confirmed',
    'approved',
    'disetujui',
    'dikonfirmasi',
  };

  static const Set<String> _cancelledTokens = {
    'cancelled',
    'canceled',
    'rejected',
    'dibatalkan',
    'ditolak',
    'expired',
    'expire',
    'deny',
  };

  static const Set<String> _activeTokens = {
    'ongoing',
    'confirmed',
    'approved',
    'paid',
    'lunas',
    'berjalan',
    'active',
    'disetujui',
    'dikonfirmasi',
    'settlement',
    'capture',
    'success',
    'sedang_belajar',
  };

  static String _normalizedField(dynamic value) =>
      (value ?? '').toString().toLowerCase().trim();

  static bool? _parseOptionalBool(dynamic value) {
    if (value is bool) return value;
    final str = _normalizedField(value);
    if (str == 'true' || str == '1') return true;
    if (str == 'false' || str == '0') return false;
    return null;
  }

  /// Classifies an enrollment/booking record into UI tabs while preventing
  /// unpaid Midtrans or pending bookings from entering [EnrollmentBucket.ongoing].
  static EnrollmentBucket classifyStatus(Map<String, dynamic> item) {
    final nestedBooking =
        item['booking'] is Map ? item['booking'] as Map : null;
    final nestedPayment =
        item['payment'] is Map ? item['payment'] as Map : null;

    final s = _normalizedField(item['status']);
    final bs = _normalizedField(
      item['booking_status'] ?? nestedBooking?['status'],
    );
    final sb = _normalizedField(item['status_belajar']);
    final ps = _normalizedField(
      item['payment_status'] ??
          nestedPayment?['status'] ??
          nestedBooking?['payment_status'],
    );
    final pm = _normalizedField(
      item['payment_method'] ??
          nestedPayment?['payment_method'] ??
          nestedPayment?['method'] ??
          nestedBooking?['payment_method'],
    );
    final explicitIsPaid = _parseOptionalBool(item['is_paid'] ?? item['paid']);

    if (s == 'completed' ||
        s == 'selesai' ||
        bs.contains('completed') ||
        sb == 'selesai_belajar') {
      return EnrollmentBucket.completed;
    }

    if (_cancelledTokens.contains(s) || _cancelledTokens.contains(bs)) {
      return EnrollmentBucket.cancelled;
    }

    final hasPaidSignal = _paidTokens.contains(ps) || _paidTokens.contains(s);
    if (explicitIsPaid == false && !hasPaidSignal) {
      return EnrollmentBucket.upcoming;
    }

    // Midtrans requires confirmed payment settlement before becoming ongoing.
    // Manual/DOKU bookings confirmed by LPK admin remain allowed via _adminConfirmedTokens.
    if (pm == 'midtrans' && _unpaidTokens.contains(ps)) {
      return EnrollmentBucket.upcoming;
    }

    final isPendingBooking = _unpaidTokens.contains(bs) && !_paidTokens.contains(ps);
    if (isPendingBooking && !_adminConfirmedTokens.contains(s)) {
      return EnrollmentBucket.upcoming;
    }

    if (_unpaidTokens.contains(ps) &&
        !_adminConfirmedTokens.contains(s) &&
        !_paidTokens.contains(s)) {
      return EnrollmentBucket.upcoming;
    }

    if (_activeTokens.contains(s) ||
        _activeTokens.contains(bs) ||
        _activeTokens.contains(ps) ||
        sb == 'sedang_belajar') {
      return EnrollmentBucket.ongoing;
    }

    return EnrollmentBucket.upcoming;
  }

  /// Deduplicates identical enrollments for the same course (for example when a
  /// backend join or admin approval + dummy confirmation produces two rows for
  /// the exact same course), while keeping genuinely distinct courses/LPKs intact.
  static List<Map<String, dynamic>> deduplicate(
    List<Map<String, dynamic>> items,
  ) {
    final mergedByKey = <String, Map<String, dynamic>>{};

    for (final raw in items) {
      final courseId = extractCourseId(raw);
      final bookingId = extractBookingId(raw);
      final bucket = classifyStatus(raw);

      final String key;
      if (courseId.isNotEmpty) {
        key = 'course:$courseId';
      } else if (bookingId.isNotEmpty) {
        key = 'booking:$bookingId';
      } else {
        final title = extractTitle(raw).toLowerCase().trim();
        final lpk = extractLpkName(raw).toLowerCase().trim();
        key = 'meta:$title|$lpk|${bucket.name}';
      }

      final existing = mergedByKey[key];
      if (existing == null) {
        mergedByKey[key] = Map<String, dynamic>.from(raw);
        continue;
      }

      mergedByKey[key] = _preferMoreComplete(existing, raw);
    }

    return mergedByKey.values.toList();
  }

  static int _bucketPriority(EnrollmentBucket b) {
    switch (b) {
      case EnrollmentBucket.completed:
        return 4;
      case EnrollmentBucket.ongoing:
        return 3;
      case EnrollmentBucket.upcoming:
        return 2;
      case EnrollmentBucket.cancelled:
        return 1;
    }
  }

  static Map<String, dynamic> _preferMoreComplete(
    Map<String, dynamic> a,
    Map<String, dynamic> b,
  ) {
    final rankA = _bucketPriority(classifyStatus(a));
    final rankB = _bucketPriority(classifyStatus(b));

    final primary = rankB > rankA ? Map<String, dynamic>.from(b) : Map<String, dynamic>.from(a);
    final secondary = rankB > rankA ? a : b;

    // Backfill any missing metadata from the duplicate row without losing state.
    for (final entry in secondary.entries) {
      final existingVal = primary[entry.key];
      if (existingVal == null || existingVal.toString().trim().isEmpty) {
        primary[entry.key] = entry.value;
      }
    }

    // Keep highest numeric progress if both exist on same bucket rank.
    final progA = double.tryParse((a['progress'] ?? a['progress_percentage'] ?? '0').toString()) ?? 0;
    final progB = double.tryParse((b['progress'] ?? b['progress_percentage'] ?? '0').toString()) ?? 0;
    if (rankA == rankB && progB > progA) {
      primary['progress'] = b['progress'] ?? progB;
    }

    return primary;
  }
}
