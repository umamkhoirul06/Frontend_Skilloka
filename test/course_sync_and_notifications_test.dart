import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:skilloka/core/error/exceptions.dart';
import 'package:skilloka/core/services/api_service.dart';
import 'package:skilloka/core/services/course_progress_service.dart';
import 'package:skilloka/core/services/notification_service.dart';
import 'package:skilloka/features/booking/data/models/booking_model.dart';
import 'package:skilloka/features/course/data/course_enrollment_utils.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('CourseEnrollmentUtils', () {
    test('deduplicates identical duplicate active enrollments for same course', () {
      final raw = [
        {
          'id': 11,
          'booking_id': 11,
          'course_id': 5,
          'course_title': 'Las Listrik Dasar',
          'lpk_name': 'LPK Mitra Karya',
          'status': 'confirmed',
          'progress': 0,
        },
        {
          'id': 99,
          'booking_id': 11,
          'course_id': 5,
          'course_title': 'Las Listrik Dasar',
          'lpk_name': 'LPK Mitra Karya',
          'status': 'ongoing',
          'progress': 25,
        },
      ];

      final deduped = CourseEnrollmentUtils.deduplicate(raw);
      expect(deduped.length, 1);
      expect(CourseEnrollmentUtils.classifyStatus(deduped.first), EnrollmentBucket.ongoing);
      expect(deduped.first['progress'], 25);
    });

    test('keeps distinct courses across different LPKs intact', () {
      final raw = [
        {
          'id': 1,
          'course_id': 10,
          'course_title': 'Digital Marketing',
          'lpk_name': 'LPK Alpha',
          'status': 'confirmed',
        },
        {
          'id': 2,
          'course_id': 20,
          'course_title': 'Teknik Otomotif',
          'lpk_name': 'LPK Beta',
          'status': 'paid',
        },
      ];

      final deduped = CourseEnrollmentUtils.deduplicate(raw);
      expect(deduped.length, 2);
    });

    test('treats paid/settlement/approved statuses consistently as ongoing', () {
      expect(
        CourseEnrollmentUtils.classifyStatus({'status': 'pending', 'payment_status': 'paid'}),
        EnrollmentBucket.ongoing,
      );
      expect(
        CourseEnrollmentUtils.classifyStatus({'status': 'settlement'}),
        EnrollmentBucket.ongoing,
      );
      expect(
        CourseEnrollmentUtils.classifyStatus({'status': 'pending'}),
        EnrollmentBucket.upcoming,
      );
      expect(
        CourseEnrollmentUtils.classifyStatus({'status': 'cancelled'}),
        EnrollmentBucket.cancelled,
      );
    });

    test('keeps unpaid Midtrans or pending bookings in upcoming instead of ongoing', () {
      expect(
        CourseEnrollmentUtils.classifyStatus({
          'status': 'active',
          'payment_method': 'midtrans',
          'payment_status': 'pending',
        }),
        EnrollmentBucket.upcoming,
      );
      expect(
        CourseEnrollmentUtils.classifyStatus({
          'status': 'confirmed',
          'payment_method': 'midtrans',
          'payment_status': 'unpaid',
        }),
        EnrollmentBucket.upcoming,
      );
      expect(
        CourseEnrollmentUtils.classifyStatus({
          'status': 'ongoing',
          'booking_status': 'pending',
        }),
        EnrollmentBucket.upcoming,
      );
      expect(
        CourseEnrollmentUtils.classifyStatus({
          'status': 'ongoing',
          'is_paid': false,
        }),
        EnrollmentBucket.upcoming,
      );
      // Admin LPK manual ACC for DOKU remains ongoing
      expect(
        CourseEnrollmentUtils.classifyStatus({
          'status': 'confirmed',
          'payment_method': 'doku',
          'payment_status': 'pending',
        }),
        EnrollmentBucket.ongoing,
      );
    });
  });

  group('CourseProgressService', () {
    test('prunes stale IDs so unchecked course stays 0% instead of jumping to 100%', () async {
      SharedPreferences.setMockInitialValues({
        'completed_modules_42': ['stale_1', 'stale_2', 'stale_3'],
      });

      final contents = [
        {'id': '101', 'title': 'Pengenalan'},
        {'id': '102', 'title': 'Praktik'},
        {'id': null, 'title': 'Evaluasi'},
      ];

      final loaded = await CourseProgressService.instance.loadCompletedModuleIds(
        '42',
        contents: contents,
      );
      expect(loaded, isEmpty);

      final snap = await CourseProgressService.instance.syncFromContents(
        courseId: '42',
        contents: contents,
        completedIds: loaded,
        markAsLastActive: true,
      );
      expect(snap.completedCount, 0);
      expect(snap.totalCount, 3);
      expect(snap.percent, 0);
    });

    test('syncs checked module across local snapshot and resolveEffectiveProgress', () async {
      final contents = [
        {'id': 'm1', 'title': 'Modul 1'},
        {'id': null, 'title': 'Modul 2'},
      ];

      final secondId = CourseProgressService.resolveModuleId(contents[1], 1);
      expect(secondId, 'mod_1');

      final snap = await CourseProgressService.instance.syncFromContents(
        courseId: '77',
        contents: contents,
        completedIds: {'m1'},
        markAsLastActive: true,
      );
      expect(snap.percent, 50);

      final effective = CourseProgressService.resolveEffectiveProgress(
        courseId: '77',
        serverCourse: {'course_id': '77', 'progress': 0},
        localSnapshot: await CourseProgressService.instance.getSnapshot('77'),
      );
      expect(effective.completedCount, 1);
      expect(effective.totalCount, 2);
      expect(effective.percent, 50);
    });
  });

  group('BookingModel & NotificationService', () {
    test('parses string amount and payment_status paid', () {
      final model = BookingModel.fromJson({
        'id': 8,
        'code': 'BK-008',
        'status': 'pending',
        'payment_status': 'paid',
        'amount': '1500000.00',
      });
      expect(model.amount, 1500000.0);
      expect(model.isConfirmed, isTrue);
      expect(model.isPending, isFalse);
    });

    test('treats unpaid midtrans booking as pending and extracts sandbox checkout url', () {
      final model = BookingModel.fromJson({
        'id': 9,
        'code': 'BKG-9',
        'status': 'active',
        'payment_method': 'midtrans',
        'payment_status': 'pending',
        'amount': 250000,
      });
      expect(model.isPending, isTrue);
      expect(model.isConfirmed, isFalse);

      final extracted = ApiService.extractMidtransCheckout({
        'data': {
          'payment': {
            'snap_token': 'abc-123-sandbox',
          },
        },
      });
      expect(extracted.snapToken, 'abc-123-sandbox');
      expect(
        ApiService.resolveMidtransCheckoutUrl(
          redirectUrl: extracted.redirectUrl,
          snapToken: extracted.snapToken,
        ),
        'https://app.sandbox.midtrans.com/snap/v2/vtweb/abc-123-sandbox',
      );
    });

    test('tracks unread count, banner display, and persisted preferences', () async {
      final svc = NotificationService.instance;
      await svc.ensureInitialized();

      await svc.pushLocalNotification(
        AppNotificationItem(
          id: 'test_notif_1',
          title: 'Materi Baru Diunggah',
          body: 'Modul K3 ditambahkan',
          type: 'course',
          createdAt: DateTime.now(),
          route: '/my-course/10',
        ),
      );

      expect(svc.activeBanner?.id, 'test_notif_1');
      expect(svc.unreadCount, greaterThanOrEqualTo(1));

      await svc.markRead('test_notif_1');
      svc.dismissBanner();
      expect(svc.activeBanner, isNull);
    });
  });

  group('AppExceptionHandler', () {
    test('maps technical server and rate-limit errors to friendly human messages', () {
      final err500 = AppExceptionHandler.friendlyHttpMessage(500, rawMessage: 'Server Error');
      expect(err500, isNot(contains('500')));
      expect(err500, isNot(contains('Server Error')));

      final err429 = AppExceptionHandler.friendlyHttpMessage(429, rawMessage: 'Too Many Attempts.');
      expect(err429, isNot(contains('429')));
      expect(err429.toLowerCase(), isNot(contains('too many attempts')));

      final rawEx = AppExceptionHandler.getFriendlyMessage(
        Exception('SocketException: Connection refused (errno = 111)'),
      );
      expect(rawEx, isNot(contains('SocketException')));
      expect(rawEx, isNot(contains('Exception:')));
    });
  });
}
