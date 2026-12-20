import 'package:flutter/widgets.dart';

import 'app.dart';
import 'app_wiring.dart';

/// Desktop entry point.
///
/// Kept tiny on purpose: resolve the platform paths, wire the official system
/// `git` CLI backend and the OS credential vault, then hand the services to the
/// shell. The shell routes to the environment-check page whenever official
/// system Git is absent.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final services = await DesktopShellFactory.native();
  runApp(
    GitManagerApp(
      dependencies: DesktopGitManagerDependencies(services: services),
    ),
  );
}
