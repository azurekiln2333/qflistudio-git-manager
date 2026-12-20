import 'dart:io';

import 'package:flutter/material.dart';
import 'package:git_multi_remote_core/git_multi_remote_core.dart';
import 'package:git_multi_remote_ui/git_multi_remote_ui.dart';

import '../platform/directory_picker.dart';
import '../state/repository_registry.dart';
import '../state/workspace_controller.dart';
import 'app_home.dart';
import 'environment_probe.dart';
import 'environment_views.dart';

/// Services every shell widget needs, independent of who built them.
///
/// Production supplies the real system `git` CLI backend, the OS credential
/// vault, and the official installer; tests supply fakes in the same shape.
class ShellServices {
  const ShellServices({
    required this.probe,
    required this.backend,
    required this.orchestrator,
    required this.configStore,
    required this.credentialVault,
    required this.environmentInstaller,
    required this.workspace,
    required this.directoryPicker,
    this.platformName,
    this.environmentDetector,
    this.installedGitLocator,
    this.isWorkingTree,
  });

  /// Environment probe deciding between the environment page and the manager.
  final AppEnvironmentProbe probe;

  /// Core backend used by the environment page and status queries.
  final GitBackend backend;

  final MultiRemoteOrchestrator orchestrator;
  final MultiRemoteConfigStore configStore;
  final CredentialVault credentialVault;
  final OfficialGitInstaller environmentInstaller;
  final WorkspaceController workspace;
  final DirectoryPicker directoryPicker;

  /// Platform override used by tests; production leaves it null.
  final String? platformName;

  /// Optional environment detector passed through to the UI page.
  final Future<GitEnvironment> Function()? environmentDetector;

  /// Locates the app-managed Git executable after an install or a restart.
  final InstalledGitLocator? installedGitLocator;

  /// Validates a picked folder before it is trusted as a repository.
  final Future<bool> Function(String path)? isWorkingTree;

  String get resolvedPlatformName =>
      platformName ?? currentPlatformDisplayName();
}

/// Thin desktop shell home: environment probe, platform gate, and routing
/// between the environment-check page and the repository manager.
class ShellHome extends StatefulWidget {
  const ShellHome({super.key, required this.services});

  final ShellServices services;

  @override
  State<ShellHome> createState() => _ShellHomeState();
}

class _ShellHomeState extends State<ShellHome> {
  ShellEnvironmentResult? _result;
  Object? _error;
  bool _probing = false;

  @override
  void initState() {
    super.initState();
    widget.services.workspace.addListener(_onWorkspaceChanged);
    widget.services.workspace.initialize();
    _probe();
  }

  @override
  void dispose() {
    widget.services.workspace.removeListener(_onWorkspaceChanged);
    super.dispose();
  }

  void _onWorkspaceChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  Future<void> _probe() async {
    if (_probing) {
      return;
    }
    _probing = true;
    setState(() {
      _result = const ShellEnvironmentResult.unknown();
      _error = null;
    });
    try {
      final next = await widget.services.probe.recheck();
      if (!mounted) {
        return;
      }
      setState(() {
        _result = next;
        _error = null;
      });
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _result = const ShellEnvironmentResult.failed();
        _error = error;
      });
    } finally {
      _probing = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final platform = widget.services.resolvedPlatformName;
    if (!isSupportedDesktopPlatform(platform)) {
      return UnsupportedPlatformView(platformName: platform);
    }

    final result = _result;
    switch (resolveShellRoute(result)) {
      case ShellRoute.probing:
        return const EnvironmentProbeLoadingView();
      case ShellRoute.probeError:
        return EnvironmentProbeErrorView(
          message: _error?.toString() ?? 'Unknown error',
          onRetry: _probe,
        );
      case ShellRoute.environmentCheck:
        return EnvironmentCheckPage(
          backend: widget.services.backend,
          installer: widget.services.environmentInstaller,
          platformLabel: platform,
          initialEnvironment: environmentFromShellResult(result!),
          environmentDetector: widget.services.environmentDetector,
          onInstalled: (GitEnvironment environment) {
            final mapped = toShellEnvironmentResult(environment);
            if (!mounted) {
              return;
            }
            setState(() {
              _result = mapped;
            });
            _promoteManagedGit(environment);
          },
          onBack: _probe,
        );
      case ShellRoute.repositoryManager:
        return _buildRepositorySurface();
    }
  }

  Widget _buildRepositorySurface() {
    final workspace = widget.services.workspace;
    final snapshot = workspace.snapshot;
    final repositories = snapshot.registry.repositories
        .map(
          (entry) => ManagedRepository(
            path: entry.path,
            displayName: entry.displayName,
            group: entry.group,
          ),
        )
        .toList(growable: false);
    return GitMultiRemoteUi(
      backend: widget.services.backend,
      orchestrator: widget.services.orchestrator,
      configStore: widget.services.configStore,
      credentialVault: widget.services.credentialVault,
      repositories: repositories,
      platformLabel: widget.services.resolvedPlatformName,
      environmentInstaller: widget.services.environmentInstaller,
      environmentDetector: widget.services.environmentDetector,
      initialRepositoryPath: snapshot.registry.selectedPath,
      onSelectRepository: (ManagedRepository repository) {
        workspace.selectRepository(repository.path);
      },
      onAddRepository: () {
        _addRepositoryViaPicker();
      },
    );
  }

  Future<void> _addRepositoryViaPicker() async {
    final selected =
        await widget.services.directoryPicker.pickRepositoryDirectory();
    if (selected == null || selected.isEmpty) {
      return;
    }
    final validator = widget.services.isWorkingTree ?? isGitWorkingTree;
    final valid = await validator(selected);
    if (!valid) {
      return;
    }
    await widget.services.workspace.addRepository(
      RepositoryRegistryEntry(path: selected),
    );
  }

  /// Re-runs the probe against whatever executable was just installed.
  Future<void> _promoteManagedGit(GitEnvironment environment) async {
    final executable = environment.executablePath;
    if (executable == null || executable.isEmpty) {
      return;
    }
    final locator = widget.services.installedGitLocator;
    if (locator != null) {
      final direct = await probeBackendFor(
        widget.services.backend,
        executable,
      );
      if (direct.isInstalled && mounted) {
        setState(() {
          _result = toShellEnvironmentResult(direct);
        });
        return;
      }
    }
  }
}

/// Maps a detected [GitEnvironment] onto the shell's route decision.
ShellEnvironmentResult toShellEnvironmentResult(GitEnvironment environment) {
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

/// Maps a shell result back onto a [GitEnvironment] for the environment page.
GitEnvironment? environmentFromShellResult(ShellEnvironmentResult result) {
  switch (result.status) {
    case ShellGitStatus.installed:
      final executable = result.executablePath;
      if (executable == null || executable.isEmpty) {
        return GitEnvironment.unsupported(
          reason: 'Git reported a version but no executable path.',
        );
      }
      return GitEnvironment.installed(
        executablePath: executable,
        version: result.version ?? '0.0.0',
      );
    case ShellGitStatus.missing:
      return GitEnvironment.missing(
        reason: result.message ?? 'Official system Git is not installed.',
      );
    case ShellGitStatus.unsupported:
      return GitEnvironment.unsupported(
        reason: result.message ?? 'Installed Git is not supported.',
      );
    case ShellGitStatus.failed:
      return GitEnvironment.missing(
        reason: result.message ?? 'The environment probe failed.',
      );
    case ShellGitStatus.unknown:
      return null;
  }
}

/// Display name of the desktop platform the process runs on.
String currentPlatformDisplayName() {
  if (Platform.isWindows) return 'windows';
  if (Platform.isMacOS) return 'macos';
  if (Platform.isLinux) return 'linux';
  return Platform.operatingSystem;
}

/// True for the operating systems this desktop shell ships on.
bool isSupportedDesktopPlatform(String platform) {
  return platform == 'windows' || platform == 'linux' || platform == 'macos';
}
