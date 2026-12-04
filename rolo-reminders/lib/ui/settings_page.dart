import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../app_info.dart';
import '../desktop/global_shortcuts.dart';
import '../notify/android_presenter.dart';
import 'common.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final rolo = context.rolo;
    final settings = rolo.settings;
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListenableBuilder(
        listenable: settings,
        builder: (context, _) => ListView(
          padding: const EdgeInsets.only(bottom: 32),
          children: [
            PageBody(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SectionHeader('Look'),
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 20),
                    title: const Text('Theme'),
                    trailing: SegmentedButton<ThemeMode>(
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment(
                          value: ThemeMode.system,
                          label: Text('Auto'),
                        ),
                        ButtonSegment(
                          value: ThemeMode.light,
                          label: Text('Light'),
                        ),
                        ButtonSegment(
                          value: ThemeMode.dark,
                          label: Text('Dark'),
                        ),
                      ],
                      selected: {settings.themeMode},
                      onSelectionChanged: (s) => settings.themeMode = s.first,
                    ),
                  ),
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 20),
                    title: const Text('Clock'),
                    trailing: DropdownButton<int>(
                      value: switch (settings.use24HourClock) {
                        null => 0,
                        false => 12,
                        true => 24,
                      },
                      underline: const SizedBox.shrink(),
                      onChanged: (v) => settings.use24HourClock = switch (v) {
                        12 => false,
                        24 => true,
                        _ => null,
                      },
                      items: const [
                        DropdownMenuItem(
                          value: 0,
                          child: Text('Like the system'),
                        ),
                        DropdownMenuItem(value: 12, child: Text('12-hour')),
                        DropdownMenuItem(value: 24, child: Text('24-hour')),
                      ],
                    ),
                  ),
                  const SectionHeader('Alerts'),
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 20),
                    title: const Text('Snooze for'),
                    trailing: DropdownButton<int>(
                      value: settings.snoozeMinutes,
                      underline: const SizedBox.shrink(),
                      onChanged: (v) => settings.snoozeMinutes = v ?? 10,
                      items: [
                        for (final m in const [1, 5, 10, 15, 20, 30])
                          DropdownMenuItem(value: m, child: Text('$m min')),
                      ],
                    ),
                  ),
                  if (Platform.isAndroid) const _AndroidPermissions(),
                  if (Platform.isLinux) const _LinuxSettings(),
                  const SectionHeader('About'),
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 20),
                    leading: const Icon(Icons.info_outline),
                    title: const Text(AppInfo.name),
                    subtitle: const Text('Version ${AppInfo.version}'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LinuxSettings extends StatelessWidget {
  const _LinuxSettings();

  @override
  Widget build(BuildContext context) {
    final rolo = context.rolo;
    final settings = rolo.settings;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader('On this PC'),
        SwitchListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 20),
          title: const Text('Keep running when the window is closed'),
          subtitle: const Text(
            'Reminders, timers, the shortcut and your phone only work while '
            'the app is running.',
          ),
          value: settings.keepRunningInBackground,
          onChanged: (v) => settings.keepRunningInBackground = v,
        ),
        SwitchListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 20),
          title: const Text('Start at login'),
          subtitle: const Text('Starts hidden in the background.'),
          value: settings.startAtLogin,
          onChanged: (v) async {
            final result = await rolo.setStartAtLogin(v);
            if (v && !result && context.mounted) {
              context.toast("Your desktop didn't allow starting at login.");
            }
          },
        ),
        SwitchListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 20),
          title: const Text('Tell me when a phone changes something'),
          value: settings.announceRemoteChanges,
          onChanged: (v) => settings.announceRemoteChanges = v,
        ),
        const SectionHeader('Quick-timer shortcut'),
        const _ShortcutCard(),
      ],
    );
  }
}

class _ShortcutCard extends StatelessWidget {
  const _ShortcutCard();

  @override
  Widget build(BuildContext context) {
    final rolo = context.rolo;
    final shortcuts = rolo.shortcuts!;
    return ListenableBuilder(
      listenable: shortcuts,
      builder: (context, _) {
        final status = shortcuts.status;
        final on = rolo.settings.quickTimerShortcut;
        final manual =
            status == ShortcutStatus.unsupported ||
            status == ShortcutStatus.failed;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SwitchListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 20),
              title: const Text('Register the shortcut with my desktop'),
              subtitle: Text(switch (status) {
                ShortcutStatus.active =>
                  'Press ${shortcuts.trigger ?? GlobalShortcutService.defaultTriggerLabel} '
                      'anywhere to open the quick timer.',
                ShortcutStatus.pending => 'Asking your desktop…',
                ShortcutStatus.unsupported =>
                  "Your desktop can't register app shortcuts. Set one up "
                      'yourself (below).',
                ShortcutStatus.failed =>
                  shortcuts.error ?? 'The desktop refused the shortcut.',
                ShortcutStatus.off => 'Off',
              }),
              value: on,
              onChanged: (v) => rolo.settings.quickTimerShortcut = v,
            ),
            if (status == ShortcutStatus.active)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton.icon(
                    onPressed: shortcuts.configure,
                    icon: const Icon(Icons.keyboard),
                    label: const Text('Change the keys'),
                  ),
                ),
              ),
            if (status == ShortcutStatus.failed && on)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      await shortcuts.stop();
                      await shortcuts.start();
                    },
                    icon: const Icon(Icons.refresh),
                    label: const Text('Try again'),
                  ),
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
              child: Text(
                manual || !on
                    ? 'In your desktop\'s keyboard settings, add a custom '
                          'shortcut (for example Super+Alt+T) that runs:'
                    : 'You can also bind any keys yourself, in your desktop\'s '
                          'keyboard settings, to this command:',
                style: context.text.bodySmall,
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 6, 8, 0),
              child: Row(
                children: [
                  Expanded(
                    child: SelectableText(
                      AppInfo.quickTimerCommand,
                      style: context.text.bodyMedium?.copyWith(
                        fontFamily: 'monospace',
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Copy',
                    icon: const Icon(Icons.copy),
                    onPressed: () {
                      Clipboard.setData(
                        ClipboardData(text: AppInfo.quickTimerCommand),
                      );
                      context.toast('Copied');
                    },
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _AndroidPermissions extends StatefulWidget {
  const _AndroidPermissions();

  @override
  State<_AndroidPermissions> createState() => _AndroidPermissionsState();
}

class _AndroidPermissionsState extends State<_AndroidPermissions>
    with WidgetsBindingObserver {
  bool? _notifications;
  bool? _exact;

  AndroidAlertPresenter? get _android => switch (context.rolo.presenter) {
    final AndroidAlertPresenter p => p,
    _ => null,
  };

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _check());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _check();
  }

  Future<void> _check() async {
    final android = _android;
    if (android == null) return;
    final n = await android.notificationsAllowed();
    final e = await android.exactAlarmsAllowed();
    if (mounted) {
      setState(() {
        _notifications = n;
        _exact = e;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final android = _android;
    Widget row(String title, String help, bool? ok) => ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 20),
      leading: Icon(
        ok == null
            ? Icons.help_outline
            : ok
            ? Icons.check_circle
            : Icons.warning_amber,
        color: ok == false ? context.colors.error : Colors.green.shade600,
      ),
      title: Text(title),
      subtitle: Text(help),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader('Permissions'),
        row(
          'Notifications',
          'Needed to show reminders, alarms and timers.',
          _notifications,
        ),
        row(
          'Exact alarms',
          'Lets alarms and timers go off on the dot, even in battery saver.',
          _exact,
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Wrap(
            spacing: 8,
            children: [
              FilledButton.tonal(
                onPressed: android == null
                    ? null
                    : () async {
                        await android.requestPermissions();
                        await _check();
                      },
                child: const Text('Allow'),
              ),
              OutlinedButton(
                onPressed: android?.openNotificationSettings,
                child: const Text('Notification settings'),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
          child: Text(
            'If alerts arrive late, set this app\'s battery usage to '
            '"Unrestricted" in Android\'s app settings.',
            style: context.text.bodySmall,
          ),
        ),
      ],
    );
  }
}
