import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';

import 'app_info.dart';
import 'data/item_store.dart';
import 'data/json_file.dart';
import 'data/settings.dart';
import 'desktop/background.dart';
import 'desktop/desktop_bridge.dart';
import 'desktop/global_shortcuts.dart';
import 'launch_options.dart';
import 'models/item.dart';
import 'notify/android_presenter.dart';
import 'notify/engine.dart';
import 'notify/linux_presenter.dart';
import 'notify/sound.dart';
import 'parsing/quick_parse.dart';
import 'remote/client.dart';
import 'remote/devices.dart';
import 'remote/server.dart';
import 'util/format.dart';

/// A request from the app's logic to its UI.
sealed class UiRequest {
  const UiRequest();
}

/// Open the quick-timer box.
class QuickTimerRequest extends UiRequest {
  const QuickTimerRequest();
}

/// Show the page for this kind of item.
class ShowItemRequest extends UiRequest {
  const ShowItemRequest(this.kind);
  final ItemKind kind;
}

/// Open the reminder composer with this text.
class ComposeReminderRequest extends UiRequest {
  const ComposeReminderRequest(this.text);
  final String text;
}

/// Everything the app runs on, wired together. One per process.
class Rolo extends ChangeNotifier {
  Rolo._({
    required this.settings,
    required this.store,
    required this.devices,
    required this.presenter,
    required this.engine,
    required this.client,
    required this.desktop,
    this.server,
    this.shortcuts,
  });

  final AppSettings settings;
  final ItemStore store;
  final DeviceRegistry devices;
  final AlertPresenter presenter;
  final AlertEngine engine;
  final RemoteClient client;
  final DesktopBridge desktop;

  /// Linux only: lets paired phones control this PC.
  final RemoteServer? server;

  /// Linux only: the quick-timer keyboard shortcut.
  final GlobalShortcutService? shortcuts;

  final StreamController<UiRequest> _requests =
      StreamController<UiRequest>.broadcast();
  final List<Alert> _ringing = [];
  final Map<String, Timer> _ringLimits = {};
  bool _popupMode = false;
  bool _hiddenBeforeAlert = false;
  bool _toldAboutBackground = false;

  /// Requests for the UI, such as opening the quick timer.
  Stream<UiRequest> get requests => _requests.stream;

  /// Alarms and timers ringing now, oldest first.
  List<Alert> get ringing => List.unmodifiable(_ringing);

  /// The window is the small quick-timer box (Linux).
  bool get popupMode => _popupMode;

  bool get isDesktop => Platform.isLinux;

  /// Uses the 24-hour clock: the setting, or else the system's choice.
  bool use24h([BuildContext? context]) =>
      settings.use24HourClock ??
      (context != null &&
          MediaQuery.maybeAlwaysUse24HourFormatOf(context) == true);

  /// Builds everything and loads saved data.
  static Future<Rolo> create() async {
    final dir = await getApplicationSupportDirectory();
    JsonFile file(String name) =>
        JsonFile(File('${dir.path}${Platform.pathSeparator}$name'));

    final settings = AppSettings(file: file('settings.json'));
    final store = ItemStore(file: file('items.json'));
    final devices = DeviceRegistry(
      file: file('devices.json'),
      defaultName: Platform.isLinux ? _hostName() : 'My phone',
    );
    await Future.wait([settings.load(), store.load(), devices.load()]);

    bool use24h() => settings.use24HourClock ?? _system24h();
    final AlertPresenter presenter;
    if (Platform.isAndroid) {
      final android = AndroidAlertPresenter(
        use24h: use24h,
        snoozeMinutes: () => settings.snoozeMinutes,
      );
      android.beforeReschedule = () => PendingActions.applyTo(store);
      presenter = android;
    } else {
      presenter = LinuxAlertPresenter(sound: AlertSound(), use24h: use24h);
    }
    await presenter.init();
    if (Platform.isAndroid) await PendingActions.applyTo(store);

    late final Rolo rolo;
    final shortcuts = Platform.isLinux
        ? GlobalShortcutService(
            onActivated: (token) => rolo.openQuickTimer(activationToken: token),
          )
        : null;
    rolo = Rolo._(
      settings: settings,
      store: store,
      devices: devices,
      presenter: presenter,
      engine: AlertEngine(store: store, presenter: presenter),
      client: RemoteClient(devices: devices),
      desktop: DesktopBridge(),
      server: Platform.isLinux
          ? RemoteServer(
              store: store,
              devices: devices,
              version: AppInfo.version,
              use24h: use24h,
            )
          : null,
      shortcuts: shortcuts,
    );
    return rolo;
  }

  static String _hostName() {
    try {
      final name = Platform.localHostname.trim();
      if (name.isNotEmpty && name != 'localhost') return name;
    } on Object {
      // Fall through.
    }
    return 'My computer';
  }

  static bool _system24h() =>
      WidgetsBinding.instance.platformDispatcher.alwaysUse24HourFormat;

  /// Starts alerts, the phone server and the shortcut, and acts on the
  /// command line this process was started with.
  Future<void> start(LaunchOptions launch) async {
    engine.alerts.listen(_onAlert);
    presenter.actions.listen(_onNotificationAction);
    engine.start();

    if (presenter case AndroidAlertPresenter(:final launchAction?)) {
      unawaited(
        Future<void>.microtask(() => _onNotificationAction(launchAction)),
      );
    }

    if (Platform.isLinux) {
      await desktop.init();
      desktop.commandLines.listen(
        (args) => handleLaunch(LaunchOptions.parse(args)),
      );
      desktop.windowClosed.listen((_) => _onWindowClosed());
      await desktop.setHideOnClose(settings.keepRunningInBackground);
      _lastKeepRunning = settings.keepRunningInBackground;
      _lastPhoneControl = settings.phoneControl;
      _lastShortcut = settings.quickTimerShortcut;
      settings.addListener(_onSettingsChanged);

      final server = this.server!;
      server
        ..onChange = _onRemoteChange
        ..onPaired = ((phone) => presenter.info(
          'Phone paired',
          '${phone.name} can now set timers, alarms and reminders here.',
        ))
        ..onStop = stopRinging;
      if (settings.phoneControl) unawaited(server.start());
      if (settings.quickTimerShortcut) unawaited(shortcuts!.start());
      if (settings.keepRunningInBackground && LinuxBackground.inFlatpak) {
        unawaited(LinuxBackground.request(autostart: settings.startAtLogin));
      }
    }
    await handleLaunch(launch, initial: true);
  }

  bool _lastKeepRunning = true;
  bool _lastPhoneControl = true;
  bool _lastShortcut = true;

  void _onSettingsChanged() {
    final keep = settings.keepRunningInBackground;
    if (keep != _lastKeepRunning) {
      _lastKeepRunning = keep;
      unawaited(desktop.setHideOnClose(keep));
    }
    final phone = settings.phoneControl;
    if (phone != _lastPhoneControl) {
      _lastPhoneControl = phone;
      unawaited(phone ? server?.start() : server?.stop());
    }
    final shortcut = settings.quickTimerShortcut;
    if (shortcut != _lastShortcut) {
      _lastShortcut = shortcut;
      unawaited(shortcut ? shortcuts?.start() : shortcuts?.stop());
    }
  }

  /// Turns start-at-login on or off. Returns the resulting state.
  Future<bool> setStartAtLogin(bool enabled) async {
    final result = await LinuxBackground.request(autostart: enabled);
    settings.startAtLogin = result;
    return result;
  }

  /// Acts on a command line, from this launch or a later one.
  Future<void> handleLaunch(
    LaunchOptions launch, {
    bool initial = false,
  }) async {
    if (launch.quit) {
      await quit();
      return;
    }
    if (launch.timer != null) {
      final timer = store.startTimer(
        launch.timer!,
        title: launch.timerLabel ?? '',
      );
      settings.rememberTimer(launch.timer!);
      await presenter.info(
        'Timer started',
        '${itemLabel(timer, use24h: use24h())} · ends at '
            '${formatTime(timer.endsAt!, use24h: use24h())}',
      );
    }
    if (launch.remind != null) {
      final parsed = parseReminder(launch.remind!, DateTime.now());
      if (parsed.when != null) {
        final r = store.addReminder(
          title: parsed.title,
          due: parsed.when!,
          repeat: parsed.repeat,
        );
        await presenter.info(
          'Reminder added',
          '${r.title.isEmpty ? 'Reminder' : r.title} · '
              '${formatWhen(r.due, DateTime.now(), use24h: use24h())}',
        );
      } else {
        await showWindow();
        _requests.add(ComposeReminderRequest(launch.remind!));
      }
    }
    if (launch.quickTimer) {
      await openQuickTimer();
    } else if (launch.showWindow) {
      await showWindow();
    } else if (initial && Platform.isLinux && launch.background) {
      // Started hidden, for example at login.
    }
  }

  // -------------------------------------------------------------------------
  // Window (Linux)

  Future<void> showWindow({String? activationToken}) async {
    if (_popupMode) await _leavePopup();
    await desktop.show(activationToken: activationToken);
  }

  /// Opens the quick-timer box: a small window of its own when Rolo is in
  /// the background, or a dialog over the window when it is open.
  Future<void> openQuickTimer({String? activationToken}) async {
    if (!Platform.isLinux) {
      _requests.add(const QuickTimerRequest());
      return;
    }
    final visible = await desktop.isVisible();
    if (visible && !_popupMode) {
      await desktop.show(activationToken: activationToken);
      _requests.add(const QuickTimerRequest());
      return;
    }
    if (!_popupMode) {
      _popupMode = true;
      notifyListeners();
      await desktop.setPopup(true, title: 'Quick timer');
    }
    await desktop.show(activationToken: activationToken);
  }

  /// Closes the quick-timer box window.
  Future<void> closeQuickTimer() async {
    if (!_popupMode) return;
    await desktop.hide();
    await _leavePopup();
  }

  Future<void> _leavePopup() async {
    _popupMode = false;
    notifyListeners();
    await desktop.setPopup(false);
  }

  void _onWindowClosed() {
    if (_popupMode) {
      unawaited(_leavePopup());
      return;
    }
    if (!_toldAboutBackground) {
      _toldAboutBackground = true;
      unawaited(
        presenter.info(
          'Still running in the background',
          'Reminders, timers and alarms will still go off. To stop the app, '
              'use Quit in the menu.',
        ),
      );
    }
  }

  Future<void> quit() async {
    await Future.wait([store.flush(), settings.flush(), devices.flush()]);
    await server?.stop();
    await shortcuts?.stop();
    await desktop.quit();
  }

  // -------------------------------------------------------------------------
  // Alerts

  Future<void> _onAlert(Alert alert) async {
    if (!alert.rings) return;
    _ringing.removeWhere((a) => a.item.id == alert.item.id);
    _ringing.add(alert);
    _ringLimits[alert.item.id]?.cancel();
    _ringLimits[alert.item.id] = Timer(
      const Duration(minutes: 5),
      () => stopRinging(alert.item.id),
    );
    notifyListeners();
    if (Platform.isLinux) {
      final visible = await desktop.isVisible();
      if (_ringing.length == 1) _hiddenBeforeAlert = !visible || _popupMode;
      if (_popupMode) await _leavePopup();
      await desktop.show();
    }
  }

  /// Stops a ringing alarm or timer.
  Future<void> stopRinging(String itemId) async {
    _ringLimits.remove(itemId)?.cancel();
    final was = _ringing.length;
    _ringing.removeWhere((a) => a.item.id == itemId);
    await presenter.dismiss(itemId);
    if (_ringing.length != was) {
      notifyListeners();
      if (_ringing.isEmpty && _hiddenBeforeAlert && Platform.isLinux) {
        _hiddenBeforeAlert = false;
        await desktop.hide();
      }
    }
  }

  /// Rings again in the snooze time (alarms and reminders).
  Future<void> snooze(String itemId) async {
    store.snooze(itemId, Duration(minutes: settings.snoozeMinutes));
    await stopRinging(itemId);
  }

  /// One more minute on a timer.
  Future<void> addMinute(String itemId) async {
    store.extendTimer(itemId, const Duration(minutes: 1));
    await stopRinging(itemId);
  }

  Future<void> _onNotificationAction(NotificationAction action) async {
    final item = store.byId(action.itemId);
    switch (action.action) {
      case AlertActions.snooze:
        await snooze(action.itemId);
      case AlertActions.addMinute:
        await addMinute(action.itemId);
      case AlertActions.stop || AlertActions.done:
        await stopRinging(action.itemId);
      default:
        // The notification itself was pressed.
        if (item == null) {
          await showWindow();
          return;
        }
        if (Platform.isLinux) {
          await stopRinging(action.itemId);
          await showWindow();
        } else if (item.kind != ItemKind.reminder) {
          // Opened from a ringing alarm or timer: offer Stop and Snooze.
          final last = switch (item) {
            Alarm(:final lastFiredAt) => lastFiredAt,
            TimerItem(:final finishedAt) => finishedAt,
            _ => null,
          };
          if (last != null &&
              DateTime.now().difference(last) < const Duration(minutes: 5) &&
              !_ringing.any((a) => a.item.id == item.id)) {
            _ringing.add(
              Alert(item: item, dueAt: last, firedAt: last, missed: false),
            );
            notifyListeners();
          }
        }
        _requests.add(ShowItemRequest(item.kind));
    }
  }

  void _onRemoteChange(RemoteChange change) {
    if (!settings.announceRemoteChanges) return;
    final text = change.description;
    unawaited(
      presenter.info(
        'From ${change.phoneName}',
        text.isEmpty ? text : text[0].toUpperCase() + text.substring(1),
      ),
    );
  }

  @override
  void dispose() {
    engine.dispose();
    presenter.dispose();
    server?.dispose();
    shortcuts?.dispose();
    for (final t in _ringLimits.values) {
      t.cancel();
    }
    _requests.close();
    super.dispose();
  }
}
