/// Shared test doubles for the UI package.
///
/// These fakes implement the core contracts only; they never touch a real
/// filesystem, process, or network.
library;

import 'dart:io';

import 'package:git_multi_remote_core/git_multi_remote_core.dart';

/// Backend returning scripted command results and version/path discovery.
class FakeGitBackend implements GitBackend {
  FakeGitBackend({
    this.executable,
    this.reportedVersion,
    List<GitCommandResult> Function(GitCommandRequest request)? respond,
    this.commandDelay = Duration.zero,
  }) : _respond = respond;

  final String? executable;
  final String? reportedVersion;
  final Duration commandDelay;

  final List<GitCommandRequest> requests = <GitCommandRequest>[];
  final List<CancelToken?> tokens = <CancelToken?>[];

  final List<GitCommandResult> Function(GitCommandRequest request)? _respond;

  var _counter = 0;

  @override
  Future<String?> resolveExecutable() async => executable;

  @override
  Future<String?> version() async => reportedVersion;

  @override
  Future<GitCommandResult> execute(
    GitCommandRequest request, {
    CancelToken? cancelToken,
  }) async {
    requests.add(request);
    tokens.add(cancelToken);
    if (commandDelay > Duration.zero) {
      await Future<void>.delayed(commandDelay);
    }
    cancelToken?.throwIfCancelled();
    if (_respond != null) {
      final results = _respond(request);
      if (results.isNotEmpty) {
        _counter += 1;
        return results[(_counter - 1) % results.length];
      }
    }
    return GitCommandResult(
      exitCode: 0,
      stdout: '',
      stderr: '',
      elapsed: const Duration(milliseconds: 5),
      command: 'git ${request.arguments.join(' ')}',
      operation: request.operation,
      remoteName: request.remoteName,
    );
  }
}

/// Backend that never resolves Git, used for missing-environment tests.
class MissingGitBackend implements GitBackend {
  const MissingGitBackend();

  @override
  Future<String?> resolveExecutable() async => null;

  @override
  Future<String?> version() async => null;

  @override
  Future<GitCommandResult> execute(
    GitCommandRequest request, {
    CancelToken? cancelToken,
  }) async {
    throw GitCommandException(
      GitCommandResult(
        exitCode: 127,
        stdout: '',
        stderr: 'git: command not found',
        elapsed: const Duration(milliseconds: 1),
        command: 'git ${request.arguments.join(' ')}',
        operation: request.operation,
        remoteName: request.remoteName,
      ),
    );
  }
}

/// Manifest provider returning a fixed asset for any platform.
class FakeManifestProvider implements InstallerManifestProvider {
  FakeManifestProvider({this.asset, this.platforms = const <String>[]});

  final InstallerAsset? asset;
  final List<String> platforms;
  final List<String> askedPlatforms = <String>[];

  @override
  Future<InstallerAsset?> assetForCurrentPlatform() async {
    askedPlatforms.add('current');
    return asset;
  }

  @override
  Future<InstallerAsset?> assetForPlatform(String platformName) async {
    askedPlatforms.add(platformName);
    return asset;
  }
}

/// HTTP client serving fixed bytes without touching the network.
class FakeInstallerHttpClient implements InstallerHttpClient {
  FakeInstallerHttpClient({
    required this.bytes,
    this.statusCode = 200,
    this.onProgress,
    this.delay = Duration.zero,
  });

  final List<int> bytes;
  final int statusCode;
  final void Function(int received, int? total)? onProgress;
  final Duration delay;
  final List<Uri> requested = <Uri>[];

  @override
  Future<HttpDownloadResponse> download(
    Uri uri, {
    CancelToken? cancelToken,
    void Function(int received, int? total)? onProgress,
  }) async {
    requested.add(uri);
    if (delay > Duration.zero) {
      await Future<void>.delayed(delay);
    }
    cancelToken?.throwIfCancelled();
    onProgress?.call(bytes.length, bytes.length);
    return HttpDownloadResponse(
      statusCode: statusCode,
      bytes: bytes,
      contentLength: bytes.length,
    );
  }
}

/// Config store stub that keeps configuration in memory.
class MemoryConfigStore extends MultiRemoteConfigStore {
  MemoryConfigStore({
    RepositoryConfig? config,
    this.warnings = const <String>[],
    this.migrationRequiredRemotes = const <String>[],
    this.loadError,
  }) : _config = config ?? RepositoryConfig();

  RepositoryConfig _config;
  final List<String> warnings;
  final List<String> migrationRequiredRemotes;
  final Object? loadError;

  final List<RepositoryConfig> saved = <RepositoryConfig>[];
  final List<String> loadedPaths = <String>[];

  @override
  Future<RepositoryConfigLoadResult> load(String repositoryPath) async {
    loadedPaths.add(repositoryPath);
    final error = loadError;
    if (error != null) throw error;
    return RepositoryConfigLoadResult(
      config: _config,
      warnings: warnings,
      migrationRequiredRemotes: migrationRequiredRemotes,
    );
  }

  @override
  Future<void> save(String repositoryPath, RepositoryConfig config) async {
    _config = config;
    saved.add(config);
  }
}

/// Convenience temporary directory factory used by tests needing a real path
/// string only (no filesystem writes are performed by the fakes).
String sampleRepositoryPath([String name = 'repo']) =>
    '${Directory.systemTemp.path}/qfli-git-manager-test-$name';
