import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../services/notification_service.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_typography.dart';

/// Top floating in-app notification banner so subscribed users see new promos,
/// booking approvals, and newly uploaded course materials right away.
class TopNotificationOverlay extends StatelessWidget {
  final Widget child;
  const TopNotificationOverlay({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: NotificationService.instance,
      builder: (context, _) {
        final banner = NotificationService.instance.activeBanner;
        return Stack(
          children: [
            child,
            if (banner != null)
              Positioned(
                top: MediaQuery.of(context).padding.top + 8,
                left: 12,
                right: 12,
                child: Material(
                  color: Colors.transparent,
                  child: Dismissible(
                    key: ValueKey(banner.id),
                    direction: DismissDirection.up,
                    onDismissed: (_) =>
                        NotificationService.instance.dismissBanner(),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(16),
                      onTap: () {
                        final targetRoute = banner.route;
                        NotificationService.instance.markRead(banner.id);
                        NotificationService.instance.dismissBanner();
                        if (targetRoute != null && targetRoute.isNotEmpty) {
                          context.push(targetRoute);
                        }
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 12,
                        ),
                        decoration: BoxDecoration(
                          color: Theme.of(context).brightness == Brightness.dark
                              ? const Color(0xFF1E293B)
                              : Colors.white,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: _colorFor(banner.type).withValues(alpha: 0.35),
                            width: 1.2,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.14),
                              blurRadius: 18,
                              offset: const Offset(0, 6),
                            ),
                          ],
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 40,
                              height: 40,
                              decoration: BoxDecoration(
                                color: _colorFor(banner.type)
                                    .withValues(alpha: 0.14),
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                _iconFor(banner.type),
                                color: _colorFor(banner.type),
                                size: 20,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    banner.title,
                                    style: AppTypography.labelLarge.copyWith(
                                      fontWeight: FontWeight.w700,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    banner.body,
                                    style: AppTypography.bodySmall.copyWith(
                                      color: AppColors.textSecondaryFor(context),
                                    ),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              onPressed:
                                  NotificationService.instance.dismissBanner,
                              icon: const Icon(Icons.close_rounded, size: 18),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  Color _colorFor(String type) {
    switch (type) {
      case 'course':
        return AppColors.success;
      case 'promo':
        return AppColors.secondary;
      case 'booking':
      case 'payment':
        return AppColors.primary;
      default:
        return AppColors.info;
    }
  }

  IconData _iconFor(String type) {
    switch (type) {
      case 'course':
        return Icons.menu_book_rounded;
      case 'promo':
        return Icons.local_offer_rounded;
      case 'payment':
        return Icons.payment_rounded;
      case 'booking':
        return Icons.check_circle_rounded;
      default:
        return Icons.notifications_active_rounded;
    }
  }
}
