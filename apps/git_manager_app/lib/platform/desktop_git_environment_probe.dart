import 'package:git_multi_remote_core/git_multi_remote_core.dart';

import '../shell/environment_probe.dart';
import 'git_installation.dart';

/// [AppEnvironmentProbe] that detects the official system Git through the core
/// engine and maps its status onto the shell's narrow route decision.
///
/// The probe never substitutes a bundled binary: when the official system `git`
/// is absent the result is [ShellGitStatus.missing] and the environment-check
/// page is shown. When the app itself installed Git into its managed tools
/// directory, the recorded executable is used so the shell reuses exactly the
/// binary that was verified.
class DesktopGitEnvironmentProbe implements AppEnvironmentProbe {
  DesktopGitEnvironmentProbe({
    required this.backend,
    this.installedGitLocator,
  });

  final DesktopGitCliBackend backend;

  /// Locates app-managed Git installations, including after a restart.
  final InstalledGitLocator? installedGitLocator;

  @override
  Future<ShellEnvironmentResult> recheck() async {
    final managed = await installedGitLocator?.locate();
    if (managed != null && managed.isNotEmpty) {
      final environment = await _detectWith(managed);
      if (environment.isInstalled) {
        return toShellResult(environment);
      }
    }
    final environment = await backend.detectEnvironment();
    return toShellResult(environment);
  }

  Future<GitEnvironment> _detectWith(String executable) {
    final probeBackend = DesktopGitCliBackend(
      executable: executable,
      defaultWorkingDirectory: backend.defaultWorkingDirectory,
      runner: backend.runner,
    );
    return probeBackend.detectEnvironment();
  }

  /// Pure mapping so the route decision is testable without a process runner.
  static ShellEnvironmentResult toShellResult(GitEnvironment environment) {
    switch (environment.status) {
      case GitEnvironmentStatus.installed:
        final executable = environment.executablePath;
        if (executable == null || executable.isEmpty) {
          return const ShellEnvironmentResult.unsupported(
            'Git reported a version but no executable path.',
          );
        }
        return ShellEnvironmentResult.installed(
          executablePath: executable,
          version: environment.version,
        );
      case GitEnvironmentStatus.missing:
        return ShellEnvironmentResult.missing(environment.reason);
      case GitEnvironmentStatus.unsupported:
        return ShellEnvironmentResult.unsupported(environment.reason);
    }
  }
}
