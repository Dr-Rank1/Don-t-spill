import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import 'core/config.dart';
import 'game/hello_glass_controller.dart';
import 'game/player_settings.dart';
import 'ui/hello_glass_screen.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations(<DeviceOrientation>[
    DeviceOrientation.portraitUp,
  ]);
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.dark,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarIconBrightness: Brightness.dark,
    ),
  );

  runApp(const DontSpillApp());
}

/// Root application widget wiring state providers and theme.
class DontSpillApp extends StatelessWidget {
  /// Creates the root application, accepting optional factories for tests.
  const DontSpillApp({
    super.key,
    this.controllerFactory,
    this.settingsFactory,
  });

  /// Optional controller factory used by widget tests.
  final HelloGlassController Function()? controllerFactory;

  /// Optional player settings factory used by widget tests.
  final PlayerSettings Function()? settingsFactory;

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider<PlayerSettings>(
          create: (_) => settingsFactory?.call() ?? PlayerSettings(),
        ),
        ChangeNotifierProvider<HelloGlassController>(
          create: (_) {
            final controller =
                controllerFactory?.call() ?? HelloGlassController();
            unawaited(controller.start());
            return controller;
          },
        ),
      ],
      child: MaterialApp(
        title: AppConfig.appTitle,
        debugShowCheckedModeBanner: false,
        theme: AppTheme.build(),
        home: const HelloGlassScreen(),
      ),
    );
  }
}
