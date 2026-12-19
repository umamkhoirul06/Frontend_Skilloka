// App Router configuration using GoRouter
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../services/api_service.dart';
import '../services/notification_service.dart';
import '../widgets/organisms/top_notification_banner.dart';

import '../../features/splash/presentation/pages/splash_screen.dart';
import '../../features/auth/presentation/pages/onboarding_screen.dart';
import '../../features/auth/presentation/pages/login_screen.dart';
import '../../features/auth/presentation/pages/register_screen.dart';
import '../../features/auth/presentation/pages/education_onboarding_screen.dart';
import '../../features/home/presentation/pages/home_screen.dart';
import '../../features/course/presentation/pages/course_detail_screen.dart';
import '../../features/course/presentation/pages/lpk_detail_screen.dart';
import '../../features/course/presentation/pages/my_courses_screen.dart';
import '../../features/course/presentation/pages/course_learning_screen.dart';
import '../../features/course/presentation/pages/search_screen.dart';
import '../../features/course/presentation/pages/chatbot_screen.dart';
import '../../features/course/presentation/pages/review_screen.dart';
import '../../features/booking/presentation/pages/booking_screen.dart';
import '../../features/booking/presentation/pages/pending_booking_screen.dart';
import '../../features/booking/presentation/pages/bookings_list_screen.dart';
import '../../features/booking/presentation/pages/booking_success_screen.dart';
import '../../features/booking/presentation/pages/digital_receipt_screen.dart';
import '../../features/profile/presentation/pages/profile_screen.dart';
import '../../features/profile/presentation/pages/edit_profile_screen.dart';
import '../../features/profile/presentation/pages/certificates_screen.dart';
import '../../features/profile/presentation/pages/favorites_screen.dart';
import '../../features/profile/presentation/pages/notifications_screen.dart';
import '../../features/profile/presentation/pages/help_screen.dart';
import '../../features/profile/presentation/pages/about_screen.dart';
import '../../features/component_gallery/presentation/pages/component_gallery_screen.dart';
import '../../features/profile/presentation/pages/settings_screen.dart';
import '../../features/course/presentation/pages/relevant_courses_screen.dart';
import '../services/course_relevance_service.dart';

class AppRouter {
  AppRouter._();

  static final _rootNavigatorKey = GlobalKey<NavigatorState>();
  static final _shellNavigatorKey = GlobalKey<NavigatorState>();

  // Route names
  static const String splash = '/';
  static const String onboarding = '/onboarding';
  static const String login = '/login';
  static const String register = '/register';
  static const String educationOnboarding = '/education-onboarding';
  static const String relevantCourses = '/relevant-courses';
  static const String home = '/home';
  static const String search = '/search';
  static const String myCourses = '/my-courses';
  static const String chatbot = '/chatbot';
  static const String courseContent = '/my-course/:courseId';
  static const String courseReview = '/review/:courseId';
  static const String courseDetail = '/course/:id';
  static const String lpkDetail = '/lpk/:id';

  // ✅ FIX: booking hanya pakai courseId (tidak dobel)
  static const String booking = '/booking/:courseId';

  // ✅ FIX: pendingBooking sudah didefinisikan dengan benar
  static const String pendingBooking = '/pending-booking/:bookingId';

  // ✅ FIX: bookingSuccess pakai bookingId
  static const String bookingSuccess = '/booking-success/:bookingId';

  // Digital Receipt (2 Template: Printer Kecil & Besar)
  static const String digitalReceipt = '/receipt/:bookingId';

  static const String bookings = '/bookings';
  static const String profile = '/profile';
  static const String editProfile = '/profile/edit';
  static const String certificates = '/profile/certificates';
  static const String favorites = '/profile/favorites';
  static const String notifications = '/profile/notifications';
  static const String settings = '/profile/settings';
  static const String help = '/profile/help';
  static const String about = '/profile/about';
  static const String componentGallery = '/components';

  // ✅ Helper untuk navigasi yang aman (mengganti :param dengan nilai asli)
  static String bookingPath(String courseId) => '/booking/$courseId';
  static String pendingBookingPath(String bookingId) =>
      '/pending-booking/$bookingId';
  static String bookingSuccessPath(String bookingId) =>
      '/booking-success/$bookingId';
  static String digitalReceiptPath(String bookingId) =>
      '/receipt/$bookingId';
  static String courseDetailPath(String id) => '/course/$id';
  static String lpkDetailPath(String id) => '/lpk/$id';
  static String courseContentPath(String courseId) => '/my-course/$courseId';
  static String courseReviewPath(String courseId) => '/review/$courseId';

  static final GoRouter router = GoRouter(
    navigatorKey: _rootNavigatorKey,
    initialLocation: splash,
    debugLogDiagnostics: kDebugMode,
    routes: [
      // Splash Screen
      GoRoute(path: splash, builder: (context, state) => const SplashScreen()),

      // Onboarding (intro app)
      GoRoute(
        path: onboarding,
        pageBuilder: (context, state) => CustomTransitionPage(
          key: state.pageKey,
          child: const OnboardingScreen(),
          transitionsBuilder: (
            context,
            animation,
            secondaryAnimation,
            child,
          ) {
            return FadeTransition(opacity: animation, child: child);
          },
        ),
      ),

      // Education Onboarding (setelah login pertama)
      GoRoute(
        path: educationOnboarding,
        pageBuilder: (context, state) => CustomTransitionPage(
          key: state.pageKey,
          child: const EducationOnboardingScreen(),
          transitionsBuilder: _slideUpTransition,
        ),
      ),

      // Relevant Courses (Curated results directly following profiling onboarding)
      GoRoute(
        path: relevantCourses,
        pageBuilder: (context, state) {
          final extra = state.extra;
          return CustomTransitionPage(
            key: state.pageKey,
            child: RelevantCoursesScreen(
              preference: extra is UserProfilePreference ? extra : null,
            ),
            transitionsBuilder: _slideUpTransition,
          );
        },
      ),

      // Auth
      GoRoute(
        path: login,
        pageBuilder: (context, state) => CustomTransitionPage(
          key: state.pageKey,
          child: const LoginScreen(),
          transitionDuration: const Duration(milliseconds: 950),
          reverseTransitionDuration: const Duration(milliseconds: 650),
          transitionsBuilder: _cinematicLoginTransition,
        ),
      ),
      GoRoute(
        path: register,
        pageBuilder: (context, state) => CustomTransitionPage(
          key: state.pageKey,
          child: const RegisterScreen(),
          transitionsBuilder: _slideUpTransition,
        ),
      ),

      // Main Shell (Bottom Navigation)
      ShellRoute(
        navigatorKey: _shellNavigatorKey,
        builder: (context, state, child) => MainShell(child: child),
        routes: [
          GoRoute(
            path: home,
            pageBuilder: (context, state) => NoTransitionPage(
              key: state.pageKey,
              child: const HomeScreen(),
            ),
          ),
          GoRoute(
            path: myCourses,
            pageBuilder: (context, state) => NoTransitionPage(
              key: state.pageKey,
              child: const MyCourseScreen(),
            ),
          ),
          GoRoute(
            path: bookings,
            pageBuilder: (context, state) => NoTransitionPage(
              key: state.pageKey,
              child: const BookingsListScreen(),
            ),
          ),
          GoRoute(
            path: profile,
            pageBuilder: (context, state) => NoTransitionPage(
              key: state.pageKey,
              child: const ProfileScreen(),
            ),
          ),
        ],
      ),

      // Search
      GoRoute(
        path: search,
        pageBuilder: (context, state) {
          final q = state.uri.queryParameters['q'];
          final cat = state.uri.queryParameters['category'];
          return CustomTransitionPage(
            key: state.pageKey,
            child: SearchScreen(initialQuery: q, initialCategory: cat),
            transitionsBuilder: _slideRightTransition,
          );
        },
      ),

      // Chatbot
      GoRoute(
        path: chatbot,
        pageBuilder: (context, state) => CustomTransitionPage(
          key: state.pageKey,
          child: const ChatbotScreen(),
          transitionsBuilder: _slideRightTransition,
        ),
      ),

      // Course Detail
      GoRoute(
        path: courseDetail,
        pageBuilder: (context, state) {
          final courseId = state.pathParameters['id']!;
          return CustomTransitionPage(
            key: state.pageKey,
            child: CourseDetailScreen(courseId: courseId),
            transitionsBuilder: _slideRightTransition,
          );
        },
      ),

      // Course Learning (Materi, Absensi, Sertifikat)
      GoRoute(
        path: courseContent,
        pageBuilder: (context, state) {
          final courseId = state.pathParameters['courseId']!;
          return CustomTransitionPage(
            key: state.pageKey,
            child: CourseLearningScreen(courseId: courseId),
            transitionsBuilder: _slideRightTransition,
          );
        },
      ),

      // Course Review
      GoRoute(
        path: courseReview,
        pageBuilder: (context, state) {
          final courseId = state.pathParameters['courseId']!;
          final extra = state.extra as Map<String, dynamic>?;
          return CustomTransitionPage(
            key: state.pageKey,
            child: ReviewScreen(
              courseId: courseId,
              courseTitle: extra?['title'] ?? 'Kursus',
              lpkName: extra?['lpkName'],
            ),
            transitionsBuilder: _slideRightTransition,
          );
        },
      ),

      // LPK Detail
      GoRoute(
        path: lpkDetail,
        pageBuilder: (context, state) {
          final lpkId = state.pathParameters['id']!;
          return CustomTransitionPage(
            key: state.pageKey,
            child: LPKDetailScreen(lpkId: lpkId),
            transitionsBuilder: _slideRightTransition,
          );
        },
      ),

      // ✅ FIX: Booking — path langsung pakai constant (tidak dobel /:courseId)
      GoRoute(
        path: booking,
        pageBuilder: (context, state) {
          final courseId = state.pathParameters['courseId']!;
          return CustomTransitionPage(
            key: state.pageKey,
            child: BookingScreen(courseId: courseId),
            transitionsBuilder: _slideUpTransition,
          );
        },
      ),

      // ✅ FIX: Pending Booking — path sudah include /:bookingId di constant
      GoRoute(
        path: pendingBooking,
        pageBuilder: (context, state) {
          final bookingId = state.pathParameters['bookingId']!;
          final extra = state.extra is Map<String, dynamic>
              ? state.extra as Map<String, dynamic>
              : null;
          return CustomTransitionPage(
            key: state.pageKey,
            child: PendingBookingScreen(
              bookingId: bookingId,
              initialSnapUrl: extra?['snapUrl']?.toString(),
              initialSnapToken: extra?['snapToken']?.toString(),
              initialError: extra?['initialError']?.toString(),
            ),
            transitionsBuilder: _slideRightTransition,
          );
        },
      ),

      // ✅ FIX: Booking Success — pakai bookingId, path sudah include /:bookingId
      GoRoute(
        path: bookingSuccess,
        pageBuilder: (context, state) {
          final bookingId = state.pathParameters['bookingId']!;
          return CustomTransitionPage(
            key: state.pageKey,
            child: BookingSuccessScreen(bookingId: bookingId),
            transitionsBuilder: _fadeScaleTransition,
          );
        },
      ),

      // Struk Pembayaran Digital (2 Template: Printer Kecil & Besar)
      GoRoute(
        path: digitalReceipt,
        pageBuilder: (context, state) {
          final bookingId = state.pathParameters['bookingId']!;
          final extra = state.extra as Map<String, dynamic>?;
          return CustomTransitionPage(
            key: state.pageKey,
            child: DigitalReceiptScreen(
              bookingId: bookingId,
              initialData: extra,
            ),
            transitionsBuilder: _slideUpTransition,
          );
        },
      ),

      // Profile Sub-pages
      GoRoute(
        path: editProfile,
        pageBuilder: (context, state) => CustomTransitionPage(
          key: state.pageKey,
          child: const EditProfileScreen(),
          transitionsBuilder: _slideRightTransition,
        ),
      ),
      GoRoute(
        path: certificates,
        pageBuilder: (context, state) => CustomTransitionPage(
          key: state.pageKey,
          child: const CertificatesScreen(),
          transitionsBuilder: _slideRightTransition,
        ),
      ),
      GoRoute(
        path: favorites,
        pageBuilder: (context, state) => CustomTransitionPage(
          key: state.pageKey,
          child: const FavoritesScreen(),
          transitionsBuilder: _slideRightTransition,
        ),
      ),
      GoRoute(
        path: notifications,
        pageBuilder: (context, state) => CustomTransitionPage(
          key: state.pageKey,
          child: const NotificationsScreen(),
          transitionsBuilder: _slideRightTransition,
        ),
      ),
      GoRoute(
        path: help,
        pageBuilder: (context, state) => CustomTransitionPage(
          key: state.pageKey,
          child: const HelpScreen(),
          transitionsBuilder: _slideRightTransition,
        ),
      ),
      GoRoute(
        path: about,
        pageBuilder: (context, state) => CustomTransitionPage(
          key: state.pageKey,
          child: const AboutScreen(),
          transitionsBuilder: _slideRightTransition,
        ),
      ),
      GoRoute(
        path: settings,
        pageBuilder: (context, state) => CustomTransitionPage(
          key: state.pageKey,
          child: const SettingsScreen(), // ✅ FIX: pakai SettingsScreen yang benar
          transitionsBuilder: _slideRightTransition,
        ),
      ),
      // Component Gallery (Development)
      GoRoute(
        path: componentGallery,
        builder: (context, state) => const ComponentGalleryScreen(),
      ),
    ],
  );

  // Transition Builders
  static Widget _slideUpTransition(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    return SlideTransition(
      position: Tween<Offset>(
        begin: const Offset(0, 1),
        end: Offset.zero,
      ).animate(CurvedAnimation(parent: animation, curve: Curves.easeOutCubic)),
      child: child,
    );
  }

  static Widget _slideRightTransition(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    return SlideTransition(
      position: Tween<Offset>(
        begin: const Offset(1, 0),
        end: Offset.zero,
      ).animate(CurvedAnimation(parent: animation, curve: Curves.easeOutCubic)),
      child: child,
    );
  }

  static Widget _fadeScaleTransition(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    return FadeTransition(
      opacity: animation,
      child: ScaleTransition(
        scale: Tween<double>(begin: 0.95, end: 1.0).animate(
          CurvedAnimation(parent: animation, curve: Curves.easeOutCubic),
        ),
        child: child,
      ),
    );
  }

  static Widget _cinematicLoginTransition(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    // Cinematic slow-motion curve with silky smooth deceleration
    final curvedAnimation = CurvedAnimation(
      parent: animation,
      curve: Curves.fastLinearToSlowEaseIn,
      reverseCurve: Curves.easeInCubic,
    );

    final slideUp = Tween<Offset>(
      begin: const Offset(0.0, 0.12),
      end: Offset.zero,
    ).animate(curvedAnimation);

    final scale = Tween<double>(
      begin: 0.93,
      end: 1.0,
    ).animate(CurvedAnimation(
      parent: animation,
      curve: Curves.easeOutCubic,
    ));

    final fade = Tween<double>(
      begin: 0.0,
      end: 1.0,
    ).animate(CurvedAnimation(
      parent: animation,
      curve: const Interval(0.0, 0.80, curve: Curves.easeOut),
    ));

    return FadeTransition(
      opacity: fade,
      child: SlideTransition(
        position: slideUp,
        child: ScaleTransition(
          scale: scale,
          child: child,
        ),
      ),
    );
  }
}

/// Main Shell with Bottom Navigation
class MainShell extends StatefulWidget {
  final Widget child;
  const MainShell({super.key, required this.child});

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _syncNotifications();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _syncNotifications();
    }
  }

  Future<void> _syncNotifications() async {
    await NotificationService.instance.ensureInitialized();
    await NotificationService.instance.syncFromServer(ApiService());
  }

  @override
  Widget build(BuildContext context) {
    return TopNotificationOverlay(
      child: Scaffold(
        body: widget.child,
        bottomNavigationBar: const MainBottomNavigation(),
      ),
    );
  }
}

/// Floating Docked Bottom Navigation Bar — Terinspirasi dari Modern Learning UI
class MainBottomNavigation extends StatelessWidget {
  const MainBottomNavigation({super.key});

  int _calculateSelectedIndex(BuildContext context) {
    final location = GoRouterState.of(context).uri.path;
    if (location.startsWith('/home')) return 0;
    if (location.startsWith('/search')) return 1;
    if (location.startsWith('/my-courses')) return 2;
    if (location.startsWith('/profile')) return 3;
    return 0;
  }

  void _onItemTapped(BuildContext context, int index) {
    HapticFeedback.selectionClick();
    switch (index) {
      case 0:
        context.go(AppRouter.home);
        break;
      case 1:
        context.push(AppRouter.search);
        break;
      case 2:
        context.go(AppRouter.myCourses);
        break;
      case 3:
        context.go(AppRouter.profile);
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final selectedIndex = _calculateSelectedIndex(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      height: 68 + MediaQuery.of(context).padding.bottom,
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).padding.bottom),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF0F172A).withValues(alpha: isDark ? 0.4 : 0.08),
            blurRadius: 20,
            offset: const Offset(0, -4),
          ),
        ],
      ),
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              // Tab 0: Beranda
              _buildNavItem(
                context,
                index: 0,
                isSelected: selectedIndex == 0,
                icon: Icons.home_rounded,
                onTap: () => _onItemTapped(context, 0),
              ),
              // Tab 1: Cari
              _buildNavItem(
                context,
                index: 1,
                isSelected: selectedIndex == 1,
                icon: Icons.search_rounded,
                onTap: () => _onItemTapped(context, 1),
              ),
              // Center Spacer for Raised Chatbot Button
              const SizedBox(width: 56),
              // Tab 2: Kursus Saya
              _buildNavItem(
                context,
                index: 2,
                isSelected: selectedIndex == 2,
                icon: Icons.menu_book_rounded,
                onTap: () => _onItemTapped(context, 2),
              ),
              // Tab 3: Profil
              _buildNavItem(
                context,
                index: 3,
                isSelected: selectedIndex == 3,
                icon: Icons.person_rounded,
                onTap: () => _onItemTapped(context, 3),
              ),
            ],
          ),

          // Center Raised Button (Tanya AI Loka)
          Positioned(
            top: -14,
            child: GestureDetector(
              onTap: () {
                HapticFeedback.mediumImpact();
                context.push(AppRouter.chatbot);
              },
              child: Container(
                width: 54,
                height: 54,
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFF2563EB), Color(0xFF1D4ED8)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: isDark ? const Color(0xFF1E293B) : Colors.white,
                    width: 3.5,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF2563EB).withValues(alpha: 0.42),
                      blurRadius: 14,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    const Icon(
                      Icons.smart_toy_rounded,
                      color: Colors.white,
                      size: 24,
                    ),
                    Positioned(
                      top: 10,
                      right: 11,
                      child: Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          color: const Color(0xFF4ADE80),
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 1.2),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildNavItem(
    BuildContext context, {
    required int index,
    required bool isSelected,
    required IconData icon,
    required VoidCallback onTap,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final activeColor = isDark ? const Color(0xFF60A5FA) : const Color(0xFF0F172A);
    final inactiveColor = const Color(0xFF94A3B8);

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 24,
              color: isSelected ? activeColor : inactiveColor,
            ),
            const SizedBox(height: 4),
            // Active indicator dot matching reference image
            Container(
              width: 5,
              height: 5,
              decoration: BoxDecoration(
                color: isSelected ? activeColor : Colors.transparent,
                shape: BoxShape.circle,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
