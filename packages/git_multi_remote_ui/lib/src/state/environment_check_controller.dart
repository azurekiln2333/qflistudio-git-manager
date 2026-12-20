/// Controller driving the Git environment check and official installer flow.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:git_multi_remote_core/git_multi_remote_core.dart';

/// Presentation state for the environment check page.
enum EnvironmentPhase {
  idle,
  detecting,
  resolving,
  downloading,
  verifying,
  extracting,
  completed,
  failed,
  cancelled,
  needsUserAction,
}

/// Drives detection, official asset resolution, progress, cancellation, and
/// the post-install re-check. All work is injected through core contracts.
class EnvironmentCheckController extends ChangeNotifier {
  EnvironmentCheckController({
    required this.backend,
    required this.installer,
    GitEnvironment? initialEnvironment,
    String? platformLabel,
    this.minimumVersion = '2.20.0',
    Future<GitEnvironment> Function()? environmentDetector,
  })  : _environment = initialEnvironment,
        _platformLabel = platformLabel,
        _environmentDetector = environmentDetector;

  /// Backend used for detection and for the installer's re-check.
  final GitBackend backend;

  /// Official installer; never invents a trusted digest.
  final OfficialGitInstaller installer;

  final String minimumVersion;

  /// Optional host-supplied detection hook. When null the controller derives
  /// the environment from [backend] path and version discovery.
  final Future<GitEnvironment> Function()? _environmentDetector;

  GitEnvironment? _environment;
  InstallerAsset? _asset;
  InstallerProgress? _progress;
  GitInstallResult? _result;
  EnvironmentPhase _phase = EnvironmentPhase.idle;
  String _statusMessage = 'Not checked yet.';
  String? _platformOverride;
  CancelToken? _cancelToken;
  StreamSubscription<InstallerProgress>? _progressSubscription;
  bool _disposed = false;

  GitEnvironment? get environment => _environment;

  InstallerAsset? get asset => _asset;

  InstallerProgress? get progress => _progress;

  GitInstallResult? get result => _result;

  EnvironmentPhase get phase => _phase;

  String get statusMessage => _statusMessage;

  String? get platformLabel => _platformOverride ?? _platformLabel;

  /// True while a download, verification, extraction, or detection runs.
  bool get isBusy =>
      _phase == EnvironmentPhase.detecting ||
      _phase == EnvironmentPhase.resolving ||
      _phase == EnvironmentPhase.downloading ||
      _phase == EnvironmentPhase.verifying ||
      _phase == EnvironmentPhase.extracting;

  bool get canCancel =>
      _phase == EnvironmentPhase.downloading ||
      _phase == EnvironmentPhase.extracting;

  bool get isInstalled => _environment?.isInstalled ?? false;

  bool get isMissing => _environment?.isMissing ?? false;

  bool get isUnsupported => _environment?.isUnsupported ?? false;

  /// True when the asset can be downloaded and verified by the app; false for
  /// package-manager channels that require an OS-level flow.
  bool get canDownload => _asset?.isVerifiable ?? false;

  /// True when the asset is a package-manager flow the user runs manually.
  bool get isGuidedPackageFlow =>
      _asset != null &&
      _asset!.verification == InstallerVerification.packageManager;

  // ------------------------------------------------------------- detection

  /// Runs environment detection through the injected backend.
  Future<void> detect() async {
    if (isBusy) return;
    _phase = EnvironmentPhase.detecting;
    _statusMessage = 'Detecting system Git';
    _notify();
    try {
      _environment = await _resolveEnvironment();
      _phase = EnvironmentPhase.idle;
      _statusMessage = _describeEnvironment(_environment!);
    } on Object catch (error) {
      _phase = EnvironmentPhase.failed;
      _statusMessage = 'Detection failed: $error';
    }
    _notify();
  }

  Future<GitEnvironment> _resolveEnvironment() async {
    final detector = _environmentDetector;
    if (detector != null) return detector();
    final path = await backend.resolveExecutable();
    if (path == null) {
      return GitEnvironment.missing(
        reason: 'Official system Git executable was not found on PATH.',
        minimumVersion: minimumVersion,
      );
    }
    final version = await backend.version();
    if (version == null) {
      return GitEnvironment.unsupported(
        executablePath: path,
        reason: 'Git executable was found but `git --version` failed.',
        minimumVersion: minimumVersion,
      );
    }
    return GitEnvironment.installed(
      executablePath: path,
      version: version,
      minimumVersion: minimumVersion,
    );
  }

  /// Resolves the official asset for this platform.
  Future<void> resolveAsset() async {
    if (isBusy) return;
    _phase = EnvironmentPhase.resolving;
    _statusMessage = 'Resolving official Git source';
    _notify();
    try {
      _asset = await installer.resolveAsset();
      _phase = EnvironmentPhase.idle;
      _statusMessage = _asset == null
          ? 'No official Git source is published for this platform.'
          : 'Official source: ${_asset!.displayName}';
    } on Object catch (error) {
      _phase = EnvironmentPhase.failed;
      _statusMessage = 'Could not resolve official source: $error';
    }
    _notify();
  }

  // --------------------------------------------------------------- install

  /// Starts the official install flow, streaming progress until terminal.
  Future<void> install() async {
    if (isBusy) return;
    final token = CancelToken();
    _cancelToken = token;
    _result = null;
    _progress = null;
    _phase = EnvironmentPhase.resolving;
    _statusMessage = 'Preparing official install';
    _notify();

    _progressSubscription = installer.progress.listen(_onProgress);

    try {
      final result = await installer.install(cancelToken: token);
      _result = result;
      _phase = _phaseForStatus(result.status);
      _statusMessage = result.message;
      if (result.isSuccess) {
        final detected = result.environment;
        if (detected != null) {
          _environment = detected;
        } else {
          await detect();
        }
      }
    } on OperationCancelledException {
      _phase = EnvironmentPhase.cancelled;
      _statusMessage = 'Install cancelled; nothing was installed.';
    } on Object catch (error) {
      _phase = EnvironmentPhase.failed;
      _statusMessage = 'Install failed: $error';
    } finally {
      await _progressSubscription?.cancel();
      _progressSubscription = null;
      _cancelToken = null;
      _notify();
    }
  }

  void _onProgress(InstallerProgress progress) {
    _progress = progress;
    _phase = _phaseForInstallStatus(progress.status);
    _statusMessage = progress.message;
    _notify();
  }

  /// Requests cancellation of the active download/extraction.
  void cancel() {
    final token = _cancelToken;
    if (token == null || token.isCancelled) return;
    token.cancel('cancelled from environment page');
    _phase = EnvironmentPhase.cancelled;
    _statusMessage = 'Cancelling install';
    _notify();
  }

  /// Re-runs detection after a manual OS-level install.
  Future<void> recheck() async {
    if (isBusy) return;
    _phase = EnvironmentPhase.detecting;
    _statusMessage = 'Re-checking system Git';
    _notify();
    try {
      _environment = await installer.recheck();
      _phase = EnvironmentPhase.idle;
      _statusMessage = _describeEnvironment(_environment!);
    } on Object catch (error) {
      _phase = EnvironmentPhase.failed;
      _statusMessage = 'Re-check failed: $error';
    }
    _notify();
  }

  @override
  void dispose() {
    _disposed = true;
    _cancelToken?.cancel('controller disposed');
    _progressSubscription?.cancel();
    _progressSubscription = null;
    super.dispose();
  }

  void _notify() {
    if (_disposed) return;
    notifyListeners();
  }

  static EnvironmentPhase _phaseForStatus(GitInstallStatus status) {
    switch (status) {
      case GitInstallStatus.idle:
        return EnvironmentPhase.idle;
      case GitInstallStatus.resolving:
        return EnvironmentPhase.resolving;
      case GitInstallStatus.downloading:
        return EnvironmentPhase.downloading;
      case GitInstallStatus.verifying:
        return EnvironmentPhase.verifying;
      case GitInstallStatus.extracting:
        return EnvironmentPhase.extracting;
      case GitInstallStatus.completed:
        return EnvironmentPhase.completed;
      case GitInstallStatus.failed:
        return EnvironmentPhase.failed;
      case GitInstallStatus.cancelled:
        return EnvironmentPhase.cancelled;
      case GitInstallStatus.blockedNeedsUserAction:
        return EnvironmentPhase.needsUserAction;
    }
  }

  static EnvironmentPhase _phaseForInstallStatus(GitInstallStatus status) =>
      _phaseForStatus(status);
  String _describeEnvironment(GitEnvironment environment) {
    switch (environment.status) {
      case GitEnvironmentStatus.installed:
        return 'Git ${environment.version ?? '?'} installed at '
            '${environment.executablePath ?? 'unknown path'}';
      case GitEnvironmentStatus.missing:
        return environment.reason ?? 'Official system Git is not installed.';
      case GitEnvironmentStatus.unsupported:
        return environment.reason ?? 'Installed Git is not supported.';
    }
  }
}

/// Optional detection capability implemented by backends that expose a
/// richer `detectEnvironment` method. Detection is injected explicitly so the
/// controller never depends on a concrete backend type.
abstract class EnvironmentDetector {
  Future<GitEnvironment> detectEnvironment();
}
