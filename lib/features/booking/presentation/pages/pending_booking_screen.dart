import 'dart:async';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_shapes.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/navigation/app_router.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/error/exceptions.dart';
import '../../../../core/services/api_service.dart';
import '../../../../core/services/notification_service.dart';
import '../../../../core/di/injection_container.dart';
import '../../../../core/widgets/atoms/animated_button.dart';

/// Halaman Menunggu Pembayaran & Approval — PRD Section 25 & Midtrans Integration
class PendingBookingScreen extends StatefulWidget {
  final String bookingId;
  final String? initialSnapUrl;
  final String? initialSnapToken;
  final String? initialError;

  const PendingBookingScreen({
    super.key,
    required this.bookingId,
    this.initialSnapUrl,
    this.initialSnapToken,
    this.initialError,
  });

  @override
  State<PendingBookingScreen> createState() => _PendingBookingScreenState();
}

class _PendingBookingScreenState extends State<PendingBookingScreen> {
  bool _isApproved = false;
  bool _isCancelled = false;
  bool _isPaying = false;
  bool _isSimulating = false;
  bool _isChecking = false;
  String _statusLabel = 'Menunggu pembayaran kursus via Midtrans.';
  Map<String, dynamic>? _bookingData;
  String? _cachedSnapUrl;
  String? _cachedSnapToken;
  Timer? _pollTimer;
  int _pollCount = 0;
  int _rateLimitStreak = 0;
  static const int _maxPolls = 60; // max ~5 menit polling
  static const int _basePollSeconds = 5;

  final ApiService _apiService = ApiService();

  @override
  void initState() {
    super.initState();
    _cachedSnapToken = widget.initialSnapToken;
    _cachedSnapUrl = ApiService.resolveMidtransCheckoutUrl(
      redirectUrl: widget.initialSnapUrl,
      snapToken: widget.initialSnapToken,
    );

    if (widget.initialError != null &&
        widget.initialError!.isNotEmpty &&
        _cachedSnapUrl == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(widget.initialError!),
            backgroundColor: AppColors.error,
            behavior: SnackBarBehavior.floating,
          ),
        );
      });
    }

    _checkStatus();
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    super.dispose();
  }

  void _scheduleNextPoll([int? delaySeconds]) {
    _pollTimer?.cancel();
    if (!mounted || _isApproved || _isCancelled || _pollCount >= _maxPolls) {
      return;
    }
    final interval = delaySeconds ?? _basePollSeconds;
    _pollTimer = Timer(Duration(seconds: interval), _checkStatus);
  }

  int _backoffSeconds() {
    // 15s -> 30s -> 60s saat server mengembalikan 429 Too Many Attempts
    final exponent = (_rateLimitStreak - 1).clamp(0, 2);
    return 15 * (1 << exponent);
  }

  /// Membuka popup / in-app browser Midtrans Snap Checkout
  Future<void> _startPayment() async {
    if (_isPaying) return;

    setState(() => _isPaying = true);

    try {
      String? redirectUrl = _cachedSnapUrl;

      if (redirectUrl == null || redirectUrl.isEmpty) {
        final payInit = await _apiService.initiateMidtransPayment(
          bookingId: widget.bookingId,
          cachedData: _bookingData,
        );

        if (payInit.statusCode == 429) {
          _rateLimitStreak++;
          _scheduleNextPoll(_backoffSeconds());
        }

        if (payInit.redirectUrl == null || payInit.redirectUrl!.isEmpty) {
          throw Exception(
            payInit.errorMessage ??
                'Token atau tautan pembayaran tidak diterima dari server.',
          );
        }

        redirectUrl = payInit.redirectUrl;
        _cachedSnapUrl = redirectUrl;
        _cachedSnapToken = payInit.snapToken ?? _cachedSnapToken;
      }

      final checkoutUri = Uri.parse(redirectUrl!);

      // Buka dengan inAppBrowserView (Chrome Custom Tabs) agar pengalaman mulus di dalam app
      bool opened = false;
      try {
        opened = await launchUrl(
          checkoutUri,
          mode: LaunchMode.inAppBrowserView,
        );
      } catch (_) {
        opened = await launchUrl(
          checkoutUri,
          mode: LaunchMode.externalApplication,
        );
      }

      if (!opened) {
        throw Exception('Halaman pembayaran Midtrans gagal dibuka.');
      }

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Checkout Midtrans dibuka. Silakan selesaikan pembayaran.'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }

      // Cek status singkat setelah user kembali dari checkout
      _scheduleNextPoll(3);
    } catch (e) {
      if (!mounted) return;
      final friendly = AppExceptionHandler.getFriendlyMessage(
        e,
        fallback: 'Pembayaran belum dapat dibuka saat ini. Silakan coba beberapa saat lagi.',
      );
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(friendly),
          backgroundColor: AppColors.error,
          behavior: SnackBarBehavior.floating,
        ),
      );
    } finally {
      if (mounted) setState(() => _isPaying = false);
    }
  }

  /// Cek status booking secara real-time ke backend Laravel
  Future<void> _checkStatus() async {
    if (_isChecking || _isApproved || _isCancelled || _pollCount >= _maxPolls) {
      return;
    }
    _isChecking = true;
    _pollCount++;

    try {
      final response = await sl<ApiClient>().get('/bookings/${widget.bookingId}');

      if (!mounted) return;

      if (response.statusCode == 429) {
        _rateLimitStreak++;
        setState(() {
          _statusLabel =
              'Server sedang membatasi permintaan sementara. Menunggu sebelum memeriksa ulang...';
        });
        _scheduleNextPoll(_backoffSeconds());
        return;
      }

      if (response.statusCode == 200 && response.data is Map) {
        _rateLimitStreak = 0;
        final rawMap = Map<String, dynamic>.from(response.data as Map);
        final data = rawMap['data'] is Map
            ? Map<String, dynamic>.from(rawMap['data'] as Map)
            : rawMap;

        // Cache snap_token / redirect_url jika tersedia dari detail booking
        final checkout = ApiService.extractMidtransCheckout(rawMap);
        final resolvedUrl = ApiService.resolveMidtransCheckoutUrl(
          redirectUrl: checkout.redirectUrl,
          snapToken: checkout.snapToken,
        );
        if (resolvedUrl != null && resolvedUrl.isNotEmpty) {
          _cachedSnapUrl ??= resolvedUrl;
          _cachedSnapToken ??= checkout.snapToken;
        }

        final status = (data['status']?.toString() ?? 'pending').toLowerCase().trim();
        final payStatus =
            (data['payment_status']?.toString() ?? '').toLowerCase().trim();
        final payMethod =
            (data['payment_method']?.toString() ?? '').toLowerCase().trim();

        const unpaidTokens = {
          'pending',
          'unpaid',
          'waiting',
          'waiting_payment',
          'pending_payment',
          'menunggu',
          'menunggu_pembayaran',
          'belum_bayar',
          'belum_dibayar',
        };

        // Status sukses / lunas / terkonfirmasi
        const approvedTokens = {
          'confirmed',
          'approved',
          'completed',
          'paid',
          'lunas',
          'selesai',
          'disetujui',
          'dikonfirmasi',
          'settlement',
          'capture',
          'success',
        };
        final isUnpaidMidtrans =
            payMethod == 'midtrans' && unpaidTokens.contains(payStatus);
        final isApproved = !isUnpaidMidtrans &&
            (approvedTokens.contains(status) ||
                approvedTokens.contains(payStatus));

        // Status dibatalkan / gagal
        final isCancelled = [
          'cancelled',
          'canceled',
          'rejected',
          'dibatalkan',
          'ditolak',
          'expire',
          'expired',
          'deny',
        ].contains(status);

        if (isApproved) {
          _pollTimer?.cancel();
          setState(() {
            _isApproved = true;
            _bookingData = data;
          });

          final courseTitle = (data['course']?['title'] ??
                  data['schedule']?['course_title'] ??
                  'Pelatihan Skilloka')
              .toString();
          await NotificationService.instance.pushLocalNotification(
            AppNotificationItem(
              id: 'pay_${widget.bookingId}',
              title: 'Pembayaran Terkonfirmasi',
              body: 'Pendaftaran $courseTitle berhasil dibayar dan terverifikasi.',
              type: 'payment',
              createdAt: DateTime.now(),
              route: AppRouter.bookingSuccessPath(widget.bookingId),
            ),
            showBanner: false,
          );

          // Otomatis transisi ke halaman sukses jika pembayaran sudah terverifikasi!
          if (mounted) {
            context.pushReplacement(AppRouter.bookingSuccessPath(widget.bookingId));
          }
          return;
        } else if (isCancelled) {
          _pollTimer?.cancel();
          setState(() {
            _isCancelled = true;
            _bookingData = data;
          });
          return;
        } else {
          setState(() {
            _bookingData = data;
            if (status.contains('menunggu') || status.contains('pending')) {
              _statusLabel = 'Pendaftaran berhasil dibuat. Silakan lakukan pembayaran via Midtrans.';
            } else {
              _statusLabel = 'Status pendaftaran: ${data['status'] ?? 'Menunggu Verifikasi'}.';
            }
          });
        }
      }
      _scheduleNextPoll();
    } catch (e) {
      debugPrint("Polling error: $e");
      if (e.toString().toLowerCase().contains('too many attempts') ||
          e.toString().contains('429')) {
        _rateLimitStreak++;
        _scheduleNextPoll(_backoffSeconds());
      } else {
        _scheduleNextPoll();
      }
    } finally {
      _isChecking = false;
    }
  }

  /// Simulasi pembayaran berhasil (fitur bantuan demo expo / presentasi)
  Future<void> _simulatePaymentSuccess() async {
    if (_isSimulating) return;
    setState(() => _isSimulating = true);

    try {
      // 1. Panggil endpoint resmi confirm-dummy via ApiService
      final res = await _apiService.confirmPaymentSimulation(
        bookingId: widget.bookingId,
        method: 'midtrans',
      );

      // 2. Fallback via ApiClient jika perlu
      if (res['success'] != true) {
        try {
          await sl<ApiClient>().post('/payment/confirm-dummy', data: {
            'booking_id': widget.bookingId,
            'method': 'midtrans',
            'is_demo': true,
          });
        } catch (_) {}
      }

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Pembayaran (Dev) berhasil disimulasikan.'),
            backgroundColor: AppColors.success,
            duration: Duration(seconds: 2),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }

      // Jeda singkat agar server DB menyelesaikan commit transaksi
      await Future.delayed(const Duration(milliseconds: 600));
      await _checkStatus();
      if (!_isApproved && mounted) {
        context.pushReplacement(AppRouter.bookingSuccessPath(widget.bookingId));
      }
    } catch (e) {
      debugPrint("Simulate payment error: $e");
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              AppExceptionHandler.getFriendlyMessage(
                e,
                fallback: 'Simulasi pembayaran belum berhasil. Silakan coba lagi.',
              ),
            ),
            backgroundColor: AppColors.error,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isSimulating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Status Pendaftaran'),
        backgroundColor: AppColors.background,
        elevation: 0,
        automaticallyImplyLeading: _isApproved || _isCancelled,
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: _isCancelled
              ? _buildCancelled()
              : _isApproved
                  ? _buildApproved()
                  : _buildPending(),
        ),
      ),
    );
  }

  // ─── STATE: MENUNGGU PEMBAYARAN ───────────────────────────────────────────
  Widget _buildPending() {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        const Spacer(),
        // Loading / Status Visual
        Container(
          width: 90,
          height: 90,
          decoration: BoxDecoration(
            color: AppColors.primaryContainer.withValues(alpha: 0.7),
            shape: BoxShape.circle,
          ),
          child: const Padding(
            padding: EdgeInsets.all(22),
            child: CircularProgressIndicator(strokeWidth: 3),
          ),
        ),
        const SizedBox(height: 24),

        Text(
          'Menunggu Pembayaran Midtrans',
          style: AppTypography.headlineSmall,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 8),

        Text(
          _statusLabel,
          style: AppTypography.bodyMedium.copyWith(color: AppColors.textSecondary),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 24),

        // Info Booking Ringkas
        if (_bookingData != null) _buildBookingInfoCard(),

        const SizedBox(height: 24),

        // Tombol Bayar via Midtrans
        SizedBox(
          width: double.infinity,
          child: ElevatedButton.icon(
            onPressed: _isPaying ? null : _startPayment,
            icon: _isPaying
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                  )
                : const Icon(Icons.payment, size: 20),
            label: Text(
              _isPaying ? 'Menyiapkan Midtrans...' : 'Bayar Sekarang via Midtrans',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 16),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              elevation: 2,
            ),
          ),
        ),

        const SizedBox(height: 14),

        // Tombol Ringkas Simulasi Dev
        Center(
          child: TextButton.icon(
            onPressed: _isSimulating ? null : _simulatePaymentSuccess,
            icon: _isSimulating
                ? const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.primary),
                  )
                : const Icon(Icons.code_rounded, size: 16, color: AppColors.textSecondary),
            label: Text(
              _isSimulating ? 'Memproses...' : 'Bayar (Dev)',
              style: AppTypography.labelMedium.copyWith(
                color: AppColors.textSecondary,
                fontWeight: FontWeight.w600,
              ),
            ),
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              backgroundColor: AppColors.surfaceVariant,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
                side: BorderSide(color: AppColors.outlineVariant.withValues(alpha: 0.5)),
              ),
            ),
          ),
        ),

        const Spacer(),

        // Info polling & tombol cek manual
        Text(
          'Halaman ini akan otomatis diperbarui setiap 5 detik.',
          style: AppTypography.bodySmall.copyWith(color: AppColors.textTertiary),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 6),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            TextButton.icon(
              onPressed: _checkStatus,
              icon: const Icon(Icons.refresh, size: 16),
              label: const Text('Periksa Status Sekarang'),
            ),
          ],
        ),
      ],
    );
  }

  // ─── STATE: DISETUJUI / SUKSES ────────────────────────────────────────────
  Widget _buildApproved() {
    return Column(
      children: [
        const Spacer(),
        Container(
          width: 90,
          height: 90,
          decoration: const BoxDecoration(
            color: AppColors.successContainer,
            shape: BoxShape.circle,
          ),
          child: const Icon(
            Icons.check_circle,
            color: AppColors.success,
            size: 56,
          ),
        ),
        const SizedBox(height: 20),
        Text(
          'Pembayaran Terkonfirmasi!',
          style: AppTypography.headlineMedium,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 8),
        Text(
          'Pendaftaran pelatihan Anda telah berhasil dan terverifikasi.',
          style: AppTypography.bodyMedium.copyWith(color: AppColors.textSecondary),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 24),

        if (_bookingData != null) _buildBookingInfoCard(),

        const Spacer(),

        AnimatedPrimaryButton(
          text: 'Lihat Tiket & Fitur Langganan',
          onPressed: () => context.pushReplacement(AppRouter.bookingSuccessPath(widget.bookingId)),
        ),
        const SizedBox(height: 12),
        TextButton(
          onPressed: () => context.go(AppRouter.home),
          child: const Text('Kembali ke Beranda'),
        ),
      ],
    );
  }

  // ─── STATE: DIBATALKAN ────────────────────────────────────────────────────
  Widget _buildCancelled() {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        const Spacer(),
        Container(
          width: 90,
          height: 90,
          decoration: BoxDecoration(
            color: AppColors.error.withValues(alpha: 0.12),
            shape: BoxShape.circle,
          ),
          child: const Icon(Icons.cancel, color: AppColors.error, size: 56),
        ),
        const SizedBox(height: 20),
        Text('Pendaftaran Dibatalkan', style: AppTypography.headlineMedium, textAlign: TextAlign.center),
        const SizedBox(height: 8),
        Text(
          'Pendaftaran atau pembayaran ini telah dibatalkan / kedaluwarsa.',
          style: AppTypography.bodyMedium.copyWith(color: AppColors.textSecondary),
          textAlign: TextAlign.center,
        ),
        const Spacer(),
        AnimatedPrimaryButton(
          text: 'Cari Kursus Lain',
          onPressed: () => context.go(AppRouter.home),
        ),
      ],
    );
  }

  // ─── INFO CARD ────────────────────────────────────────────────────────────
  Widget _buildBookingInfoCard() {
    final data = _bookingData!;
    final courseTitle = data['course']?['title'] ??
        data['schedule']?['course_title'] ??
        'Kursus';
    final lpkName = data['course']?['lpk']?['name'] ??
        data['schedule']?['lpk_name'] ??
        'LPK Mitra';
    final bookingCode = data['code'] ?? widget.bookingId;
    final isSubscription = data['service_type'] == 'subscription' ||
        data['include_subscription'] == true;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: AppShapes.borderRadiusMD,
        border: Border.all(color: AppColors.outline),
      ),
      child: Column(
        children: [
          _buildInfoRow('Kode Booking', bookingCode),
          _buildInfoRow('Kursus', courseTitle),
          _buildInfoRow('LPK', lpkName),
          _buildInfoRow(
            'Layanan',
            isSubscription ? 'Booking + Langganan Premium' : 'Booking Reguler',
          ),
        ],
      ),
    );
  }

  Widget _buildInfoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 100,
            child: Text(
              label,
              style: AppTypography.bodySmall.copyWith(color: AppColors.textSecondary),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(child: Text(value, style: AppTypography.labelMedium)),
        ],
      ),
    );
  }
}
