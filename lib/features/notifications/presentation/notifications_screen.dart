// Copyright (c) 2026 Mostakim. All Rights Reserved.
// Proprietary and confidential.

import 'package:billmaster_pro/core/l10n/app_localizations.dart';
import 'package:billmaster_pro/features/dues/domain/due_classifier.dart';
import 'package:billmaster_pro/shared/providers/app_providers.dart';
import 'package:billmaster_pro/shared/themes/app_theme.dart';
import 'package:billmaster_pro/shared/widgets/common_widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

class NotificationsScreen extends ConsumerWidget {
  const NotificationsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = AppStrings.of(context);
    final session = ref.watch(sessionControllerProvider).valueOrNull;
    final notifsAsync = ref.watch(notificationsStreamProvider);
    if (session == null) return const SizedBox.shrink();

    return Scaffold(
      appBar: AppBar(
        title: Text(s.notifications),
        actions: [
          TextButton(
            style: TextButton.styleFrom(foregroundColor: AppColors.cyanSoft),
            onPressed: () async {
              await ref
                  .read(notificationServiceProvider)
                  .markAllAsRead(session.organization.id);
              if (context.mounted) {
                showAppSnackBar(context, 'All notifications marked read.');
              }
            },
            child: const Text('Mark All Read'),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        icon: const Icon(Icons.notifications_active_rounded),
        label: const Text('Remind Overdue'),
        onPressed: () async {
          final records = await ref.read(dueRecordsProvider.future);
          final overdue = records
              .where((r) => r.buckets.contains(DueBucket.overdue))
              .toList();
          if (overdue.isEmpty) {
            if (context.mounted) {
              showAppSnackBar(context, 'No overdue invoices to remind right now.');
            }
            return;
          }
          final service = ref.read(notificationServiceProvider);
          for (final rec in overdue) {
            await service.createDueReminder(
              organizationId: session.organization.id,
              userId: session.profile.id,
              customer: rec.customer,
              invoice: rec.invoice,
            );
          }
          if (context.mounted) {
            showAppSnackBar(
              context,
              'Sent ${overdue.length} overdue billing reminder(s).',
            );
          }
        },
      ),
      body: notifsAsync.when(
        loading: () => const SkeletonListLoader(),
        error: (e, _) => ErrorRetryView(
          error: e,
          onRetry: () => ref.invalidate(notificationsStreamProvider),
        ),
        data: (items) {
          if (items.isEmpty) {
            return const EmptyStateView(
              icon: Icons.notifications_none_rounded,
              title: 'No notifications yet',
              message:
                  'Due reminders, overdue alerts, and FCM push logs will appear here.',
            );
          }

          return ListView.separated(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 90),
            itemCount: items.length,
            separatorBuilder: (_, _) => const SizedBox(height: 10),
            itemBuilder: (ctx, i) {
              final n = items[i];
              final unread = n.status == 'unread';
              return Card(
                child: ListTile(
                  leading: CircleAvatar(
                    backgroundColor: (unread
                            ? AppColors.cyanAccent
                            : AppColors.slateText)
                        .withValues(alpha: 0.16),
                    child: Icon(
                      unread
                          ? Icons.mark_email_unread_outlined
                          : Icons.notifications_outlined,
                      color: unread ? AppColors.cyanAccent : AppColors.slateText,
                    ),
                  ),
                  title: Text(
                    n.title,
                    style: TextStyle(
                      fontWeight: unread ? FontWeight.w800 : FontWeight.w600,
                    ),
                  ),
                  subtitle: Text(
                    '${n.body}\n${DateFormat('dd MMM yyyy, hh:mm a').format(n.createdAt.toLocal())}',
                    style: const TextStyle(fontSize: 12),
                  ),
                  isThreeLine: true,
                  onTap: unread
                      ? () => ref
                          .read(notificationServiceProvider)
                          .markAsRead(n.id)
                      : null,
                ),
              );
            },
          );
        },
      ),
    );
  }
}
