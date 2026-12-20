import 'dart:io';

import 'package:git_manager_app/app_wiring.dart';
import 'package:git_manager_app/platform/directory_picker.dart';
import 'package:git_manager_app/platform/secure_credential_vault.dart';
import 'package:git_manager_app/platform/secure_key_value_store.dart';
import 'package:git_manager_app/shell/environment_probe.dart';
import 'package:git_manager_app/state/repository_registry.dart';
import 'package:git_manager_app/state/workspace_controller.dart';
import 'package:git_multi_remote_core/git_multi_remote_core.dart';

/// Records every executed command and replays canned output.
class FakeGitBackend implements GitBackend {
  FakeGitBackend({
    this.executable = '/usr/bin/git',
    this.versionString = '2.47.1',
  });

  final String? executable;
  final String? versionString;
  final List<GitCommandRequest> requests = <GitCommandRequest>[];
  final List<String> stdoutQueue = <String>[];

  @override
  Future<String?> resolveExecutable() async => executable;

  @override
  Future<String?> version() async => versionString;

  @override
  Future<GitCommandResult> execute(
    GitCommandRequest request, {
    CancelToken? cancelToken,
  }) async {
    requests.add(request);
    final out = stdoutQueue.isEmpty ? '' : stdoutQueue.removeAt(0);
    return GitCommandResult(
      exitCode: 0,
      stdout: out,
      stderr: '',
      elapsed: const Duration(milliseconds: 1),
      command: 'git ${request.arguments.join(' ')}',
      operation: request.operation,
      remoteName: request.remoteName,
    );
  }
}

/// In-memory HTTP client so tests never touch the network.
class FakeInstallerHttpClient implements InstallerHttpClient {
  FakeInstallerHttpClient({
    this.statusCode = 200,
    this.body = const <int>[],
  });

  final int statusCode;
  final List<int> body;

  @override
  Future<HttpDownloadResponse> download(
    Uri uri, {
    CancelToken? cancelToken,
    void Function(int receivedBytes, int? totalBytes)? onProgress,
  }) async {
    onProgress?.call(body.length, body.length);
    return HttpDownloadResponse(
      statusCode: statusCode,
      bytes: body,
      contentLength: body.length,
    );
  }
}

/// Fixed manifest provider so the environment page resolves without network.
class FakeManifestProvider implements InstallerManifestProvider {
  FakeManifestProvider(this.asset);

  final InstallerAsset? asset;

  @override
  Future<InstallerAsset?> assetForCurrentPlatform() async => asset;

  @override
  Future<InstallerAsset?> assetForPlatform(String platformName) async => asset;
}

/// A scripted environment probe for widget tests.
class FakeEnvironmentProbe implements AppEnvironmentProbe {
  FakeEnvironmentProbe(this.results);

  final List<ShellEnvironmentResult> results;
  int calls = 0;

  @override
  Future<ShellEnvironmentResult> recheck() async {
    final index = calls < results.length ? calls : results.length - 1;
    calls += 1;
    return results[index];
  }
}

/// A throwaway directory under the system temp root.
Directory newSandbox(String prefix) =>
    Directory.systemTemp.createTempSync(prefix);

/// Creates a directory that looks like a Git working tree.
Directory createRepository(
  Directory root, {
  String name = 'repo',
  String? gitConfig,
}) {
  final separator = Platform.pathSeparator;
  final repo = Directory('${root.path}$separator$name')
    ..createSync(recursive: true);
  final gitDirectory = Directory('${repo.path}$separator.git')
    ..createSync(recursive: true);
  if (gitConfig != null) {
    File('${gitDirectory.path}${separator}config').writeAsStringSync(gitConfig);
  }
  return repo;
}

/// Builds a workspace controller over [sandbox].
WorkspaceController buildTestController(
  Directory sandbox, {
  GitBackend? backend,
  RepositoryRegistry? initialRegistry,
}) {
  final git = backend ?? FakeGitBackend();
  return WorkspaceController(
    registryStore: RepositoryRegistryStore(directory: sandbox),
    configStoreFactory: (String path) => MultiRemoteConfigStore(),
    orchestrator: MultiRemoteOrchestrator(backend: git),
    initialRegistry: initialRegistry,
  );
}

/// Builds the full shell service bundle over [sandbox] using fakes only.
ShellServices buildTestServices(
  Directory sandbox, {
  List<ShellEnvironmentResult>? probeResults,
  InstallerAsset? asset,
  FakeGitBackend? backend,
  List<String?>? pickerPaths,
  String platformName = 'linux',
}) {
  final git = backend ?? FakeGitBackend();
  final orchestrator = MultiRemoteOrchestrator(backend: git);
  final workspace = WorkspaceController(
    registryStore: RepositoryRegistryStore(directory: sandbox),
    configStoreFactory: (String path) => MultiRemoteConfigStore(),
    orchestrator: orchestrator,
  );
  final installer = OfficialGitInstaller(
    manifestProvider: FakeManifestProvider(asset),
    httpClient: FakeInstallerHttpClient(),
    toolsDirectory: sandbox.path,
  );
  final store = InMemorySecureKeyValueStore();
  return ShellServices(
    probe: FakeEnvironmentProbe(
      probeResults ??
          <ShellEnvironmentResult>[
            const ShellEnvironmentResult.installed(
              executablePath: '/usr/bin/git',
              version: '2.47.1',
            ),
          ],
    ),
    backend: git,
    orchestrator: orchestrator,
    configStore: MultiRemoteConfigStore(),
    credentialVault: SecureStorageCredentialVault(store),
    environmentInstaller: installer,
    workspace: workspace,
    directoryPicker: FixedDirectoryPicker(pickerPaths ?? const <String?>[]),
    platformName: platformName,
  );
}
