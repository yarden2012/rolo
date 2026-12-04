import 'package:material_ui/material_ui.dart';

import 'app_info.dart';
import 'services.dart';
import 'ui/common.dart';
import 'ui/home_screen.dart';
import 'ui/quick_timer.dart';
import 'ui/ringing.dart';

/// The brand colour every theme is built from.
const roloSeedColor = Color(0xFF4F5BD5);

ThemeData roloTheme(Brightness brightness) {
  final scheme = ColorScheme.fromSeed(
    seedColor: roloSeedColor,
    brightness: brightness,
  );
  return ThemeData(
    colorScheme: scheme,
    visualDensity: VisualDensity.standard,
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
    listTileTheme: const ListTileThemeData(
      contentPadding: EdgeInsets.symmetric(horizontal: 20),
    ),
  );
}

class RoloApp extends StatelessWidget {
  const RoloApp({super.key, required this.rolo});

  final Rolo rolo;

  @override
  Widget build(BuildContext context) {
    return RoloScope(
      rolo: rolo,
      child: ListenableBuilder(
        listenable: rolo.settings,
        builder: (context, _) => MaterialApp(
          title: AppInfo.name,
          debugShowCheckedModeBanner: false,
          theme: roloTheme(Brightness.light),
          darkTheme: roloTheme(Brightness.dark),
          themeMode: rolo.settings.themeMode,
          home: const HomeScreen(),
          builder: (context, child) => _Layers(rolo: rolo, child: child!),
        ),
      ),
    );
  }
}

/// Puts the ringing screen, or the small quick-timer window, over the app.
/// The app's pages stay alive underneath.
class _Layers extends StatelessWidget {
  const _Layers({required this.rolo, required this.child});

  final Rolo rolo;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: rolo,
      builder: (context, _) {
        final ringing = rolo.ringing;
        final popup = rolo.popupMode && ringing.isEmpty;
        final covered = popup || ringing.isNotEmpty;
        return Stack(
          fit: StackFit.expand,
          children: [
            Offstage(
              offstage: popup,
              child: ExcludeFocus(excluding: covered, child: child),
            ),
            if (popup)
              Overlay.wrap(
                key: const ValueKey('quick-timer'),
                child: const QuickTimerWindow(),
              ),
            if (ringing.isNotEmpty)
              Overlay.wrap(
                key: ValueKey('ringing-${ringing.first.item.id}'),
                child: FocusScope(
                  autofocus: true,
                  child: RingingScreen(
                    alert: ringing.first,
                    more: ringing.length - 1,
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}
