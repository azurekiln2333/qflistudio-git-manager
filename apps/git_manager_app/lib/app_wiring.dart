import 'package:flutter/widgets.dart';
import 'package:git_multi_remote_core/git_multi_remote_core.dart';

import 'app.dart';
import 'platform/app_paths.dart';
import 'platform/desktop_git_environment_probe.dart';
import 'platform/directory_picker.dart';
import 'platform/secure_credential_vault.dart';
import 'platform/secure_key_value_store.dart';
import 'shell/shell_home.dart';
import 'state/repository_registry.dart';
import 'state/workspace_controller.dart';

/// Builds the production object graph: official system `git` CLI backend, the
/// OS credential vault, the official installer, and the shell workspace.
class DesktopShellFactory {
  /// Resolves app paths and returns the wired services.
  static Future<ShellServices> native() async {
    final paths = await AppPaths.resolve();
    await paths.ensureCreated();

    final backend = DesktopGitCliBackend(
      defaultWorkingDirectory: paths.supportDirectory.path,
      executableSearchDirectories: <String>[paths.toolDirectory.path],
    );
    final locator = InstalledGitLocator(
      supportDirectory: paths.supportDirectory,
      toolsDirectory: paths.toolDirectory,
    );
    final vault = SecureStorageCredentialVault(FlutterSecureKeyValueStore());
    final registryStore =
        RepositoryRegistryStore(directory: paths.supportDirectory);
    final orchestrator = MultiRemoteOrchestrator(
      backend: backend,
      credentialVault: vault,
    );
    final workspace = WorkspaceController(
      registryStore: registryStore,
      configStoreFactory: (String path) => MultiRemoteConfigStore(),
      orchestrator: orchestrator,
    );
    final installer = OfficialGitInstaller(
      manifestProvider: OfficialGitManifestProvider(),
      httpClient: const IoInstallerHttpClient(),
      toolsDirectory: paths.toolDirectory.path,
      backend: backend,
    );

    return ShellServices(
      probe: DesktopGitEnvironmentProbe(
        backend: backend,
        installedGitLocator: locator,
      ),
      backend: backend,
      orchestrator: orchestrator,
      configStore: MultiRemoteConfigStore(),
      credentialVault: vault,
      environmentInstaller: installer,
      workspace: workspace,
      directoryPicker: const FileSelectorDirectoryPicker(),
      environmentDetector: backend.detectEnvironment,
      installedGitLocator: locator,
    );
  }
}

/// App dependencies backed by the real desktop services.
class DesktopGitManagerDependencies implements GitManagerAppDependencies {
  DesktopGitManagerDependencies({required this.services});

  final ShellServices services;

  @override
  Widget buildHome() => ShellHome(services: services);

  @override
  void dispose() {
    services.workspace.dispose();
    final provider = services.environmentInstaller.manifestProvider;
    if (provider is OfficialGitManifestProvider) {
      provider.dispose();
    }
  }
}

/// App dependencies used by smoke tests: same widget tree, fake services.
class TestGitManagerDependencies implements GitManagerAppDependencies {
  TestGitManagerDependencies({required this.services, this.homeBuilder});

  final ShellServices services;

  /// Optional override so a smoke test can observe the boot without building
  /// the full page tree.
  final Widget Function()? homeBuilder;

  @override
  Widget buildHome() => homeBuilder?.call() ?? ShellHome(services: services);

  @override
  void dispose() {
    services.workspace.dispose();
  }
}

/// Convenience helper for callers that only have a concrete desktop backend.
Future<GitEnvironment> Function() desktopEnvironmentDetector(
  DesktopGitCliBackend backend,
) {
  return backend.detectEnvironment;
}
