import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../desktop/global_shortcuts.dart';
import '../models/item.dart';
import '../notify/android_presenter.dart';
import '../services.dart';
import 'alarms_page.dart';
import 'common.dart';
import 'devices_page.dart';
import 'quick_timer.dart';
import 'reminders_page.dart';
import 'settings_page.dart';
import 'timers_page.dart';

/// The main window: Reminders, Timers, Alarms, and Phones (on a PC) or
/// Computers (on a phone).
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _Destination {
  const _Destination(this.label, this.icon, this.selectedIcon);

  final String label;
  final IconData icon;
  final IconData selectedIcon;
}

class _HomeScreenState extends State<HomeScreen> {
  static const _reminders = 0;
  static const _timers = 1;
  static const _alarms = 2;

  final ValueNotifier<String?> _compose = ValueNotifier<String?>(null);
  StreamSubscription<UiRequest>? _requests;
  int _tab = _reminders;
  bool _quickTimerOpen = false;

  late Rolo _rolo;

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onKey);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _rolo = context.rolo;
    if (_requests == null) {
      _requests = _rolo.requests.listen(_onRequest);
      WidgetsBinding.instance.addPostFrameCallback((_) => _firstRun(_rolo));
    }
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    _requests?.cancel();
    _compose.dispose();
    super.dispose();
  }

  /// Keyboard shortcuts, wherever the focus is: Ctrl+1 to Ctrl+4 switch
  /// pages, Ctrl+T starts a timer, Ctrl+N a reminder, Ctrl+, opens settings,
  /// and on a PC Ctrl+W hides the window and Ctrl+Q quits.
  bool _onKey(KeyEvent event) {
    if (event is! KeyDownEvent || !mounted) return false;
    final keyboard = HardwareKeyboard.instance;
    if (!keyboard.isControlPressed ||
        keyboard.isAltPressed ||
        keyboard.isMetaPressed ||
        keyboard.isShiftPressed) {
      return false;
    }
    final rolo = _rolo;
    if (rolo.popupMode || rolo.ringing.isNotEmpty) return false;
    final key = event.logicalKey;
    final digit = _digits.indexOf(key);
    if (digit >= 0) {
      _backToTop();
      _select(digit);
    } else if (key == LogicalKeyboardKey.keyT) {
      unawaited(_openQuickTimer());
    } else if (key == LogicalKeyboardKey.keyN) {
      _newReminder();
    } else if (key == LogicalKeyboardKey.comma) {
      _openSettings();
    } else if (rolo.isDesktop && key == LogicalKeyboardKey.keyQ) {
      unawaited(rolo.quit());
    } else if (rolo.isDesktop && key == LogicalKeyboardKey.keyW) {
      if (rolo.settings.keepRunningInBackground) unawaited(rolo.desktop.hide());
    } else {
      return false;
    }
    return true;
  }

  /// On a phone, asks once for the notification and alarm permissions.
  Future<void> _firstRun(Rolo rolo) async {
    final presenter = rolo.presenter;
    if (presenter is! AndroidAlertPresenter) return;
    if (rolo.settings.askedForPermissions) return;
    rolo.settings.askedForPermissions = true;
    await presenter.requestPermissions();
  }

  List<_Destination> _destinations(bool desktop) => [
    const _Destination(
      'Reminders',
      Icons.notifications_none,
      Icons.notifications,
    ),
    const _Destination('Timers', Icons.timer_outlined, Icons.timer),
    const _Destination('Alarms', Icons.alarm_outlined, Icons.alarm),
    desktop
        ? const _Destination(
            'Phones',
            Icons.smartphone_outlined,
            Icons.smartphone,
          )
        : const _Destination(
            'Computers',
            Icons.computer_outlined,
            Icons.computer,
          ),
  ];

  void _onRequest(UiRequest request) {
    if (!mounted) return;
    switch (request) {
      case QuickTimerRequest():
        unawaited(_openQuickTimer());
      case ShowItemRequest(:final kind):
        _backToTop();
        _select(switch (kind) {
          ItemKind.reminder => _reminders,
          ItemKind.timer => _timers,
          ItemKind.alarm => _alarms,
        });
      case ComposeReminderRequest(:final text):
        _backToTop();
        _select(_reminders);
        _compose.value = text;
    }
  }

  void _backToTop() {
    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  void _select(int tab) {
    if (tab != _tab) setState(() => _tab = tab);
  }

  Future<void> _openQuickTimer() async {
    if (_quickTimerOpen) return;
    _quickTimerOpen = true;
    try {
      await showQuickTimerDialog(context);
    } finally {
      _quickTimerOpen = false;
    }
  }

  void _newReminder() {
    _backToTop();
    _select(_reminders);
    // An empty string focuses the box without changing what is in it.
    _compose.value = '';
  }

  void _openSettings() {
    _backToTop();
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => const SettingsPage()));
  }

  @override
  Widget build(BuildContext context) {
    final rolo = context.rolo;
    final desktop = rolo.isDesktop;
    final destinations = _destinations(desktop);
    final wide = MediaQuery.sizeOf(context).width >= 720;

    final pages = [
      RemindersPage(compose: _compose),
      const TimersPage(),
      const AlarmsPage(),
      const DevicesPage(),
    ];
    final body = IndexedStack(
      index: _tab,
      children: [
        for (var i = 0; i < pages.length; i++)
          TickerMode(enabled: i == _tab, child: pages[i]),
      ],
    );

    final fab = switch (_tab) {
      _timers => FloatingActionButton.extended(
        heroTag: 'fab-timer',
        onPressed: _openQuickTimer,
        icon: const Icon(Icons.more_time),
        label: const Text('Timer'),
      ),
      _alarms => FloatingActionButton.extended(
        heroTag: 'fab-alarm',
        onPressed: () => AlarmsPage.add(context),
        icon: const Icon(Icons.alarm_add),
        label: const Text('Alarm'),
      ),
      _ => null,
    };

    final scaffold = Scaffold(
      appBar: AppBar(
        title: Text(
          wide
              ? 'Rolo · ${destinations[_tab].label}'
              : destinations[_tab].label,
        ),
        actions: [
          if (desktop) _QuickTimerButton(onPressed: _openQuickTimer),
          IconButton(
            tooltip: 'Settings',
            onPressed: _openSettings,
            icon: const Icon(Icons.settings_outlined),
          ),
          if (desktop)
            PopupMenuButton<String>(
              tooltip: 'More',
              onSelected: (value) {
                switch (value) {
                  case 'hide':
                    rolo.desktop.hide();
                  case 'quit':
                    rolo.quit();
                }
              },
              itemBuilder: (_) => [
                if (rolo.settings.keepRunningInBackground)
                  const PopupMenuItem(
                    value: 'hide',
                    child: ListTile(
                      leading: Icon(Icons.visibility_off_outlined),
                      title: Text('Hide window'),
                      trailing: Text('Ctrl+W'),
                    ),
                  ),
                const PopupMenuItem(
                  value: 'quit',
                  child: ListTile(
                    leading: Icon(Icons.power_settings_new),
                    title: Text('Quit Rolo'),
                    subtitle: Text('Reminders stop until you open it again'),
                    trailing: Text('Ctrl+Q'),
                  ),
                ),
              ],
            ),
          const SizedBox(width: 4),
        ],
      ),
      body: wide
          ? Row(
              children: [
                ListenableBuilder(
                  listenable: rolo.store,
                  builder: (context, _) => NavigationRail(
                    selectedIndex: _tab,
                    onDestinationSelected: _select,
                    labelType: NavigationRailLabelType.all,
                    groupAlignment: -0.9,
                    destinations: [
                      for (final (i, d) in destinations.indexed)
                        NavigationRailDestination(
                          icon: _badged(rolo, i, Icon(d.icon)),
                          selectedIcon: _badged(rolo, i, Icon(d.selectedIcon)),
                          label: Text(d.label),
                        ),
                    ],
                  ),
                ),
                const VerticalDivider(width: 1, thickness: 1),
                Expanded(child: body),
              ],
            )
          : body,
      bottomNavigationBar: wide
          ? null
          : ListenableBuilder(
              listenable: rolo.store,
              builder: (context, _) => NavigationBar(
                selectedIndex: _tab,
                onDestinationSelected: _select,
                destinations: [
                  for (final (i, d) in destinations.indexed)
                    NavigationDestination(
                      icon: _badged(rolo, i, Icon(d.icon)),
                      selectedIcon: _badged(rolo, i, Icon(d.selectedIcon)),
                      label: d.label,
                    ),
                ],
              ),
            ),
      floatingActionButton: fab,
    );

    return scaffold;
  }

  static const _digits = [
    LogicalKeyboardKey.digit1,
    LogicalKeyboardKey.digit2,
    LogicalKeyboardKey.digit3,
    LogicalKeyboardKey.digit4,
  ];

  /// The Timers icon shows how many timers are running.
  Widget _badged(Rolo rolo, int tab, Widget icon) {
    if (tab != _timers) return icon;
    final running = rolo.store.timers.where((t) => t.isRunning).length;
    return Badge.count(
      count: running,
      isLabelVisible: running > 0,
      child: icon,
    );
  }
}

class _QuickTimerButton extends StatelessWidget {
  const _QuickTimerButton({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final shortcuts = context.rolo.shortcuts;
    if (shortcuts == null) {
      return IconButton(
        tooltip: 'Quick timer (Ctrl+T)',
        onPressed: onPressed,
        icon: const Icon(Icons.more_time),
      );
    }
    return ListenableBuilder(
      listenable: shortcuts,
      builder: (context, _) {
        final keys = shortcuts.status == ShortcutStatus.active
            ? shortcuts.trigger ?? GlobalShortcutService.defaultTriggerLabel
            : null;
        return IconButton(
          tooltip: keys == null
              ? 'Quick timer (Ctrl+T)'
              : 'Quick timer (Ctrl+T, or $keys anywhere)',
          onPressed: onPressed,
          icon: const Icon(Icons.more_time),
        );
      },
    );
  }
}
