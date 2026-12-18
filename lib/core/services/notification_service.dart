import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../services/api_service.dart';
import '../navigation/app_router.dart';
import '../../features/course/data/course_enrollment_utils.dart';
import '../../core/widgets/organisms/hero_banner.dart';

class AppNotificationItem {
  final String id;
  final String title;
  final String body;
  final String type; // booking | payment | course | promo | system
  final DateTime createdAt;
  final String? route;
  final bool isRead;

  const AppNotificationItem({
    required this.id,
    required this.title,
    required this.body,
    required this.type,
    required this.createdAt,
    this.route,
    this.isRead = false,
  });

  AppNotificationItem copyWith({bool? isRead}) {
    return AppNotificationItem(
      id: id,
      title: title,
      body: body,
      type: type,
      createdAt: createdAt,
      route: route,
      isRead: isRead ?? this.isRead,
    );
  }

  factory AppNotificationItem.fromJson(Map<String, dynamic> json) {
    final rawTime = json['created_at']?.toString();
    return AppNotificationItem(
      id: json['id']?.toString() ?? '',
      title: json['title']?.toString() ?? 'Notifikasi',
      body: json['body']?.toString() ?? json['message']?.toString() ?? '',
      type: json['type']?.toString() ?? 'system',
      createdAt: rawTime != null
          ? (DateTime.tryParse(rawTime) ?? DateTime.now())
          : DateTime.now(),
      route: json['route']?.toString(),
      isRead: json['is_read'] == true || json['read_at'] != null,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'body': body,
        'type': type,
        'created_at': createdAt.toIso8601String(),
        'route': route,
        'is_read': isRead,
      };
}

class NotificationPreferences {
  final bool booking;
  final bool payment;
  final bool courseUpdate;
  final bool promo;
  final bool system;

  const NotificationPreferences({
    this.booking = true,
    this.payment = true,
    this.courseUpdate = true,
    this.promo = true,
    this.system = true,
  });

  NotificationPreferences copyWith({
    bool? booking,
    bool? payment,
    bool? courseUpdate,
    bool? promo,
    bool? system,
  }) {
    return NotificationPreferences(
      booking: booking ?? this.booking,
      payment: payment ?? this.payment,
      courseUpdate: courseUpdate ?? this.courseUpdate,
      promo: promo ?? this.promo,
      system: system ?? this.system,
    );
  }

  bool isEnabledFor(String type) {
    switch (type) {
      case 'booking':
        return booking;
      case 'payment':
        return payment;
      case 'course':
        return courseUpdate;
      case 'promo':
        return promo;
      default:
        return system;
    }
  }

  factory NotificationPreferences.fromJson(Map<String, dynamic> json) {
    return NotificationPreferences(
      booking: json['booking'] != false,
      payment: json['payment'] != false,
      courseUpdate: json['course_update'] != false,
      promo: json['promo'] != false,
      system: json['system'] != false,
    );
  }

  Map<String, dynamic> toJson() => {
        'booking': booking,
        'payment': payment,
        'course_update': courseUpdate,
        'promo': promo,
        'system': system,
      };
}

/// Manages real persisted notifications, preference toggles, subscribed-course
/// content/promo change detection, and foreground top-of-screen banner alerts.
class NotificationService extends ChangeNotifier {
  NotificationService._();
  static final NotificationService instance = NotificationService._();

  static const String _inboxKey = 'skilloka_notifications_inbox_v1';
  static const String _prefsKey = 'skilloka_notifications_prefs_v1';
  static const String _knownModulesPrefix = 'notif_known_modules_';
  static const String _knownStatusesKey = 'notif_known_booking_statuses';
  static const String _knownPromosKey = 'notif_known_promo_ids';

  final List<AppNotificationItem> _items = [];
  NotificationPreferences _preferences = const NotificationPreferences();
  AppNotificationItem? _activeBanner;
  bool _initialized = false;
  bool _isSyncing = false;
  Timer? _bannerDismissTimer;

  List<AppNotificationItem> get items => List.unmodifiable(_items);
  NotificationPreferences get preferences => _preferences;
  AppNotificationItem? get activeBanner => _activeBanner;
  int get unreadCount => _items.where((e) => !e.isRead).length;

  Future<void> ensureInitialized() async {
    if (_initialized) return;
    final prefs = await SharedPreferences.getInstance();

    final rawPrefs = prefs.getString(_prefsKey);
    if (rawPrefs != null && rawPrefs.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawPrefs);
        if (decoded is Map) {
          _preferences = NotificationPreferences.fromJson(
            Map<String, dynamic>.from(decoded),
          );
        }
      } catch (_) {}
    }

    final rawInbox = prefs.getString(_inboxKey);
    if (rawInbox != null && rawInbox.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawInbox);
        if (decoded is List) {
          _items
            ..clear()
            ..addAll(
              decoded
                  .whereType<Map>()
                  .map((e) => AppNotificationItem.fromJson(
                        Map<String, dynamic>.from(e),
                      )),
            );
        }
      } catch (_) {}
    }
    _initialized = true;
    notifyListeners();
  }

  Future<void> _saveInbox() async {
    final prefs = await SharedPreferences.getInstance();
    if (_items.length > 50) {
      _items.removeRange(50, _items.length);
    }
    await prefs.setString(
      _inboxKey,
      jsonEncode(_items.map((e) => e.toJson()).toList()),
    );
  }

  Future<void> updatePreferences(NotificationPreferences next) async {
    await ensureInitialized();
    _preferences = next;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefsKey, jsonEncode(next.toJson()));
    notifyListeners();
  }

  void dismissBanner() {
    _bannerDismissTimer?.cancel();
    if (_activeBanner != null) {
      _activeBanner = null;
      notifyListeners();
    }
  }

  void _showTopBanner(AppNotificationItem item) {
    _bannerDismissTimer?.cancel();
    _activeBanner = item;
    notifyListeners();
    _bannerDismissTimer = Timer(const Duration(seconds: 6), dismissBanner);
  }

  Future<void> pushLocalNotification(
    AppNotificationItem item, {
    bool showBanner = true,
  }) async {
    await ensureInitialized();
    if (!_preferences.isEnabledFor(item.type)) return;
    if (_items.any((e) => e.id == item.id)) return;

    _items.insert(0, item);
    await _saveInbox();
    if (showBanner) {
      _showTopBanner(item);
    } else {
      notifyListeners();
    }
  }

  Future<void> markRead(String id) async {
    await ensureInitialized();
    final idx = _items.indexWhere((e) => e.id == id);
    if (idx != -1 && !_items[idx].isRead) {
      _items[idx] = _items[idx].copyWith(isRead: true);
      await _saveInbox();
      notifyListeners();
    }
  }

  Future<void> markAllRead() async {
    await ensureInitialized();
    bool changed = false;
    for (int i = 0; i < _items.length; i++) {
      if (!_items[i].isRead) {
        _items[i] = _items[i].copyWith(isRead: true);
        changed = true;
      }
    }
    if (changed) {
      await _saveInbox();
      notifyListeners();
    }
  }

  Future<void> removeNotification(String id) async {
    await ensureInitialized();
    _items.removeWhere((e) => e.id == id);
    if (_activeBanner?.id == id) {
      dismissBanner();
    }
    await _saveInbox();
    notifyListeners();
  }

  /// Syncs live notifications from server state:
  /// 1. Subscribed course approval transitions & newly uploaded modules.
  /// 2. Newly published promo banners.
  /// 3. Optional backend `/notifications` endpoint if available.
  Future<void> syncFromServer(
    ApiService api, {
    List<BannerItem>? banners,
    List<Map<String, dynamic>>? rawEnrollments,
  }) async {
    await ensureInitialized();
    if (_isSyncing) return;
    _isSyncing = true;

    try {
      final token = await api.getToken();
      if (token == null || token.isEmpty) return;

      final prefs = await SharedPreferences.getInstance();

      // 1. Optional backend /notifications feed (ignored gracefully if 404).
      final serverNotifs = await api.getNotifications();
      if (serverNotifs['success'] == true) {
        final rawList = CourseEnrollmentUtils.extractRawList(serverNotifs['data']);
        for (final raw in rawList) {
          final notif = AppNotificationItem.fromJson(raw);
          if (notif.id.isNotEmpty) {
            await pushLocalNotification(notif, showBanner: !notif.isRead);
          }
        }
      }

      // 2. Promo banner detection (real API banners, excluding featured-course fallback).
      if (banners != null && _preferences.promo) {
        final knownPromos =
            (prefs.getStringList(_knownPromosKey) ?? const <String>[]).toSet();
        final realBanners =
            banners.where((b) => b.id.isNotEmpty && !b.id.startsWith('featured-')).toList();
        if (realBanners.isNotEmpty) {
          if (knownPromos.isEmpty) {
            await prefs.setStringList(
              _knownPromosKey,
              realBanners.map((b) => b.id).toList(),
            );
          } else {
            for (final banner in realBanners) {
              if (!knownPromos.contains(banner.id)) {
                knownPromos.add(banner.id);
                await pushLocalNotification(
                  AppNotificationItem(
                    id: 'promo_${banner.id}',
                    title: banner.title.isNotEmpty ? banner.title : 'Promo Skilloka Terbaru',
                    body: banner.subtitle?.isNotEmpty == true
                        ? banner.subtitle!
                        : 'Cek penawaran pelatihan terbaru yang sedang berlangsung.',
                    type: 'promo',
                    createdAt: DateTime.now(),
                    route: AppRouter.search,
                  ),
                );
              }
            }
            await prefs.setStringList(_knownPromosKey, knownPromos.toList());
          }
        }
      }

      // 3. Subscribed course status & newly uploaded materials.
      final enrollments = rawEnrollments ?? await _fetchRawEnrollments(api);
      final deduped = CourseEnrollmentUtils.deduplicate(enrollments);
      await _detectBookingTransitions(prefs, deduped);
      await _detectNewMaterials(api, prefs, deduped);
    } catch (e) {
      debugPrint('Notification sync error: $e');
    } finally {
      _isSyncing = false;
    }
  }

  Future<List<Map<String, dynamic>>> _fetchRawEnrollments(ApiService api) async {
    final res = await api.getMyCourses();
    if (res['success'] != true) return const [];
    return CourseEnrollmentUtils.extractRawList(res['data']);
  }

  Future<void> _detectBookingTransitions(
    SharedPreferences prefs,
    List<Map<String, dynamic>> enrollments,
  ) async {
    if (!_preferences.booking) return;

    Map<String, String> knownStatuses = {};
    final rawMap = prefs.getString(_knownStatusesKey);
    final isFirstRun = rawMap == null;
    if (rawMap != null && rawMap.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawMap);
        if (decoded is Map) {
          knownStatuses = decoded.map(
            (k, v) => MapEntry(k.toString(), v.toString()),
          );
        }
      } catch (_) {}
    }

    for (final item in enrollments) {
      final courseId = CourseEnrollmentUtils.extractCourseId(item);
      if (courseId.isEmpty) continue;
      final bucket = CourseEnrollmentUtils.classifyStatus(item);
      final prev = knownStatuses[courseId];
      knownStatuses[courseId] = bucket.name;

      if (!isFirstRun &&
          prev != EnrollmentBucket.ongoing.name &&
          bucket == EnrollmentBucket.ongoing) {
        final title = CourseEnrollmentUtils.extractTitle(item);
        await pushLocalNotification(
          AppNotificationItem(
            id: 'active_${courseId}_${DateTime.now().millisecondsSinceEpoch ~/ 60000}',
            title: 'Langganan Kursus Aktif',
            body: 'Kelas $title sudah disetujui dan siap dipelajari.',
            type: 'booking',
            createdAt: DateTime.now(),
            route: AppRouter.courseContentPath(courseId),
          ),
        );
      }
    }

    await prefs.setString(_knownStatusesKey, jsonEncode(knownStatuses));
  }

  Future<void> _detectNewMaterials(
    ApiService api,
    SharedPreferences prefs,
    List<Map<String, dynamic>> enrollments,
  ) async {
    if (!_preferences.courseUpdate) return;

    final ongoingCourses = enrollments
        .where((e) =>
            CourseEnrollmentUtils.classifyStatus(e) ==
            EnrollmentBucket.ongoing)
        .take(5)
        .toList();

    for (final course in ongoingCourses) {
      final courseId = CourseEnrollmentUtils.extractCourseId(course);
      if (courseId.isEmpty) continue;

      final res = await api.getCourseContent(courseId);
      if (res['success'] != true) continue;

      final contents = CourseEnrollmentUtils.extractRawList(res['data']);
      if (contents.isEmpty) continue;

      final moduleIds = <String>[];
      for (int i = 0; i < contents.length; i++) {
        final rawId = contents[i]['id']?.toString().trim();
        if (rawId != null && rawId.isNotEmpty) {
          moduleIds.add(rawId);
        } else {
          moduleIds.add('idx_$i');
        }
      }

      final storageKey = '$_knownModulesPrefix$courseId';
      final savedIds = prefs.getStringList(storageKey);

      if (savedIds == null) {
        await prefs.setStringList(storageKey, moduleIds);
        continue;
      }

      final savedSet = savedIds.toSet();
      final newModules = <Map<String, dynamic>>[];
      for (int i = 0; i < contents.length; i++) {
        if (!savedSet.contains(moduleIds[i])) {
          newModules.add(contents[i]);
        }
      }

      if (newModules.isNotEmpty) {
        await prefs.setStringList(storageKey, moduleIds);
        final courseTitle = CourseEnrollmentUtils.extractTitle(course);
        final firstNewTitle =
            newModules.first['title']?.toString() ?? 'Materi Baru';
        final bodyText = newModules.length == 1
            ? '$courseTitle: "$firstNewTitle" telah diunggah instruktur.'
            : '$courseTitle: ${newModules.length} materi baru telah diunggah.';

        await pushLocalNotification(
          AppNotificationItem(
            id: 'mod_${courseId}_${moduleIds.last}_${DateTime.now().millisecondsSinceEpoch ~/ 60000}',
            title: 'Materi Baru Diunggah',
            body: bodyText,
            type: 'course',
            createdAt: DateTime.now(),
            route: AppRouter.courseContentPath(courseId),
          ),
        );
      }
    }
  }
}
