import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_shapes.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/services/api_service.dart';
import '../../../../core/services/notification_service.dart';
import '../../../../core/widgets/molecules/empty_state.dart';

class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  final NotificationService _notifService = NotificationService.instance;
  bool _isRefreshing = false;

  @override
  void initState() {
    super.initState();
    _initAndSync();
  }

  Future<void> _initAndSync() async {
    await _notifService.ensureInitialized();
    await _refreshFromServer();
  }

  Future<void> _refreshFromServer() async {
    if (_isRefreshing) return;
    setState(() => _isRefreshing = true);
    try {
      await _notifService.syncFromServer(ApiService());
    } finally {
      if (mounted) setState(() => _isRefreshing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _notifService,
      builder: (context, _) {
        final unreadCount = _notifService.unreadCount;
        final items = _notifService.items;
        final prefs = _notifService.preferences;

        return DefaultTabController(
          length: 2,
          child: Scaffold(
            backgroundColor: AppColors.background,
            appBar: AppBar(
              title: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Notifikasi'),
                  if (unreadCount > 0)
                    Text(
                      '$unreadCount belum dibaca',
                      style: AppTypography.bodySmall.copyWith(
                        color: AppColors.primary,
                      ),
                    ),
                ],
              ),
              backgroundColor: Colors.transparent,
              elevation: 0,
              surfaceTintColor: Colors.transparent,
              actions: [
                if (unreadCount > 0)
                  TextButton(
                    onPressed: _notifService.markAllRead,
                    child: const Text('Baca Semua'),
                  ),
              ],
              bottom: const TabBar(
                labelColor: AppColors.primary,
                unselectedLabelColor: AppColors.textTertiary,
                indicatorColor: AppColors.primary,
                indicatorSize: TabBarIndicatorSize.label,
                tabs: [
                  Tab(text: 'Inbox'),
                  Tab(text: 'Pengaturan'),
                ],
              ),
            ),
            body: TabBarView(
              children: [
                _buildInbox(items),
                _buildSettings(prefs),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildInbox(List<AppNotificationItem> items) {
    if (items.isEmpty) {
      return RefreshIndicator(
        onRefresh: _refreshFromServer,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: const [
            SizedBox(height: 80),
            AppEmptyState(
              type: EmptyStateType.notification,
              title: 'Belum ada notifikasi',
              message:
                  'Info materi baru kursus langganan, status pendaftaran, dan promo terbaru akan muncul di sini.',
            ),
          ],
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: _refreshFromServer,
      color: AppColors.primary,
      child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.symmetric(vertical: 8),
        itemCount: items.length,
        itemBuilder: (context, i) => _buildNotifTile(items[i]),
      ),
    );
  }

  Widget _buildNotifTile(AppNotificationItem notif) {
    final timeStr = _formatTime(notif.createdAt);
    final iconColor = _colorForType(notif.type);
    return Dismissible(
      key: Key(notif.id),
      direction: DismissDirection.endToStart,
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 20),
        color: AppColors.error,
        child: const Icon(Icons.delete_outline, color: Colors.white),
      ),
      onDismissed: (_) => _notifService.removeNotification(notif.id),
      child: InkWell(
        onTap: () {
          _notifService.markRead(notif.id);
          final route = notif.route;
          if (route != null && route.isNotEmpty) {
            context.push(route);
          }
        },
        child: Container(
          color: notif.isRead
              ? null
              : AppColors.primaryContainer.withValues(alpha: 0.3),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: iconColor.withValues(alpha: 0.1),
                  shape: BoxShape.circle,
                ),
                child: Icon(_iconForType(notif.type), color: iconColor, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            notif.title,
                            style: AppTypography.labelLarge.copyWith(
                              fontWeight: notif.isRead
                                  ? FontWeight.w500
                                  : FontWeight.w700,
                            ),
                          ),
                        ),
                        if (!notif.isRead)
                          Container(
                            width: 8,
                            height: 8,
                            decoration: const BoxDecoration(
                              color: AppColors.primary,
                              shape: BoxShape.circle,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      notif.body,
                      style: AppTypography.bodySmall.copyWith(
                        color: AppColors.textSecondary,
                      ),
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      timeStr,
                      style: AppTypography.bodySmall.copyWith(
                        color: AppColors.textTertiary,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSettings(NotificationPreferences prefs) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          _buildSettingsCard(
            title: 'Transaksi',
            items: [
              _SettingToggle(
                icon: Icons.receipt_long_outlined,
                color: AppColors.primary,
                title: 'Status Booking',
                subtitle: 'Konfirmasi & perubahan status booking',
                value: prefs.booking,
                onChanged: (v) => _notifService.updatePreferences(
                  prefs.copyWith(booking: v),
                ),
              ),
              _SettingToggle(
                icon: Icons.payment,
                color: AppColors.success,
                title: 'Pembayaran',
                subtitle: 'Konfirmasi dan notifikasi pembayaran',
                value: prefs.payment,
                onChanged: (v) => _notifService.updatePreferences(
                  prefs.copyWith(payment: v),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _buildSettingsCard(
            title: 'Konten & Kursus Langganan',
            items: [
              _SettingToggle(
                icon: Icons.school_outlined,
                color: AppColors.categoryIT,
                title: 'Update Materi & Kursus',
                subtitle: 'Pemberitahuan materi baru di kursus berlangganan',
                value: prefs.courseUpdate,
                onChanged: (v) => _notifService.updatePreferences(
                  prefs.copyWith(courseUpdate: v),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _buildSettingsCard(
            title: 'Promosi & Sistem',
            items: [
              _SettingToggle(
                icon: Icons.local_offer_outlined,
                color: AppColors.secondary,
                title: 'Promo & Diskon',
                subtitle: 'Penawaran spesial dan promo terbaru',
                value: prefs.promo,
                onChanged: (v) => _notifService.updatePreferences(
                  prefs.copyWith(promo: v),
                ),
              ),
              _SettingToggle(
                icon: Icons.info_outline,
                color: AppColors.textTertiary,
                title: 'Sistem',
                subtitle: 'Pembaruan aplikasi dan keamanan',
                value: prefs.system,
                onChanged: (v) => _notifService.updatePreferences(
                  prefs.copyWith(system: v),
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppColors.infoContainer,
              borderRadius: AppShapes.borderRadiusMD,
            ),
            child: Row(
              children: [
                const Icon(Icons.info_outline, color: AppColors.info, size: 20),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Notifikasi materi baru & promo tampil otomatis sebagai banner di bagian atas saat aplikasi aktif.',
                    style: AppTypography.bodySmall.copyWith(
                      color: AppColors.info,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSettingsCard({
    required String title,
    required List<_SettingToggle> items,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
          width: 1.1,
        ),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF0F172A).withValues(alpha: 0.04),
            blurRadius: 12,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Text(
              title,
              style: AppTypography.labelLarge.copyWith(
                color:
                    isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          ...items.map(
            (item) => Column(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 38,
                        height: 38,
                        decoration: BoxDecoration(
                          color: item.color.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Icon(item.icon, color: item.color, size: 20),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              item.title,
                              style: AppTypography.labelLarge.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              item.subtitle,
                              style: AppTypography.bodySmall.copyWith(
                                color: AppColors.textSecondaryFor(context),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Switch(
                        value: item.value,
                        onChanged: item.onChanged,
                        // ignore: deprecated_member_use
                        activeColor: AppColors.primary,
                        activeTrackColor:
                            AppColors.primary.withValues(alpha: 0.25),
                      ),
                    ],
                  ),
                ),
                if (items.last != item)
                  Divider(
                    height: 1,
                    indent: 66,
                    color: isDark
                        ? const Color(0xFF334155)
                        : const Color(0xFFF1F5F9),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }

  IconData _iconForType(String type) {
    switch (type) {
      case 'booking':
        return Icons.check_circle_outline;
      case 'payment':
        return Icons.payment;
      case 'promo':
        return Icons.local_offer_outlined;
      case 'course':
        return Icons.menu_book_outlined;
      default:
        return Icons.notifications_outlined;
    }
  }

  Color _colorForType(String type) {
    switch (type) {
      case 'booking':
        return AppColors.success;
      case 'payment':
        return AppColors.primary;
      case 'promo':
        return AppColors.secondary;
      case 'course':
        return AppColors.categoryIT;
      default:
        return AppColors.info;
    }
  }

  String _formatTime(DateTime time) {
    final diff = DateTime.now().difference(time);
    if (diff.inMinutes < 1) return 'Baru saja';
    if (diff.inMinutes < 60) return '${diff.inMinutes} menit lalu';
    if (diff.inHours < 24) return '${diff.inHours} jam lalu';
    if (diff.inDays == 1) return 'Kemarin';
    return '${diff.inDays} hari lalu';
  }
}

class _SettingToggle {
  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  const _SettingToggle({
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });
}
