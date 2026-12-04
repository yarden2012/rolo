import 'dart:async';

import '../data/item_store.dart';
import '../models/item.dart';

/// An item that came due.
class Alert {
  const Alert({
    required this.item,
    required this.dueAt,
    required this.firedAt,
    required this.missed,
  });

  /// The item as it was when it came due.
  final Item item;
  final DateTime dueAt;
  final DateTime firedAt;

  /// The alert is late by more than the grace period (for example the PC
  /// was off), so it is shown quietly instead of ringing.
  final bool missed;

  /// Whether this alert keeps ringing until stopped.
  bool get rings => !missed && item.kind != ItemKind.reminder;
}

/// Shows alerts to the user. Each platform has its own.
abstract class AlertPresenter {
  Future<void> init();

  /// Shows [alert] now. On Android the system already showed scheduled
  /// alerts, so this does nothing there.
  Future<void> present(Alert alert);

  /// The set of items changed. Android hands the schedule to the system so
  /// alerts fire while the app is closed.
  Future<void> reschedule(List<Item> items, DateTime now);

  /// Stops a ringing alert for [itemId] and removes its notification.
  Future<void> dismiss(String itemId);

  /// A plain informational notification.
  Future<void> info(String title, String body);

  /// The user pressed a notification or one of its buttons.
  Stream<NotificationAction> get actions;

  void dispose();
}

/// A press on a notification: [action] is null for the notification itself,
/// or one of the [AlertActions] ids.
class NotificationAction {
  const NotificationAction(this.itemId, this.action);
  final String itemId;
  final String? action;
}

abstract final class AlertActions {
  static const snooze = 'snooze';
  static const stop = 'stop';
  static const done = 'done';
  static const addMinute = 'add-minute';
}

/// Watches the store and raises an [Alert] whenever an item comes due.
///
/// It wakes at the next due time but never sleeps longer than [maxSleep],
/// because timers do not count time while the computer is suspended and the
/// wall clock can jump.
class AlertEngine {
  AlertEngine({
    required this.store,
    required this.presenter,
    DateTime Function()? clock,
    this.maxSleep = const Duration(seconds: 15),
    this.missedAfter = const Duration(minutes: 10),
    this.rescheduleDelay = const Duration(milliseconds: 250),
  }) : clock = clock ?? DateTime.now;

  final ItemStore store;
  final AlertPresenter presenter;
  final DateTime Function() clock;
  final Duration maxSleep;
  final Duration missedAfter;
  final Duration rescheduleDelay;

  final StreamController<Alert> _alerts = StreamController<Alert>.broadcast();
  Timer? _checkTimer;
  Timer? _rescheduleTimer;
  bool _running = false;
  bool _checking = false;

  /// Every alert, as it happens.
  Stream<Alert> get alerts => _alerts.stream;

  void start() {
    if (_running) return;
    _running = true;
    store.addListener(_onStoreChanged);
    check();
    _queueReschedule();
  }

  void stop() {
    _running = false;
    store.removeListener(_onStoreChanged);
    _checkTimer?.cancel();
    _rescheduleTimer?.cancel();
  }

  void dispose() {
    stop();
    _alerts.close();
  }

  void _onStoreChanged() {
    if (!_running || _checking) return;
    // Something may now be due sooner than the current wake-up.
    _checkTimer?.cancel();
    _checkTimer = Timer(Duration.zero, check);
    _queueReschedule();
  }

  void _queueReschedule() {
    _rescheduleTimer?.cancel();
    _rescheduleTimer = Timer(rescheduleDelay, () {
      presenter.reschedule(store.items, clock());
    });
  }

  /// Raises alerts for everything due now and plans the next wake-up.
  void check() {
    if (!_running) return;
    _checkTimer?.cancel();
    final now = clock();
    final due = <Alert>[];
    for (final item in store.items) {
      final fire = item.nextFire(now);
      if (fire != null && !fire.isAfter(now)) {
        due.add(
          Alert(
            item: item,
            dueAt: fire,
            firedAt: now,
            missed: now.difference(fire) > missedAfter,
          ),
        );
      }
    }
    if (due.isNotEmpty) {
      _checking = true;
      try {
        for (final alert in due) {
          store.markFired(alert.item.id, now);
        }
      } finally {
        _checking = false;
      }
      for (final alert in due) {
        presenter.present(alert);
        _alerts.add(alert);
      }
      _queueReschedule();
    }

    var wait = maxSleep;
    final next = store.nextFireTime(now);
    if (next != null) {
      final until = next.difference(now);
      if (until < wait) wait = until.isNegative ? Duration.zero : until;
    }
    _checkTimer = Timer(wait + const Duration(milliseconds: 20), check);
  }
}
