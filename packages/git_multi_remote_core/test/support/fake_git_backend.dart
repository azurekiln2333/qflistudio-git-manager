import 'dart:async';

import 'package:git_multi_remote_core/git_multi_remote_core.dart';

/// Configurable fake backend for unit tests.
class FakeGitBackend implements GitBackend {
  FakeGitBackend({
    this.executablePath = '/usr/bin/git',
    this.detectedVersion = '2.47.1',
  });

  final String? executablePath;
  final String? detectedVersion;

  /// Recorded requests in execution order.
  final List<GitCommandRequest> calls = <GitCommandRequest>[];

  /// Handlers keyed by the first argument (e.g. `fetch`, `push`).
  final Map<String, Future<GitCommandResult> Function(GitCommandRequest)> handlers =
      <String, Future<GitCommandResult> Function(GitCommandRequest)>{};

  /// Optional gate awaited before a handler runs, keyed by subcommand.
  final Map<String, Future<void>> gates = <String, Future<void>>{};

  /// Optional failure injected for a subcommand.
  final Map<String, Object> errors = <String, Object>{};

  @override
  Future<String?> resolveExecutable() async => executablePath;

  @override
  Future<String?> version() async => detectedVersion;

  /// Detects the environment mimicking the DesktopGitCliBackend contract.
  Future<GitEnvironment> detectEnvironment() async {
    if (executablePath == null) {
      return GitEnvironment.missing(reason: 'executable missing');
    }
    final v = detectedVersion;
    if (v == null) {
      return GitEnvironment.unsupported(
        executablePath: executablePath,
        reason: 'version unavailable',
      );
    }
    return GitEnvironment.installed(executablePath: executablePath!, version: v);
  }

  @override
  Future<GitCommandResult> execute(
    GitCommandRequest request, {
    CancelToken? cancelToken,
  }) async {
    calls.add(request);
    if (cancelToken?.isCancelled ?? false) {
      throw OperationCancelledException();
    }
    final subcommand = request.arguments.isEmpty ? '' : request.arguments.first;
    final gate = gates[subcommand];
    if (gate != null) {
      await gate;
    }
    cancelToken?.throwIfCancelled();
    final injected = errors[subcommand];
    if (injected != null) throw injected;
    final handler = handlers[subcommand];
    if (handler != null) return handler(request);
    return GitCommandResult(
      exitCode: 0,
      stdout: '',
      stderr: '',
      elapsed: const Duration(milliseconds: 1),
      command: 'git ${request.arguments.join(' ')}',
      operation: request.operation,
      remoteName: request.remoteName,
    );
  }

  /// Requests recorded for [subcommand].
  List<GitCommandRequest> callsFor(String subcommand) => calls
      .where((c) => c.arguments.isNotEmpty && c.arguments.first == subcommand)
      .toList(growable: false);
}

/// Builds a successful command result without going through a real process.
GitCommandResult okResult(
  GitCommandRequest request, {
  String stdout = '',
  String stderr = '',
  int exitCode = 0,
}) {
  return GitCommandResult(
    exitCode: exitCode,
    stdout: stdout,
    stderr: stderr,
    elapsed: const Duration(milliseconds: 3),
    command: 'git ${request.arguments.join(' ')}',
    operation: request.operation,
    remoteName: request.remoteName,
  );
}
