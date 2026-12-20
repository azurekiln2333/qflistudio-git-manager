import 'environment_probe.dart';

/// Resolves what the shell should render for the current environment state.
///
/// Kept as a pure function so routing decisions are unit-testable without a
/// widget tree or a platform channel.
enum ShellRoute {
  /// First environment probe is still running.
  probing,

  /// The environment-check page must be shown because Git is not usable.
  environmentCheck,

  /// The repository manager can be shown.
  repositoryManager,

  /// The probe itself threw.
  probeError,
}

ShellRoute resolveShellRoute(ShellEnvironmentResult? result) {
  if (result == null) {
    return ShellRoute.probing;
  }
  if (result.status == ShellGitStatus.unknown) {
    return ShellRoute.probing;
  }
  if (result.status == ShellGitStatus.failed) {
    return ShellRoute.probeError;
  }
  if (result.isInstalled) {
    return ShellRoute.repositoryManager;
  }
  return ShellRoute.environmentCheck;
}
