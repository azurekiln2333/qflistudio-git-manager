/// Backend-agnostic Git command contract.
library;

import '../models/remote_operation_result.dart';
import '../orchestration/cancel_token.dart';

/// One Git command to execute inside a repository.
class GitCommandRequest {
  const GitCommandRequest({
    required this.arguments,
    required this.repositoryPath,
    this.operation = GitOperationType.other,
    this.remoteName,
    this.environment = const <String, String>{},
    this.allowFailure = false,
    this.secrets = const <String>[],
  });

  final List<String> arguments;
  final String repositoryPath;
  final GitOperationType operation;
  final String? remoteName;
  final Map<String, String> environment;

  /// When true, a non-zero exit code is reported instead of thrown.
  final bool allowFailure;

  /// Values that must be masked from captured stdout/stderr and logs.
  ///
  /// Used for credentials injected through the environment so they never reach
  /// the command line, `.git/config`, or a log file.
  final List<String> secrets;

  GitCommandRequest copyWith({
    List<String>? arguments,
    String? repositoryPath,
    GitOperationType? operation,
    String? remoteName,
    Map<String, String>? environment,
    bool? allowFailure,
    List<String>? secrets,
  }) {
    return GitCommandRequest(
      arguments: arguments ?? this.arguments,
      repositoryPath: repositoryPath ?? this.repositoryPath,
      operation: operation ?? this.operation,
      remoteName: remoteName ?? this.remoteName,
      environment: environment ?? this.environment,
      allowFailure: allowFailure ?? this.allowFailure,
      secrets: secrets ?? this.secrets,
    );
  }
}

/// Structured command execution result.
class GitCommandResult {
  const GitCommandResult({
    required this.exitCode,
    required this.stdout,
    required this.stderr,
    required this.elapsed,
    required this.command,
    required this.operation,
    this.remoteName,
  });

  final int exitCode;
  final String stdout;
  final String stderr;
  final Duration elapsed;

  /// Redacted, human-readable command line.
  final String command;
  final GitOperationType operation;
  final String? remoteName;

  bool get isSuccess => exitCode == 0;

  /// Returns the first non-empty line of stderr, else stdout.
  String get primaryMessage {
    for (final line in stderr.split('\n')) {
      final trimmed = line.trim();
      if (trimmed.isNotEmpty) return trimmed;
    }
    for (final line in stdout.split('\n')) {
      final trimmed = line.trim();
      if (trimmed.isNotEmpty) return trimmed;
    }
    return '';
  }
}

/// Thrown when a Git command exits non-zero.
class GitCommandException implements Exception {
  GitCommandException(this.result, [String? message])
      : message = message ?? result.primaryMessage;

  final GitCommandResult result;
  final String message;

  int get exitCode => result.exitCode;

  @override
  String toString() => 'GitCommandException($exitCode): $message';
}

/// Git executable discovery and command execution contract.
abstract class GitBackend {
  /// Absolute path to the Git executable, or null when not available.
  Future<String?> resolveExecutable();

  /// Parsed Git version string such as `2.47.1`, or null when unavailable.
  Future<String?> version();

  /// Executes one Git command.
  Future<GitCommandResult> execute(
    GitCommandRequest request, {
    CancelToken? cancelToken,
  });
}
