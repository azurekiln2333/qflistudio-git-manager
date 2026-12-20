/// Git environment check and one-click official source page.
library;

import 'package:flutter/material.dart';
import 'package:git_multi_remote_core/git_multi_remote_core.dart';

import '../state/environment_check_controller.dart';
import '../widgets/cancel_progress_bar.dart';

/// Shows whether official system Git is installed, where it lives, which
/// version it reports, the official source, and the verified install flow.
class EnvironmentCheckPage extends StatefulWidget {
  const EnvironmentCheckPage({
    super.key,
    required this.backend,
    required this.installer,
    this.controller,
    this.initialEnvironment,
    this.platformLabel,
    this.minimumVersion = '2.20.0',
    this.environmentDetector,
    this.onBack,
    this.onInstalled,
    this.autoDetect = true,
  });

  final GitBackend backend;
  final OfficialGitInstaller installer;
  final EnvironmentCheckController? controller;
  final GitEnvironment? initialEnvironment;
  final String? platformLabel;
  final String minimumVersion;
  final Future<GitEnvironment> Function()? environmentDetector;

  /// Invoked when the user leaves the page, when a back affordance is shown.
  final VoidCallback? onBack;

  /// Invoked when a detected environment satisfies the minimum version.
  final ValueChanged<GitEnvironment>? onInstalled;

  final bool autoDetect;

  @override
  State<EnvironmentCheckPage> createState() => _EnvironmentCheckPageState();
}

class _EnvironmentCheckPageState extends State<EnvironmentCheckPage> {
  late EnvironmentCheckController _controller;
  bool _ownsController = false;
  String? _lastReportedInstalled;

  @override
  void initState() {
    super.initState();
    _attach();
  }

  void _attach() {
    final injected = widget.controller;
    if (injected != null) {
      _controller = injected;
      _ownsController = false;
    } else {
      _controller = EnvironmentCheckController(
        backend: widget.backend,
        installer: widget.installer,
        initialEnvironment: widget.initialEnvironment,
        platformLabel: widget.platformLabel,
        minimumVersion: widget.minimumVersion,
        environmentDetector: widget.environmentDetector,
      );
      _ownsController = true;
    }
    _controller.addListener(_onChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _bootstrap();
    });
  }

  Future<void> _bootstrap() async {
    if (widget.autoDetect) {
      await _controller.detect();
    }
    await _controller.resolveAsset();
    _maybeReportInstalled();
  }

  void _maybeReportInstalled() {
    final environment = _controller.environment;
    if (environment == null || !environment.isInstalled) return;
    if (!environment.meetsMinimumVersion) return;
    final fingerprint =
        '${environment.executablePath}|${environment.version}';
    if (_lastReportedInstalled == fingerprint) return;
    _lastReportedInstalled = fingerprint;
    widget.onInstalled?.call(environment);
  }

  void _onChanged() {
    if (!mounted) return;
    _maybeReportInstalled();
    setState(() {});
  }

  @override
  void dispose() {
    _controller.removeListener(_onChanged);
    if (_ownsController) {
      _controller.dispose();
    }
    super.dispose();
  }

  Future<void> _install() async {
    await _controller.install();
    _maybeReportInstalled();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final controller = _controller;
    final environment = controller.environment;
    final asset = controller.asset;

    return Scaffold(
      backgroundColor: theme.colorScheme.surface,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerLowest,
                border: Border(bottom: BorderSide(color: theme.dividerColor)),
              ),
              child: Row(
                children: <Widget>[
                  if (widget.onBack != null)
                    IconButton(
                      key: const ValueKey<String>('environment-back'),
                      tooltip: 'Back',
                      onPressed: widget.onBack,
                      icon: const Icon(Icons.arrow_back, size: 18),
                    ),
                  Icon(
                    Icons.fact_check_outlined,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(width: 10),
                  Text('Git environment', style: theme.textTheme.titleMedium),
                  const Spacer(),
                  OutlinedButton.icon(
                    key: const ValueKey<String>('environment-recheck'),
                    onPressed:
                        controller.isBusy ? null : controller.recheck,
                    icon: const Icon(Icons.refresh, size: 18),
                    label: const Text('Re-check'),
                  ),
                ],
              ),
            ),
            CancelProgressBar(
              visible: controller.isBusy && controller.canCancel,
              label: controller.statusMessage,
              fraction: controller.progress?.fraction,
              onCancel: controller.canCancel ? controller.cancel : null,
              cancelLabel: 'Cancel download',
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 780),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        _StatusCard(controller: controller),
                        const SizedBox(height: 20),
                        _DetailsCard(environment: environment),
                        const SizedBox(height: 20),
                        _OfficialSourceCard(
                          asset: asset,
                          controller: controller,
                          onInstall: _install,
                        ),
                        if (controller.progress != null &&
                            controller.canCancel) ...<Widget>[
                          const SizedBox(height: 20),
                          _ProgressCard(progress: controller.progress!),
                        ],
                        if (controller.result != null) ...<Widget>[
                          const SizedBox(height: 20),
                          _ResultCard(result: controller.result!),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StatusCard extends StatelessWidget {
  const _StatusCard({required this.controller});

  final EnvironmentCheckController controller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final environment = controller.environment;
    final status = environment?.status;

    final (IconData icon, Color color, String title) = switch (status) {
      GitEnvironmentStatus.installed => (
          Icons.verified_outlined,
          theme.colorScheme.primary,
          'Git is installed',
        ),
      GitEnvironmentStatus.unsupported => (
          Icons.error_outline,
          theme.colorScheme.error,
          'Git needs attention',
        ),
      GitEnvironmentStatus.missing => (
          Icons.download_for_offline_outlined,
          theme.colorScheme.tertiary,
          'Git is not installed',
        ),
      null => (
          Icons.help_outline,
          theme.colorScheme.outline,
          'Git status unknown',
        ),
    };

    final subtitle = switch (status) {
      GitEnvironmentStatus.installed =>
        'Version ${environment?.version ?? '?'} detected on this machine.',
      GitEnvironmentStatus.unsupported =>
        environment?.reason ?? 'Installed Git is not usable.',
      GitEnvironmentStatus.missing =>
        'Install official system Git to enable fetch and push.',
      null => controller.statusMessage,
    };

    return Card(
      key: const ValueKey<String>('environment-status-card'),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Icon(icon, color: color, size: 32),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    title,
                    key: const ValueKey<String>('environment-status-title'),
                    style: theme.textTheme.titleLarge,
                  ),
                  const SizedBox(height: 4),
                  Text(subtitle, style: theme.textTheme.bodyMedium),
                  if (controller.isBusy) ...<Widget>[
                    const SizedBox(height: 8),
                    Text(
                      controller.statusMessage,
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DetailsCard extends StatelessWidget {
  const _DetailsCard({required this.environment});

  final GitEnvironment? environment;

  @override
  Widget build(BuildContext context) {
    final env = environment;
    return Card(
      key: const ValueKey<String>('environment-details-card'),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              'Detected Git',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 12),
            _DetailRow(
              label: 'Status',
              value: env == null ? 'Unknown' : _statusLabel(env.status),
              valueKey: const ValueKey<String>('environment-status-value'),
            ),
            _DetailRow(
              label: 'Executable path',
              value: env?.executablePath ?? '—',
              valueKey: const ValueKey<String>('environment-path-value'),
            ),
            _DetailRow(
              label: 'Version',
              value: env?.version ?? '—',
              valueKey: const ValueKey<String>('environment-version-value'),
            ),
            _DetailRow(
              label: 'Minimum required',
              value: env?.minimumVersion ?? '—',
            ),
            if (env != null && env.isInstalled && !env.meetsMinimumVersion)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  'Detected version is older than ${env.minimumVersion}.',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.error,
                  ),
                ),
              ),
            if (env?.reason != null) ...<Widget>[
              const SizedBox(height: 8),
              Text(
                env!.reason!,
                key: const ValueKey<String>('environment-reason-text'),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ],
        ),
      ),
    );
  }

  static String _statusLabel(GitEnvironmentStatus status) {
    switch (status) {
      case GitEnvironmentStatus.installed:
        return 'Installed';
      case GitEnvironmentStatus.missing:
        return 'Missing';
      case GitEnvironmentStatus.unsupported:
        return 'Unsupported';
    }
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({
    required this.label,
    required this.value,
    this.valueKey,
  });

  final String label;
  final String value;
  final Key? valueKey;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SizedBox(
            width: 160,
            child: Text(
              label,
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ),
          Expanded(
            child: SelectableText(
              value,
              key: valueKey,
              style: theme.textTheme.bodyMedium,
            ),
          ),
        ],
      ),
    );
  }
}

class _OfficialSourceCard extends StatelessWidget {
  const _OfficialSourceCard({
    required this.asset,
    required this.controller,
    required this.onInstall,
  });

  final InstallerAsset? asset;
  final EnvironmentCheckController controller;
  final VoidCallback onInstall;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final resolved = asset;
    if (resolved == null) {
      return Card(
        key: const ValueKey<String>('official-source-card'),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Text(
            controller.statusMessage,
            style: theme.textTheme.bodyMedium,
          ),
        ),
      );
    }

    final verification = switch (resolved.verification) {
      InstallerVerification.sha256 =>
        'Authoritative upstream SHA-256: ${resolved.sha256 ?? 'not published'}',
      InstallerVerification.packageManager =>
        'Provider metadata: ${resolved.packageManager ?? 'package manager'} '
            'signed/verified package metadata',
    };

    final buttonLabel = resolved.verification == InstallerVerification.sha256
        ? 'Download and install official Git'
        : 'Show official ${resolved.packageManager ?? 'package'} command';

    return Card(
      key: const ValueKey<String>('official-source-card'),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text('Official source', style: theme.textTheme.titleMedium),
            const SizedBox(height: 12),
            _DetailRow(
              label: 'Provider',
              value: '${resolved.displayName} (${resolved.version})',
              valueKey: const ValueKey<String>('official-source-name'),
            ),
            _DetailRow(
              label: 'Source URL',
              value: resolved.sourceUrl,
              valueKey: const ValueKey<String>('official-source-url'),
            ),
            _DetailRow(
              label: 'Verification',
              value: verification,
              valueKey: const ValueKey<String>('official-source-verification'),
            ),
            if (resolved.verification ==
                    InstallerVerification.packageManager &&
                resolved.installCommand != null) ...<Widget>[
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: SelectableText(
                  resolved.installCommand!.join(' '),
                  key: const ValueKey<String>('official-source-command'),
                  style: theme.textTheme.bodySmall
                      ?.copyWith(fontFamily: 'monospace'),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'This platform installs through its verified package manager. '
                'Run the command above, then press Re-check.',
                style: theme.textTheme.bodySmall,
              ),
            ],
            if (resolved.verification == InstallerVerification.sha256 &&
                !resolved.isVerifiable) ...<Widget>[
              const SizedBox(height: 8),
              Text(
                'The provider published no authoritative SHA-256 for this '
                'asset, so automatic download is disabled and no unverified '
                'binary is installed.',
                key: const ValueKey<String>('official-source-blocked-text'),
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: theme.colorScheme.error),
              ),
            ],
            const SizedBox(height: 16),
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton.icon(
                key: const ValueKey<String>('environment-install-button'),
                onPressed: controller.isBusy ||
                        controller.canCancel ||
                        (resolved.verification ==
                                InstallerVerification.sha256 &&
                            !resolved.isVerifiable)
                    ? null
                    : onInstall,
                icon: Icon(
                  resolved.verification == InstallerVerification.sha256
                      ? Icons.download_outlined
                      : Icons.terminal,
                  size: 18,
                ),
                label: Text(buttonLabel),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ProgressCard extends StatelessWidget {
  const _ProgressCard({required this.progress});

  final InstallerProgress progress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final total = progress.totalBytes;
    final fraction = progress.fraction;
    return Card(
      key: const ValueKey<String>('installer-progress-card'),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text('Install progress', style: theme.textTheme.titleMedium),
            const SizedBox(height: 12),
            Text(
              progress.message,
              key: const ValueKey<String>('installer-progress-message'),
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            if (fraction != null)
              LinearProgressIndicator(value: fraction.clamp(0.0, 1.0))
            else
              const LinearProgressIndicator(),
            if (total != null) ...<Widget>[
              const SizedBox(height: 6),
              Text(
                '${progress.receivedBytes} / $total bytes',
                key: const ValueKey<String>('installer-progress-bytes'),
                style: theme.textTheme.bodySmall,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ResultCard extends StatelessWidget {
  const _ResultCard({required this.result});

  final GitInstallResult result;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = result.isSuccess
        ? theme.colorScheme.primary
        : result.needsUserAction
            ? theme.colorScheme.tertiary
            : theme.colorScheme.error;
    return Card(
      key: const ValueKey<String>('installer-result-card'),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Icon(Icons.info_outline, color: color, size: 20),
                const SizedBox(width: 8),
                Text(
                  result.isSuccess ? 'Install complete' : 'Install outcome',
                  style: theme.textTheme.titleSmall?.copyWith(color: color),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              result.message,
              key: const ValueKey<String>('installer-result-message'),
              style: theme.textTheme.bodyMedium,
            ),
            if (result.providerVerification != null) ...<Widget>[
              const SizedBox(height: 8),
              Text(
                'Verification: ${result.providerVerification}',
                key: const ValueKey<String>('installer-result-verification'),
                style: theme.textTheme.bodySmall,
              ),
            ],
            if (result.executablePath != null) ...<Widget>[
              const SizedBox(height: 6),
              Text(
                'Executable: ${result.executablePath}',
                key: const ValueKey<String>('installer-result-executable'),
                style: theme.textTheme.bodySmall,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
