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
    final id = item['booking_id'] ?? item['id'];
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

  static EnrollmentBucket classifyStatus(Map<String, dynamic> item) {
    final s = (item['status'] ?? '').toString().toLowerCase().trim();
    final bs = (item['booking_status'] ?? '').toString().toLowerCase().trim();
    final sb = (item['status_belajar'] ?? '').toString().toLowerCase().trim();
    final ps = (item['payment_status'] ?? '').toString().toLowerCase().trim();

    if (s == 'completed' ||
        s == 'selesai' ||
        bs.contains('completed') ||
        sb == 'selesai_belajar') {
      return EnrollmentBucket.completed;
    }

    if (s == 'cancelled' ||
        s == 'canceled' ||
        s == 'rejected' ||
        s == 'dibatalkan' ||
        s == 'ditolak' ||
        s == 'expired' ||
        s == 'expire' ||
        bs == 'cancelled' ||
        bs == 'rejected') {
      return EnrollmentBucket.cancelled;
    }

    const activeTokens = {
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

    if (activeTokens.contains(s) ||
        activeTokens.contains(bs) ||
        activeTokens.contains(ps) ||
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
