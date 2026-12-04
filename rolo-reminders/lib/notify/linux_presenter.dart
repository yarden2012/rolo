import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../models/item.dart';
import '../util/ids.dart';
import 'alert_text.dart';
import 'engine.dart';
import 'sound.dart';

/// Desktop notifications and sounds on Linux. Rolo stays running in the
/// background there, so alerts are raised by the app itself.
class LinuxAlertPresenter implements AlertPresenter {
  LinuxAlertPresenter({required this.sound, required this.use24h});

  final AlertSound sound;
  final bool Function() use24h;

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  final StreamController<NotificationAction> _actions =
      StreamController<NotificationAction>.broadcast();
  bool _ready = false;
  int _infoCounter = 0;

  static final LinuxNotificationIcon _icon = AssetsLinuxIcon(
    'assets/icon/rolo.png',
  );

  @override
  Stream<NotificationAction> get actions => _actions.stream;

  @override
  Future<void> init() async {
    try {
      _ready =
          await _plugin.initialize(
            settings: InitializationSettings(
              linux: LinuxInitializationSettings(
                defaultActionName: 'Open',
                defaultIcon: _icon,
              ),
            ),
            onDidReceiveNotificationResponse: _onResponse,
          ) ??
          false;
    } on Object catch (error) {
      debugPrint('Notifications are not available: $error');
    }
  }

  void _onResponse(NotificationResponse response) {
    final itemId = response.payload;
    if (itemId == null || itemId.isEmpty) return;
    final action = response.actionId;
    _actions.add(
      NotificationAction(
        itemId,
        action == null || action.isEmpty ? null : action,
      ),
    );
  }

  static int _notificationId(String itemId) => stableHash(itemId) & 0x7fffffff;

  @override
  Future<void> present(Alert alert) async {
    final item = alert.item;
    final now = DateTime.now();
    final text = alertText(
      item,
      dueAt: alert.dueAt,
      now: now,
      use24h: use24h(),
      missed: alert.missed,
    );

    if (!alert.missed) {
      switch (item.kind) {
        case ItemKind.alarm:
          unawaited(sound.ring(item.id, 'sounds/alarm.wav'));
        case ItemKind.timer:
          unawaited(sound.ring(item.id, 'sounds/timer.wav'));
        case ItemKind.reminder:
          unawaited(sound.chime('sounds/chime.wav'));
      }
    }

    final actions = alert.missed
        ? const <LinuxNotificationAction>[]
        : switch (item.kind) {
            ItemKind.reminder => const [
              LinuxNotificationAction(
                key: AlertActions.snooze,
                label: 'Snooze',
              ),
              LinuxNotificationAction(key: AlertActions.done, label: 'Done'),
            ],
            ItemKind.alarm => const [
              LinuxNotificationAction(
                key: AlertActions.snooze,
                label: 'Snooze',
              ),
              LinuxNotificationAction(key: AlertActions.stop, label: 'Stop'),
            ],
            ItemKind.timer => const [
              LinuxNotificationAction(
                key: AlertActions.addMinute,
                label: '+1 min',
              ),
              LinuxNotificationAction(key: AlertActions.stop, label: 'Stop'),
            ],
          };

    if (!_ready) return;
    try {
      await _plugin.show(
        id: _notificationId(item.id),
        title: text.title,
        body: text.body,
        payload: item.id,
        notificationDetails: NotificationDetails(
          linux: LinuxNotificationDetails(
            icon: _icon,
            urgency: alert.rings
                ? LinuxNotificationUrgency.critical
                : LinuxNotificationUrgency.normal,
            // Rolo plays its own sounds.
            suppressSound: true,
            resident: !alert.missed,
            timeout: alert.rings
                ? const LinuxNotificationTimeout.expiresNever()
                : const LinuxNotificationTimeout.systemDefault(),
            actions: actions,
          ),
        ),
      );
    } on Object catch (error) {
      debugPrint('Could not show a notification: $error');
    }
  }

  @override
  Future<void> dismiss(String itemId) async {
    await sound.stop(itemId);
    if (!_ready) return;
    try {
      await _plugin.cancel(id: _notificationId(itemId));
    } on Object {
      // Already gone.
    }
  }

  @override
  Future<void> info(String title, String body) async {
    if (!_ready) return;
    try {
      await _plugin.show(
        // Ids from the top of the range, away from item ids' typical spread.
        id: 0x7ffff000 + (_infoCounter++ % 0xfff),
        title: title,
        body: body,
        notificationDetails: NotificationDetails(
          linux: LinuxNotificationDetails(
            icon: _icon,
            urgency: LinuxNotificationUrgency.low,
            transient: true,
          ),
        ),
      );
    } on Object catch (error) {
      debugPrint('Could not show a notification: $error');
    }
  }

  @override
  Future<void> reschedule(List<Item> items, DateTime now) async {
    // Nothing to hand over: the app raises alerts itself while it runs.
  }

  @override
  void dispose() {
    _actions.close();
    sound.dispose();
  }
}
