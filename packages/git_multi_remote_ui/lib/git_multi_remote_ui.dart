/// Public entry point for the reusable multi-remote Git management UI.
library;

import 'package:flutter/material.dart';
import 'package:git_multi_remote_core/git_multi_remote_core.dart';

import 'src/models/managed_repository.dart';
import 'src/pages/environment_check_page.dart';
import 'src/pages/repository_manager_page.dart';
import 'src/state/environment_check_controller.dart';
import 'src/state/repository_manager_controller.dart';

export 'src/models/command_log_entry.dart';
export 'src/models/managed_repository.dart';
export 'src/pages/environment_check_page.dart';
export 'src/pages/repository_manager_page.dart';
export 'src/state/environment_check_controller.dart';
export 'src/state/repository_manager_controller.dart';
export 'src/widgets/branch_mapping_editor.dart';
export 'src/widgets/cancel_progress_bar.dart';
export 'src/widgets/group_editor_dialog.dart';
export 'src/widgets/remote_credential_dialog.dart';
export 'src/widgets/remote_operation_toolbar.dart';
export 'src/widgets/remote_status_matrix.dart';
export 'src/widgets/repository_sidebar.dart';
export 'src/widgets/structured_command_log.dart';

/// Which surface the embedding host wants to show.
enum GitManagerSurface {
  /// Multi-repository sidebar with the single-repository remote matrix.
  repositories,

  /// Git environment detection and official install flow.
  environment,
}

/// Embeddable root widget.
///
/// Every service is injected: [GitBackend], [MultiRemoteOrchestrator],
/// [MultiRemoteConfigStore], optional [CredentialVault], and navigation
/// callbacks. The widget never reads app routing, global locators, or the
/// filesystem directly.
class GitMultiRemoteUi extends StatelessWidget {
  const GitMultiRemoteUi({
    super.key,
    required this.backend,
    required this.orchestrator,
    required this.configStore,
    this.credentialVault,
    required this.repositories,
    this.initialRepositoryPath,
    this.initialSurface = GitManagerSurface.repositories,
    this.environmentInstaller,
    this.environmentDetector,
    this.onSelectRepository,
    this.onAddRepository,
    this.onInstalled,
    this.minimumGitVersion = '2.20.0',
    this.platformLabel,
    this.title = 'Git Manager',
  });

  final GitBackend backend;
  final MultiRemoteOrchestrator orchestrator;
  final MultiRemoteConfigStore configStore;

  /// Injected credential vault. The UI never stores secrets itself; the
  /// adapter is supplied by the embedding host.
  final CredentialVault? credentialVault;

  final List<ManagedRepository> repositories;
  final String? initialRepositoryPath;
  final GitManagerSurface initialSurface;

  /// Official installer used by the environment surface. When null the
  /// environment surface is unavailable and only repository management shows.
  final OfficialGitInstaller? environmentInstaller;

  final Future<GitEnvironment> Function()? environmentDetector;

  final ValueChanged<ManagedRepository>? onSelectRepository;
  final VoidCallback? onAddRepository;
  final ValueChanged<GitEnvironment>? onInstalled;

  final String minimumGitVersion;
  final String? platformLabel;
  final String title;

  bool get supportsEnvironmentCheck => environmentInstaller != null;

  @override
  Widget build(BuildContext context) {
    return _GitMultiRemoteUiBody(ui: this);
  }
}

class _GitMultiRemoteUiBody extends StatefulWidget {
  const _GitMultiRemoteUiBody({required this.ui});

  final GitMultiRemoteUi ui;

  @override
  State<_GitMultiRemoteUiBody> createState() => _GitMultiRemoteUiBodyState();
}

class _GitMultiRemoteUiBodyState extends State<_GitMultiRemoteUiBody> {
  late GitManagerSurface _surface;

  @override
  void initState() {
    super.initState();
    final ui = widget.ui;
    _surface = ui.supportsEnvironmentCheck
        ? ui.initialSurface
        : GitManagerSurface.repositories;
  }

  void _showEnvironment() {
    setState(() => _surface = GitManagerSurface.environment);
  }

  void _showRepositories() {
    setState(() => _surface = GitManagerSurface.repositories);
  }

  @override
  Widget build(BuildContext context) {
    final ui = widget.ui;
    switch (_surface) {
      case GitManagerSurface.environment:
        final installer = ui.environmentInstaller;
        if (installer == null) {
          return RepositoryManagerPage(
            orchestrator: ui.orchestrator,
            configStore: ui.configStore,
            repositories: ui.repositories,
            initialRepositoryPath: ui.initialRepositoryPath,
            credentialVault: ui.credentialVault,
            onSelectRepository: ui.onSelectRepository,
            onAddRepository: ui.onAddRepository,
          );
        }
        return EnvironmentCheckPage(
          backend: ui.backend,
          installer: installer,
          platformLabel: ui.platformLabel,
          minimumVersion: ui.minimumGitVersion,
          environmentDetector: ui.environmentDetector,
          onInstalled: ui.onInstalled,
          onBack: _showRepositories,
        );
      case GitManagerSurface.repositories:
        return RepositoryManagerPage(
          orchestrator: ui.orchestrator,
          configStore: ui.configStore,
          repositories: ui.repositories,
          initialRepositoryPath: ui.initialRepositoryPath,
          credentialVault: ui.credentialVault,
          onSelectRepository: ui.onSelectRepository,
          onAddRepository: ui.onAddRepository,
          onOpenEnvironmentCheck:
              ui.supportsEnvironmentCheck ? _showEnvironment : null,
        );
    }
  }
}

/// Convenience: the controller type exposed for hosts that want to react to
/// repository selection without owning page state.
typedef GitMultiRemoteUiController = RepositoryManagerController;

/// Convenience: environment controller type re-exported for hosts.
typedef GitEnvironmentController = EnvironmentCheckController;
