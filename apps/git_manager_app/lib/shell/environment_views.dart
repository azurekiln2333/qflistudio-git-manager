import 'package:flutter/material.dart';

import 'environment_probe.dart';

/// Full-screen state shown while the very first environment probe runs.
class EnvironmentProbeLoadingView extends StatelessWidget {
  const EnvironmentProbeLoadingView({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('QFLIStudio Git Manager')),
      body: const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            CircularProgressIndicator(),
            SizedBox(height: 16),
            Text('Checking the system Git installation…'),
          ],
        ),
      ),
    );
  }
}

/// Shown when the environment probe throws instead of returning a status.
///
/// The user still gets a retry action, so a transient probe failure never
/// strands the app on a blank screen.
class EnvironmentProbeErrorView extends StatelessWidget {
  const EnvironmentProbeErrorView({
    super.key,
    required this.message,
    required this.onRetry,
  });

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('QFLIStudio Git Manager')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  'Git environment check failed',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 12),
                SelectableText(message),
                const SizedBox(height: 20),
                FilledButton.icon(
                  onPressed: onRetry,
                  icon: const Icon(Icons.refresh),
                  label: const Text('Check again'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Shown when the app runs on a platform this desktop shell does not support.
class UnsupportedPlatformView extends StatelessWidget {
  const UnsupportedPlatformView({super.key, required this.platformName});

  final String platformName;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('QFLIStudio Git Manager')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  'Desktop platforms only',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 12),
                Text(
                  'QFLIStudio Git Manager runs on Windows, Linux, and macOS. '
                  'This build was started on $platformName.',
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
