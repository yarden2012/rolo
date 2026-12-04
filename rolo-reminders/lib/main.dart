import 'dart:async';

import 'package:flutter/widgets.dart';

import 'app.dart';
import 'launch_options.dart';
import 'services.dart';

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  final launch = LaunchOptions.parse(args);
  final rolo = await Rolo.create();
  runApp(RoloApp(rolo: rolo));
  WidgetsBinding.instance.addPostFrameCallback(
    (_) => unawaited(rolo.start(launch)),
  );
}
