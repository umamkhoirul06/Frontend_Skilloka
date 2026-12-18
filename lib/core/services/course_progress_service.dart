import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

class CourseProgressSnapshot {
  final String courseId;
  final int completedCount;
  final int totalCount;
  final int percent;
  final int updatedAtMs;

  const CourseProgressSnapshot({
    required this.courseId,
    required this.completedCount,
    required this.totalCount,
    required this.percent,
    this.updatedAtMs = 0,
  });

  factory CourseProgressSnapshot.fromJson(Map<String, dynamic> json) {
    final total = (json['total_count'] as num?)?.toInt() ?? 0;
    final completed = (json['completed_count'] as num?)?.toInt() ?? 0;
    final clampedCompleted = total > 0 ? completed.clamp(0, total) : 0;
    final computedPercent = total > 0
        ? ((clampedCompleted * 100) / total).round().clamp(0, 100)
        : 0;

    return CourseProgressSnapshot(
      courseId: json['course_id']?.toString() ?? '',
      completedCount: clampedCompleted,
      totalCount: total,
      percent: computedPercent,
      updatedAtMs: (json['updated_at_ms'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, dynamic> toJson() => {
        'course_id': courseId,
        'completed_count': completedCount,
        'total_count': totalCount,
        'percent': percent,
        'updated_at_ms': updatedAtMs,
      };
}

/// Shared progress coordinator so module ticks on CourseLearningScreen stay in sync
/// with MyCourseScreen and HomeScreen hero card.
class CourseProgressService extends ChangeNotifier {
  CourseProgressService._();
  static final CourseProgressService instance = CourseProgressService._();

  static const String _modulesPrefix = 'completed_modules_';
  static const String _snapshotPrefix = 'course_progress_snapshot_';
  static const String _lastActiveCourseKey = 'last_active_course_id';

  static String resolveModuleId(Map<String, dynamic> item, int index) {
    final rawId = item['id']?.toString().trim() ?? '';
    if (rawId.isNotEmpty) return rawId;
    return 'mod_$index';
  }

  static Set<String> extractValidModuleIds(List<Map<String, dynamic>> contents) {
    final valid = <String>{};
    for (int i = 0; i < contents.length; i++) {
      valid.add(resolveModuleId(contents[i], i));
    }
    return valid;
  }

  Future<Set<String>> loadCompletedModuleIds(
    String courseId, {
    List<Map<String, dynamic>>? contents,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final stored =
        (prefs.getStringList('$_modulesPrefix$courseId') ?? const <String>[])
            .where((e) => e.trim().isNotEmpty)
            .toSet();

    if (contents == null) {
      return stored;
    }

    final validIds = extractValidModuleIds(contents);
    final serverCompleted = <String>{};
    for (int i = 0; i < contents.length; i++) {
      final item = contents[i];
      if (item['is_completed'] == true || item['completed'] == true) {
        serverCompleted.add(resolveModuleId(item, i));
      }
    }

    final normalized = stored.intersection(validIds)..addAll(serverCompleted);
    if (normalized.length != stored.length ||
        !normalized.containsAll(stored)) {
      await prefs.setStringList('$_modulesPrefix$courseId', normalized.toList());
    }
    return normalized;
  }

  Future<CourseProgressSnapshot> syncFromContents({
    required String courseId,
    required List<Map<String, dynamic>> contents,
    required Set<String> completedIds,
    bool markAsLastActive = false,
  }) async {
    final validIds = extractValidModuleIds(contents);
    final sanitized = completedIds.intersection(validIds);
    final total = contents.length;
    final completed = total > 0 ? sanitized.length.clamp(0, total) : 0;
    final percent =
        total > 0 ? ((completed * 100) / total).round().clamp(0, 100) : 0;

    final snapshot = CourseProgressSnapshot(
      courseId: courseId,
      completedCount: completed,
      totalCount: total,
      percent: percent,
      updatedAtMs: DateTime.now().millisecondsSinceEpoch,
    );

    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList('$_modulesPrefix$courseId', sanitized.toList());
    await prefs.setString(
      '$_snapshotPrefix$courseId',
      jsonEncode(snapshot.toJson()),
    );
    if (markAsLastActive && courseId.isNotEmpty) {
      await prefs.setString(_lastActiveCourseKey, courseId);
    }

    notifyListeners();
    return snapshot;
  }

  Future<CourseProgressSnapshot?> getSnapshot(String courseId) async {
    if (courseId.isEmpty) return null;
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('$_snapshotPrefix$courseId');
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        return CourseProgressSnapshot.fromJson(
          Map<String, dynamic>.from(decoded),
        );
      }
    } catch (_) {}
    return null;
  }

  Future<Map<String, CourseProgressSnapshot>> getSnapshots(
    Iterable<String> courseIds,
  ) async {
    final result = <String, CourseProgressSnapshot>{};
    for (final id in courseIds.toSet()) {
      if (id.isEmpty) continue;
      final snap = await getSnapshot(id);
      if (snap != null) {
        result[id] = snap;
      }
    }
    return result;
  }

  Future<String?> getLastActiveCourseId() async {
    final prefs = await SharedPreferences.getInstance();
    final id = prefs.getString(_lastActiveCourseKey)?.trim();
    return (id != null && id.isNotEmpty) ? id : null;
  }

  static CourseProgressSnapshot resolveEffectiveProgress({
    required String courseId,
    required Map<String, dynamic> serverCourse,
    CourseProgressSnapshot? localSnapshot,
  }) {
    if (localSnapshot != null && localSnapshot.totalCount > 0) {
      return localSnapshot;
    }

    final totalLessons = _toInt(
      serverCourse['total_lessons_count'] ?? serverCourse['total_count'],
    );
    final completedLessons = _toInt(
      serverCourse['completed_lessons_count'] ?? serverCourse['completed_count'],
    );

    if (totalLessons > 0) {
      final safeCompleted = completedLessons.clamp(0, totalLessons);
      final percent =
          ((safeCompleted * 100) / totalLessons).round().clamp(0, 100);
      return CourseProgressSnapshot(
        courseId: courseId,
        completedCount: safeCompleted,
        totalCount: totalLessons,
        percent: percent,
      );
    }

    final status = (serverCourse['status'] ?? '').toString().toLowerCase();
    if (status == 'completed' || status == 'selesai') {
      return CourseProgressSnapshot(
        courseId: courseId,
        completedCount: 0,
        totalCount: 0,
        percent: 100,
      );
    }

    final rawProgress =
        serverCourse['progress'] ?? serverCourse['progress_percentage'];
    final parsed =
        (double.tryParse((rawProgress ?? '0').toString()) ?? 0.0).round();

    return CourseProgressSnapshot(
      courseId: courseId,
      completedCount: completedLessons,
      totalCount: totalLessons,
      percent: parsed.clamp(0, 100),
    );
  }

  static int _toInt(dynamic value) {
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '') ?? 0;
  }
}
