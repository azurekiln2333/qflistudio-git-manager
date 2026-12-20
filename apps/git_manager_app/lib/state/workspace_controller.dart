import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:git_multi_remote_core/git_multi_remote_core.dart';

import 'repository_registry.dart';

/// Everything the UI needs for one selected repository.
class RepositorySession {
  RepositorySession({
    required this.path,
    required this.configStore,
    required this.config,
    this.warnings = const <String>[],
    this.migrationRequiredRemotes = const <String>[],
  });

  final String path;
  final MultiRemoteConfigStore configStore;
  final RepositoryConfig config;

  /// Non-fatal load notes, for example a redacted legacy credential URL.
  final List<String> warnings;

  /// Remotes whose `.git/config` URL still carries embedded credentials.
  final List<String> migrationRequiredRemotes;

  bool get hasMigrationRequired => migrationRequiredRemotes.isNotEmpty;
}

/// Observable state of the desktop shell's repository workspace.
class WorkspaceSnapshot {
  const WorkspaceSnapshot({
    this.registry = const RepositoryRegistry(),
    this.session,
    this.groupFilter,
    this.loading = false,
    this.error,
  });

  final RepositoryRegistry registry;

  /// Loaded configuration of the selected repository, when one is selected and
  /// its configuration has been read.
  final RepositorySession? session;

  /// Active remote-group filter applied to the repository list.
  final String? groupFilter;

  final bool loading;
  final String? error;

  WorkspaceSnapshot copyWith({
    RepositoryRegistry? registry,
    RepositorySession? session,
    String? groupFilter,
    bool clearSession = false,
    bool? loading,
    String? error,
    bool clearError = false,
  }) {
    return WorkspaceSnapshot(
      registry: registry ?? this.registry,
      session: clearSession ? null : (session ?? this.session),
      groupFilter: groupFilter ?? this.groupFilter,
      loading: loading ?? this.loading,
      error: clearError ? null : (error ?? this.error),
    );
  }
}

/// Owns repository selection, configuration persistence, and the multi-remote
/// orchestrator for the desktop shell.
///
/// The controller is deliberately free of Flutter imports so the shell wiring
/// and the persistence behaviour are covered by plain unit tests.
class WorkspaceController extends ChangeNotifier {
  WorkspaceController({
    required this.registryStore,
    required this.configStoreFactory,
    required this.orchestrator,
    RepositoryRegistry? initialRegistry,
  }) : _registry = initialRegistry ?? const RepositoryRegistry();

  final RepositoryRegistryStore registryStore;

  /// Creates a config store for a repository path. Injected so tests can use a
  /// temporary directory and production can use `.git/`.
  final MultiRemoteConfigStore Function(String repositoryPath) configStoreFactory;

  final MultiRemoteOrchestrator orchestrator;

  RepositoryRegistry _registry;
  WorkspaceSnapshot _snapshot = const WorkspaceSnapshot();
  final StreamController<WorkspaceSnapshot> _controller =
      StreamController<WorkspaceSnapshot>.broadcast();

  WorkspaceSnapshot get snapshot => _snapshot;

  RepositoryRegistry get registry => _registry;

  Stream<WorkspaceSnapshot> get changes => _controller.stream;

  void _publish(WorkspaceSnapshot next) {
    _snapshot = next;
    if (!_controller.isClosed) {
      _controller.add(next);
    }
    notifyListeners();
  }

  /// Loads the persisted registry and selects the stored repository, if any.
  Future<WorkspaceSnapshot> initialize() async {
    _registry = await registryStore.load();
    _publish(
      WorkspaceSnapshot(
        registry: _registry,
        groupFilter: _snapshot.groupFilter,
      ),
    );
    final selected = _registry.selectedPath;
    if (selected != null) {
      await selectRepository(selected);
    }
    return _snapshot;
  }

  /// Adds a repository, persists the registry, and selects it.
  Future<WorkspaceSnapshot> addRepository(
    RepositoryRegistryEntry entry, {
    bool? caseInsensitive,
  }) async {
    _registry = _registry.addRepository(entry, caseInsensitive: caseInsensitive);
    await registryStore.save(_registry);
    _publish(
      WorkspaceSnapshot(
        registry: _registry,
        session: _snapshot.session,
        groupFilter: _snapshot.groupFilter,
      ),
    );
    return selectRepository(entry.path, caseInsensitive: caseInsensitive);
  }

  /// Removes a repository from the workspace metadata.
  ///
  /// This never deletes files on disk; the checkout stays exactly as it is.
  Future<WorkspaceSnapshot> forgetRepository(
    String path, {
    bool? caseInsensitive,
  }) async {
    final wasSelected = _snapshot.registry.selectedPath != null &&
        repositoryPathKey(_snapshot.registry.selectedPath!,
                caseInsensitive: caseInsensitive) ==
            repositoryPathKey(path, caseInsensitive: caseInsensitive);
    _registry = _registry.removeRepository(path, caseInsensitive: caseInsensitive);
    await registryStore.save(_registry);
    _publish(
      WorkspaceSnapshot(
        registry: _registry,
        session: wasSelected ? null : _snapshot.session,
        groupFilter: _snapshot.groupFilter,
      ),
    );
    return _snapshot;
  }

  /// Selects [path] and loads its multi-remote configuration.
  Future<WorkspaceSnapshot> selectRepository(
    String path, {
    bool? caseInsensitive,
  }) async {
    final selected = _registry.select(path, caseInsensitive: caseInsensitive);
    if (selected.selectedPath == null && !selected.contains(path)) {
      return _snapshot;
    }
    _registry = selected;
    await registryStore.save(_registry);
    _publish(
      WorkspaceSnapshot(
        registry: _registry,
        session: _snapshot.session,
        groupFilter: _snapshot.groupFilter,
        loading: true,
      ),
    );

    final effectivePath = _registry.selectedPath ?? path;
    final store = configStoreFactory(effectivePath);
    try {
      final loaded = await store.load(effectivePath);
      final session = RepositorySession(
        path: effectivePath,
        configStore: store,
        config: loaded.config,
        warnings: loaded.warnings,
        migrationRequiredRemotes: loaded.migrationRequiredRemotes,
      );
      _publish(
        WorkspaceSnapshot(
          registry: _registry,
          session: session,
          groupFilter: _snapshot.groupFilter,
        ),
      );
    } catch (error) {
      _publish(
        WorkspaceSnapshot(
          registry: _registry,
          clearSession: true,
          groupFilter: _snapshot.groupFilter,
          error: 'Failed to load configuration: $error',
        ),
      );
    }
    return _snapshot;
  }

  /// Re-reads configuration for the selected repository.
  Future<WorkspaceSnapshot> reloadSelected() async {
    final path = _snapshot.registry.selectedPath;
    if (path == null) {
      return _snapshot;
    }
    return selectRepository(path);
  }

  /// Persists [config] for the selected repository and publishes the result.
  Future<WorkspaceSnapshot> saveConfig(RepositoryConfig config) async {
    final session = _snapshot.session;
    if (session == null) {
      return _snapshot;
    }
    try {
      await session.configStore.save(session.path, config);
    } on ConfigSecurityException catch (error) {
      _publish(
        WorkspaceSnapshot(
          registry: _registry,
          session: session,
          groupFilter: _snapshot.groupFilter,
          error: error.message,
        ),
      );
      return _snapshot;
    }
    final refreshed = RepositorySession(
      path: session.path,
      configStore: session.configStore,
      config: config,
      warnings: session.warnings,
      migrationRequiredRemotes: session.migrationRequiredRemotes,
    );
    _publish(
      WorkspaceSnapshot(
        registry: _registry,
        session: refreshed,
        groupFilter: _snapshot.groupFilter,
        clearError: true,
      ),
    );
    return _snapshot;
  }

  /// Applies or clears a remote-group filter.
  Future<WorkspaceSnapshot> setGroupFilter(String? groupId) async {
    _publish(
      WorkspaceSnapshot(
        registry: _registry,
        session: _snapshot.session,
        groupFilter: groupId,
        loading: _snapshot.loading,
      ),
    );
    return _snapshot;
  }

  /// Clears the transient error banner.
  void clearError() {
    if (_snapshot.error == null) {
      return;
    }
    _publish(_snapshot.copyWith(clearError: true));
  }

  @override
  void dispose() {
    _controller.close();
    super.dispose();
  }
}
