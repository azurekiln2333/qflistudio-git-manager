import 'package:flutter/material.dart';

/// Top-level widget of the QFLIStudio Git Manager desktop shell.
///
/// The shell is intentionally thin: it owns window chrome, theme, and routing,
/// while every feature page comes from the injected [GitManagerAppDependencies].
class GitManagerApp extends StatefulWidget {
  const GitManagerApp({super.key, required this.dependencies});

  final GitManagerAppDependencies dependencies;

  @override
  State<GitManagerApp> createState() => _GitManagerAppState();
}

class _GitManagerAppState extends State<GitManagerApp> {
  @override
  void dispose() {
    widget.dependencies.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'QFLIStudio Git Manager',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF1F6FEB)),
        useMaterial3: true,
      ),
      home: widget.dependencies.buildHome(),
    );
  }
}

/// App-level wiring bundle supplied by `main.dart` or by a test.
///
/// Production callers pass the real adapters around the core engine; smoke
/// tests pass fakes, so no platform channel is touched during `flutter test`.
abstract class GitManagerAppDependencies {
  /// Root widget shown by the application.
  Widget buildHome();

  /// Releases adapters owned by this bundle.
  void dispose() {}
}
