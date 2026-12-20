/// Outcome of the desktop Git environment probe.
///
/// The shell only needs three decisions from the core engine: is the official
/// system `git` usable, where is it, and what should the user do next. The
/// adapter in [AppEnvironmentProbe] maps the richer core status onto this
/// narrow shape so the shell stays testable without a real `git` binary.
enum ShellGitStatus {
  /// The probe has not finished yet.
  unknown,

  /// Official system `git` is installed and reports a version.
  installed,

  /// No `git` executable was found on the platform search path.
  missing,

  /// A `git` executable was found but is unusable (too old, not executable).
  unsupported,

  /// The probe itself failed (permissions, plugin errors, timeouts).
  failed,
}

/// Immutable environment probe result consumed by the shell router.
class ShellEnvironmentResult {
  const ShellEnvironmentResult({
    required this.status,
    this.executablePath,
    this.version,
    this.message,
  });

  const ShellEnvironmentResult.unknown()
      : status = ShellGitStatus.unknown,
        executablePath = null,
        version = null,
        message = null;

  const ShellEnvironmentResult.installed({
    required String executablePath,
    String? version,
  })  : status = ShellGitStatus.installed,
        executablePath = executablePath,
        version = version,
        message = null;

  const ShellEnvironmentResult.missing([String? message])
      : status = ShellGitStatus.missing,
        executablePath = null,
        version = null,
        message = message;

  const ShellEnvironmentResult.unsupported([String? message])
      : status = ShellGitStatus.unsupported,
        executablePath = null,
        version = null,
        message = message;

  const ShellEnvironmentResult.failed([String? message])
      : status = ShellGitStatus.failed,
        executablePath = null,
        version = null,
        message = message;

  final ShellGitStatus status;
  final String? executablePath;
  final String? version;
  final String? message;

  bool get isInstalled => status == ShellGitStatus.installed;

  /// True when the shell must show the environment-check page instead of the
  /// repository manager.
  bool get needsEnvironmentPage => !isInstalled;

  ShellEnvironmentResult copyWith({
    ShellGitStatus? status,
    String? executablePath,
    String? version,
    String? message,
  }) {
    return ShellEnvironmentResult(
      status: status ?? this.status,
      executablePath: executablePath ?? this.executablePath,
      version: version ?? this.version,
      message: message ?? this.message,
    );
  }
}

/// Environment probe contract implemented by the platform adapter.
///
/// `recheck()` is called when the user presses "Check again" after installing
/// or fixing Git, so the shell can return to the repository manager without a
/// restart.
abstract class AppEnvironmentProbe {
  Future<ShellEnvironmentResult> recheck();
}
