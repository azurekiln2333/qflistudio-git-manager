/// Desktop Git backend that invokes the installed official system `git` CLI.
library;

import 'dart:io';

import 'package:path/path.dart' as p;

import '../environment/git_environment.dart';
import '../models/remote_operation_result.dart';
import '../orchestration/cancel_token.dart';
import '../security/credential_redactor.dart';
import 'git_backend.dart';
import 'process_runner.dart';

/// Executable names used when resolving official system Git.
const List<String> defaultGitExecutableNames = <String>[
  'git',
  'git.exe',
];

/// Resolves and invokes the installed official system `git` executable.
///
/// This backend never bundles or links libgit2/`qfli_git` on desktop.
class DesktopGitCliBackend implements GitBackend {
  DesktopGitCliBackend({
    ProcessRunner? runner,
    this.executable,
    this.defaultWorkingDirectory,
    this.executableSearchDirectories = const <String>[],
    Iterable<String> secrets = const <String>[],
  })  : runner = runner ?? const SystemProcessRunner(),
        _redactor = CredentialRedactor(secrets);

  final ProcessRunner runner;

  /// Optional explicit git executable path (e.g. from installer detection).
  final String? executable;

  /// Directory used for non-repository commands such as `git --version`.
  final String? defaultWorkingDirectory;

  /// Additional directories searched for the git executable.
  final List<String> executableSearchDirectories;

  final CredentialRedactor _redactor;

  String? _resolvedExecutable;

  /// Registers a secret value to be redacted from all command output.
  void addSecret(String secret) => _redactor.addSecret(secret);

  /// Registers secret values to be redacted from all command output.
  void addSecrets(Iterable<String> secrets) => _redactor.addSecrets(secrets);

  @override
  Future<String?> resolveExecutable() async {
    final cached = _resolvedExecutable;
    if (cached != null) return cached;

    final explicit = executable;
    if (explicit != null && explicit.isNotEmpty) {
      final found = await _resolveExplicit(explicit);
      if (found != null) {
        _resolvedExecutable = found;
        return found;
      }
      return null;
    }

    final envPath = Platform.environment['PATH'] ?? '';
    final separator = Platform.isWindows ? ';' : ':';
    final dirs = <String>[
      ...executableSearchDirectories,
      ...envPath.split(separator).where((d) => d.trim().isNotEmpty),
    ];

    for (final dir in dirs) {
      for (final name in defaultGitExecutableNames) {
        final candidate = p.join(dir, name);
        if (await _isExecutableFile(candidate)) {
          _resolvedExecutable = candidate;
          return candidate;
        }
      }
    }
    return null;
  }

  Future<String?> _resolveExplicit(String explicit) async {
    if (explicit.contains('/') || explicit.contains(r'\')) {
      return (await _isExecutableFile(explicit)) ? explicit : null;
    }
    final envPath = Platform.environment['PATH'] ?? '';
    final separator = Platform.isWindows ? ';' : ':';
    for (final dir in <String>[...executableSearchDirectories, ...envPath.split(separator)]) {
      if (dir.trim().isEmpty) continue;
      final candidate = p.join(dir, explicit);
      if (await _isExecutableFile(candidate)) return candidate;
      if (Platform.isWindows && !explicit.toLowerCase().endsWith('.exe')) {
        final exeCandidate = '$candidate.exe';
        if (await _isExecutableFile(exeCandidate)) return exeCandidate;
      }
    }
    return null;
  }

  Future<bool> _isExecutableFile(String path) async {
    try {
      final stat = await FileStat.stat(path);
      if (stat.type != FileSystemEntityType.file) return false;
      return true;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<String?> version() async {
    final resolved = await resolveExecutable();
    if (resolved == null) return null;
    final result = await execute(
      GitCommandRequest(
        arguments: const <String>['--version'],
        repositoryPath: defaultWorkingDirectory ?? Directory.current.path,
        operation: GitOperationType.version,
        allowFailure: true,
      ),
    );
    if (!result.isSuccess) return null;
    return parseGitVersion(result.stdout);
  }

  /// Detects Git availability, executable path, and parsed version.
  Future<GitEnvironment> detectEnvironment() async {
    final resolved = await resolveExecutable();
    if (resolved == null) {
      return GitEnvironment.missing(
        reason: 'Official system Git executable was not found on PATH.',
      );
    }
    final detectedVersion = await version();
    if (detectedVersion == null) {
      return GitEnvironment.unsupported(
        executablePath: resolved,
        reason: 'Git executable was found but `git --version` failed.',
      );
    }
    return GitEnvironment.installed(
      executablePath: resolved,
      version: detectedVersion,
    );
  }

  /// Parses `git version 2.47.1` (and Windows suffixes such as
  /// `2.47.1.windows.1`) into `2.47.1`.
  static String? parseGitVersion(String output) {
    final regex =
        RegExp(r'git version\s+(\d+)\.(\d+)(?:\.(\d+))?', caseSensitive: false);
    final match = regex.firstMatch(output);
    if (match == null) return null;
    return '${match.group(1)}.${match.group(2)}.${match.group(3) ?? '0'}';
  }

  @override
  Future<GitCommandResult> execute(
    GitCommandRequest request, {
    CancelToken? cancelToken,
  }) async {
    cancelToken?.throwIfCancelled();
    final resolved = await resolveExecutable();
    final git = resolved ?? executable ?? 'git';
    final mergedEnvironment = <String, String>{
      'GIT_TERMINAL_PROMPT': '0',
      'GIT_OPTIONAL_LOCKS': '0',
      ...request.environment,
    };
    final processRequest = ProcessRequest(
      executable: git,
      arguments: request.arguments,
      workingDirectory: request.repositoryPath,
      environment: mergedEnvironment,
    );
    final display = _redactor.redact(processRequest.displayCommand);

    final data = await runner.run(processRequest, cancelToken: cancelToken);
    final result = GitCommandResult(
      exitCode: data.exitCode,
      stdout: _redactor.redact(data.stdout),
      stderr: _redactor.redact(data.stderr),
      elapsed: data.elapsed,
      command: display,
      operation: request.operation,
      remoteName: request.remoteName,
    );

    if (!result.isSuccess && !request.allowFailure) {
      throw GitCommandException(result);
    }
    return result;
  }
}
