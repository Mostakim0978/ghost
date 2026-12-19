// Copyright (c) 2026 Mostakim. All Rights Reserved.
// Proprietary and confidential.

import 'dart:convert';

import 'package:billmaster_pro/core/database/app_database.dart';
import 'package:billmaster_pro/core/utils/billing_clock.dart';
import 'package:billmaster_pro/core/utils/id_generator.dart';
import 'package:billmaster_pro/core/utils/money.dart';
import 'package:drift/drift.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

class NotificationService {
  NotificationService(this.db, {BillingClock? clock})
      : clock = clock ?? BillingClock();

  final AppDatabase db;
  final BillingClock clock;
  final FlutterLocalNotificationsPlugin _localPlugin =
      FlutterLocalNotificationsPlugin();
  bool _initialized = false;

  Future<void> initialize() async {
    if (_initialized) return;
    try {
      const androidSettings =
          AndroidInitializationSettings('@mipmap/ic_launcher');
      const darwinSettings = DarwinInitializationSettings();
      const initSettings = InitializationSettings(
        android: androidSettings,
        iOS: darwinSettings,
      );
      await _localPlugin.initialize(initSettings);
      _initialized = true;
    } catch (_) {
      // Safe fallback in headless/test environments without native notification channel
    }
  }

  /// Registers current device & optional FCM token into local `devices` table.
  Future<void> registerDeviceToken({
    required String organizationId,
    required String userId,
    required String deviceFingerprint,
    required String deviceName,
    required String platform,
  }) async {
    String? fcmToken;
    try {
      fcmToken = await FirebaseMessaging.instance.getToken();
    } catch (_) {
      // Firebase may not be initialized in offline/local-only deployments
    }

    final existing = await (db.select(db.devices)
          ..where((t) =>
              t.userId.equals(userId) &
              t.deviceFingerprint.equals(deviceFingerprint)))
        .getSingleOrNull();

    if (existing == null) {
      await db.into(db.devices).insert(
            DevicesCompanion.insert(
              id: IdGenerator.uuid(),
              organizationId: organizationId,
              userId: userId,
              deviceFingerprint: deviceFingerprint,
              deviceName: deviceName,
              platform: platform,
              fcmToken: Value(fcmToken),
              lastSeenAt: Value(clock.nowUtc()),
            ),
          );
    } else {
      await (db.update(db.devices)..where((t) => t.id.equals(existing.id))).write(
        DevicesCompanion(
          fcmToken: Value(fcmToken ?? existing.fcmToken),
          lastSeenAt: Value(clock.nowUtc()),
          updatedAt: Value(clock.nowUtc()),
        ),
      );
    }
  }

  Future<Notification> createDueReminder({
    required String organizationId,
    required String? userId,
    required Customer customer,
    required Invoice invoice,
    String channel = 'in_app',
  }) async {
    final id = IdGenerator.uuid();
    final title = 'Bill Due Reminder — ${customer.fullName}';
    final body =
        'Invoice ${invoice.invoiceNumber} has remaining due ${invoice.remainingPaisa.formatBdt()} (Due: ${clock.toBillingDate(invoice.dueDate).isoDate}).';

    await db.into(db.notifications).insert(
          NotificationsCompanion.insert(
            id: id,
            organizationId: organizationId,
            userId: Value(userId),
            customerId: Value(customer.id),
            invoiceId: Value(invoice.id),
            channel: Value(channel),
            title: title,
            body: body,
            payloadJson: Value(jsonEncode({
              'customer_id': customer.id,
              'customer_phone': customer.phone,
              'invoice_id': invoice.id,
              'remaining_paisa': invoice.remainingPaisa,
            })),
            status: const Value('unread'),
            sentAt: Value(clock.nowUtc()),
          ),
        );

    await showInstantLocalNotification(title: title, body: body);

    return (db.select(db.notifications)..where((t) => t.id.equals(id)))
        .getSingle();
  }

  Future<void> showInstantLocalNotification({
    required String title,
    required String body,
  }) async {
    if (!_initialized) return;
    try {
      const details = NotificationDetails(
        android: AndroidNotificationDetails(
          'ghost_reminders',
          'Ghost Billing Reminders',
          channelDescription: 'Ghost due bill reminders and payment alerts',
          importance: Importance.high,
          priority: Priority.high,
        ),
        iOS: DarwinNotificationDetails(),
      );
      await _localPlugin.show(
        DateTime.now().millisecondsSinceEpoch.remainder(100000),
        title,
        body,
        details,
      );
    } catch (_) {
      // Ignore in test/unsupported environments
    }
  }

  Future<void> markAsRead(String notificationId) async {
    await (db.update(db.notifications)..where((t) => t.id.equals(notificationId)))
        .write(
      NotificationsCompanion(
        status: const Value('read'),
        readAt: Value(clock.nowUtc()),
      ),
    );
  }

  Future<void> markAllAsRead(String organizationId) async {
    await (db.update(db.notifications)
          ..where((t) =>
              t.organizationId.equals(organizationId) &
              t.status.equals('unread')))
        .write(
      NotificationsCompanion(
        status: const Value('read'),
        readAt: Value(clock.nowUtc()),
      ),
    );
  }
}
