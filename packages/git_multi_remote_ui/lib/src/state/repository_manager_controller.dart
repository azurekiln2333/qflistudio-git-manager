/// Controller driving the multi-remote repository manager surface.
library;

import 'package:flutter/foundation.dart';
import 'package:git_multi_remote_core/git_multi_remote_core.dart';

import '../models/command_log_entry.dart';
import '../models/managed_repository.dart';

/// What the manager is currently doing, used by the toolbar and progress bar.
enum ManagerPhase {
  idle,
  loading,
  refreshingStatus,
  fetching,
  pushing,
  syncing;

  bool get isBusy => this != ManagerPhase.idle;
}

/// Holds repository selection, configuration, ahead/behind status, per-remote
/// results, the redacted command log, and the cancellation token.
///
/// Every Git effect goes through the injected [MultiRemoteOrchestrator]; the
/// controller never touches the filesystem or a process directly.
class RepositoryManagerController extends ChangeNotifier {
  RepositoryManagerController({
    required this.orchestrator,
    required this.configStore,
    required List<ManagedRepository> repositories,
    String? initialRepositoryPath,
    DateTime Function()? clock,
    CredentialRedactor? redactor,
    this.maxLogEntries = 500,
  })  : _repositories = List<ManagedRepository>.unmodifiable(repositories),
        _clock = clock ?? DateTime.now,
        _redactor = redactor ?? CredentialRedactor() {
    _selectedKey = _resolveInitialSelection(initialRepositoryPath);
  }

  final MultiRemoteOrchestrator orchestrator;
  final MultiRemoteConfigStore configStore;
  final int maxLogEntries;

  final DateTime Function() _clock;
  final CredentialRedactor _redactor;

  List<ManagedRepository> _repositories;
  String? _selectedKey;

  RepositoryConfig _config = RepositoryConfig();
  List<String> _warnings = const <String>[];
  List<String> _migrationRequiredRemotes = const <String>[];
  final Map<String, RemoteStatus> _statuses = <String, RemoteStatus>{};
  final Map<String, RemoteOperationResult> _results =
      <String, RemoteOperationResult>{};
  final Set<String> _selectedRemoteNames = <String>{};
  final List<CommandLogEntry> _logs = <CommandLogEntry>[];

  ManagerPhase _phase = ManagerPhase.idle;
  String _phaseLabel = '';
  CancelToken? _cancelToken;
  String? _lastError;
  String? _selectedGroupId;
  bool _disposed = false;

  // ---------------------------------------------------------------- accessors

  List<ManagedRepository> get repositories => _repositories;

  ManagedRepository? get selectedRepository {
    final key = _selectedKey;
    if (key == null) return null;
    for (final repo in _repositories) {
      if (repo.key == key) return repo;
    }
    return null;
  }

  RepositoryConfig get config => _config;

  List<String> get warnings => _warnings;

  List<String> get migrationRequiredRemotes => _migrationRequiredRemotes;

  List<RemoteConfig> get remotes => _config.remotes;

  List<RemoteGroup> get groups => _config.groups;

  String? get selectedGroupId => _selectedGroupId;

  ManagerPhase get phase => _phase;

  bool get isBusy => _phase.isBusy;

  String get phaseLabel => _phaseLabel;

  String? get lastError => _lastError;

  List<CommandLogEntry> get logEntries => List<CommandLogEntry>.unmodifiable(_logs);

  Set<String> get selectedRemoteNames => Set<String>.unmodifiable(_selectedRemoteNames);

  /// Remotes currently visible, honouring the selected group filter.
  List<RemoteConfig> get visibleRemotes {
    final groupId = _selectedGroupId;
    if (groupId == null) return _config.remotes;
    final names = _config.remoteNamesInGroup(groupId);
    return _config.remotes
        .where((remote) => names.contains(remote.name))
        .toList(growable: false);
  }

  RemoteStatus? statusFor(String remoteName) => _statuses[remoteName];

  RemoteOperationResult? resultFor(String remoteName) => _results[remoteName];

  /// Ahead/behind row for one mapping, or null when unknown.
  BranchAheadBehind? aheadBehindFor(String remoteName, String localBranch) {
    final status = _statuses[remoteName];
    if (status == null) return null;
    for (final entry in status.branches) {
      if (entry.localBranch == localBranch) return entry;
    }
    return null;
  }

  /// Aggregated outcome counters for the most recent batch.
  OperationSummary get lastSummary => _summary;
  OperationSummary _summary = const OperationSummary.empty();

  /// Replaces the repository list, keeping the selection when still present.
  void updateRepositories(List<ManagedRepository> repositories) {
    _repositories = List<ManagedRepository>.unmodifiable(repositories);
    if (_selectedKey != null &&
        !_repositories.any((repo) => repo.key == _selectedKey)) {
      _selectedKey = _repositories.isEmpty ? null : _repositories.first.key;
    }
    _notify();
  }

  // --------------------------------------------------------------- lifecycle

  /// Initial load: select a repository, read its configuration, then compute
  /// ahead/behind for every configured remote.
  Future<void> initialize() async {
    if (selectedRepository == null) {
      _setPhase(ManagerPhase.idle);
      _notify();
      return;
    }
    await _loadSelected();
  }

  /// Selects [repository], reloading configuration and status.
  Future<void> selectRepository(ManagedRepository repository) async {
    if (_selectedKey == repository.key) return;
    _selectedKey = repository.key;
    _statuses.clear();
    _results.clear();
    _selectedGroupId = null;
    await _loadSelected();
  }

  Future<void> reload() async {
    if (isBusy) return;
    await _loadSelected();
  }

  @override
  void dispose() {
    _disposed = true;
    _cancelToken?.cancel('controller disposed');
    super.dispose();
  }

  void _notify() {
    if (_disposed) return;
    notifyListeners();
  }

  void _setPhase(ManagerPhase phase, [String label = '']) {
    _phase = phase;
    _phaseLabel = label;
  }

  String? _resolveInitialSelection(String? initialRepositoryPath) {
    if (_repositories.isEmpty) return null;
    if (initialRepositoryPath != null) {
      final key = repositorySelectionKey(initialRepositoryPath);
      for (final repo in _repositories) {
        if (repo.key == key) return repo.key;
      }
    }
    return _repositories.first.key;
  }

  Future<void> _loadSelected() async {
    final repository = selectedRepository;
    if (repository == null) {
      _config = RepositoryConfig();
      _setPhase(ManagerPhase.idle);
      _notify();
      return;
    }

    _lastError = null;
    _setPhase(ManagerPhase.loading, 'Reading ${repository.label}');
    _notify();

    try {
      final load = await configStore.load(repository.path);
      _config = load.config;
      _warnings = load.warnings;
      _migrationRequiredRemotes = load.migrationRequiredRemotes;
      _selectedRemoteNames
        ..clear()
        ..addAll(_config.remotes.map((remote) => remote.name));
      if (_selectedGroupId != null &&
          _config.groupById(_selectedGroupId!) == null) {
        _selectedGroupId = null;
      }
      _appendLog(
        'Loaded ${_config.remotes.length} remote(s) for ${repository.label}',
      );
    } on Object catch (error) {
      _lastError = 'Failed to read configuration: $error';
      _appendLog(_lastError!, level: CommandLogLevel.error);
      _setPhase(ManagerPhase.idle);
      _notify();
      return;
    }

    await _refreshStatusInternal();
  }

  /// Recomputes ahead/behind for every remote of the selected repository.
  Future<void> refreshStatus() async {
    if (isBusy) return;
    await _refreshStatusInternal();
  }

  Future<void> _refreshStatusInternal() async {
    final repository = selectedRepository;
    if (repository == null || _config.remotes.isEmpty) {
      _setPhase(ManagerPhase.idle);
      _notify();
      return;
    }
    _setPhase(ManagerPhase.refreshingStatus, 'Computing ahead/behind');
    _notify();
    try {
      final statuses = await orchestrator.statusAll(repository.path, _config);
      _statuses
        ..clear()
        ..addEntries(statuses.map((s) => MapEntry(s.remoteName, s)));
    } on Object catch (error) {
      _lastError = 'Status failed: $error';
      _appendLog(_lastError!, level: CommandLogLevel.warning);
    }
    _setPhase(ManagerPhase.idle);
    _notify();
  }

  // ------------------------------------------------------------- selection

  void toggleRemoteSelection(String remoteName, bool selected) {
    if (selected) {
      _selectedRemoteNames.add(remoteName);
    } else {
      _selectedRemoteNames.remove(remoteName);
    }
    _notify();
  }

  void selectAllVisibleRemotes() {
    for (final remote in visibleRemotes) {
      _selectedRemoteNames.add(remote.name);
    }
    _notify();
  }

  void clearRemoteSelection() {
    for (final remote in visibleRemotes) {
      _selectedRemoteNames.remove(remote.name);
    }
    _notify();
  }

  /// Selects a group filter, or clears it with null.
  ///
  /// Switching groups narrows the selection to the visible remotes so a hidden
  /// remote can never be pushed or fetched by accident.
  void selectGroup(String? groupId) {
    _selectedGroupId = groupId;
    if (groupId == null) {
      _notify();
      return;
    }
    final group = _config.groupById(groupId);
    if (group == null) {
      _notify();
      return;
    }
    final names = _config.remoteNamesInGroup(groupId);
    _selectedRemoteNames
      ..clear()
      ..addAll(
        _config.remotes
            .where((remote) => names.contains(remote.name))
            .map((remote) => remote.name),
      );
    _notify();
  }

  List<RemoteConfig> _remotesForNames(Iterable<String> names) {
    final wanted = names.toSet();
    return _config.remotes
        .where((remote) => wanted.contains(remote.name))
        .toList(growable: false);
  }

  /// Remotes the user may act on: only the visible set when a group filter is
  /// active, never hidden remotes.
  List<RemoteConfig> _selectedVisibleRemotes() {
    final visible = visibleRemotes;
    return visible
        .where((remote) => _selectedRemoteNames.contains(remote.name))
        .toList(growable: false);
  }

  // ------------------------------------------------------------ operations

  Future<void> fetchSelected() async {
    await _runBatch(
      phase: ManagerPhase.fetching,
      label: 'Fetching selected remotes',
      remotes: _selectedVisibleRemotes(),
      operation: GitOperationType.fetch,
      action: (path, remotes, token) =>
          orchestrator.fetchSelected(path, remotes, cancelToken: token),
    );
  }

  Future<void> fetchAll() async {
    await _runBatch(
      phase: ManagerPhase.fetching,
      label: 'Fetching all remotes',
      remotes: _config.remotes,
      operation: GitOperationType.fetch,
      action: (path, remotes, token) => orchestrator.fetchSelected(
        path,
        remotes,
        cancelToken: token,
      ),
    );
  }

  Future<void> pushSelected() async {
    await _runBatch(
      phase: ManagerPhase.pushing,
      label: 'Pushing selected remotes',
      remotes: _selectedVisibleRemotes(),
      operation: GitOperationType.push,
      action: (path, remotes, token) =>
          orchestrator.pushSelected(path, remotes, cancelToken: token),
    );
  }

  Future<void> pushAll() async {
    await _runBatch(
      phase: ManagerPhase.pushing,
      label: 'Pushing all remotes',
      remotes: _config.remotes,
      operation: GitOperationType.push,
      action: (path, remotes, token) =>
          orchestrator.pushSelected(path, remotes, cancelToken: token),
    );
  }

  /// Fetches then pushes every remote that belongs to the selected group.
  Future<void> syncSelectedGroup() async {
    final repository = selectedRepository;
    final groupId = _selectedGroupId;
    if (repository == null || groupId == null || isBusy) return;
    final names = _config.remoteNamesInGroup(groupId);
    if (names.isEmpty) {
      _appendLog('Group "$groupId" has no remotes to sync',
          level: CommandLogLevel.warning);
      _notify();
      return;
    }
    final token = CancelToken();
    _cancelToken = token;
    _setPhase(ManagerPhase.syncing, 'Syncing group $groupId');
    _lastError = null;
    _results.clear();
    _summary = const OperationSummary.empty();
    _appendLog('Sync group "$groupId" started (${names.length} remotes)');
    _notify();

    try {
      final results = await orchestrator.syncGroup(
        repository.path,
        _config,
        groupId: groupId,
        cancelToken: token,
      );
      _recordResults(GitOperationType.sync, results);
    } on OperationCancelledException {
      _appendLog('Sync group cancelled', level: CommandLogLevel.warning);
    } on Object catch (error) {
      _lastError = 'Sync failed: $error';
      _appendLog(_lastError!, level: CommandLogLevel.error);
    } finally {
      _cancelToken = null;
      _summary = _summarise(_results.values);
      _setPhase(ManagerPhase.idle);
      _notify();
      await refreshStatus();
    }
  }

  Future<void> _runBatch({
    required ManagerPhase phase,
    required String label,
    required List<RemoteConfig> remotes,
    required GitOperationType operation,
    required Future<List<RemoteOperationResult>> Function(
      String repositoryPath,
      List<RemoteConfig> remotes,
      CancelToken token,
    ) action,
  }) async {
    final repository = selectedRepository;
    if (repository == null || isBusy) return;
    if (remotes.isEmpty) {
      _appendLog('No remotes selected for ${operation.name}',
          level: CommandLogLevel.warning);
      _notify();
      return;
    }

    final token = CancelToken();
    _cancelToken = token;
    _setPhase(phase, label);
    _lastError = null;
    _results.clear();
    _summary = const OperationSummary.empty();
    _appendLog(
      '$label (${remotes.map((r) => r.name).join(', ')})',
      operation: operation,
    );
    _notify();

    try {
      final results = await action(repository.path, remotes, token);
      _recordResults(operation, results);
    } on OperationCancelledException {
      _appendLog('$label cancelled', level: CommandLogLevel.warning);
    } on Object catch (error) {
      _lastError = '$label failed: $error';
      _appendLog(_lastError!, level: CommandLogLevel.error);
    } finally {
      _cancelToken = null;
      _summary = _summarise(_results.values);
      _setPhase(ManagerPhase.idle);
      _notify();
      await refreshStatus();
    }
  }

  void _recordResults(
    GitOperationType operation,
    List<RemoteOperationResult> results,
  ) {
    for (final result in results) {
      _results[result.remoteName] = result;
      _appendLog(
        _describe(result),
        level: CommandLogLevel.fromStatus(result.status),
        remoteName: result.remoteName,
        operation: operation,
        elapsed: result.elapsed,
      );
    }
    final summary = _summarise(results);
    _appendLog(
      'Finished: ${summary.success} ok, ${summary.failed} failed, '
      '${summary.cancelled} cancelled, ${summary.skipped} skipped',
      level: summary.failed > 0
          ? CommandLogLevel.warning
          : CommandLogLevel.info,
    );
  }

  String _describe(RemoteOperationResult result) {
    final buffer = StringBuffer()
      ..write(result.remoteName)
      ..write(' ')
      ..write(result.operation.name)
      ..write(': ')
      ..write(result.status.name);
    if (result.branches.isNotEmpty) {
      buffer.write(' [${result.branches.join(', ')}]');
    }
    final detail = result.errorMessage ?? result.stderr;
    final firstLine = detail
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .fold<String?>(null, (previous, line) => previous ?? line);
    if (firstLine != null && firstLine.isNotEmpty) {
      buffer.write(' — $firstLine');
    }
    if (result.elapsed > Duration.zero) {
      buffer.write(' (${_formatDuration(result.elapsed)})');
    }
    return buffer.toString();
  }

  static OperationSummary _summarise(Iterable<RemoteOperationResult> results) {
    var success = 0;
    var failed = 0;
    var cancelled = 0;
    var skipped = 0;
    for (final result in results) {
      switch (result.status) {
        case RemoteOperationStatus.success:
          success += 1;
        case RemoteOperationStatus.failed:
          failed += 1;
        case RemoteOperationStatus.cancelled:
          cancelled += 1;
        case RemoteOperationStatus.skipped:
          skipped += 1;
      }
    }
    return OperationSummary(
      success: success,
      failed: failed,
      cancelled: cancelled,
      skipped: skipped,
    );
  }

  static String _formatDuration(Duration duration) {
    if (duration.inSeconds >= 1) {
      return '${(duration.inMilliseconds / 1000).toStringAsFixed(1)}s';
    }
    return '${duration.inMilliseconds}ms';
  }

  /// Requests cancellation of the running batch. Idempotent.
  void cancelCurrent() {
    final token = _cancelToken;
    if (token == null || token.isCancelled) return;
    token.cancel('cancelled from toolbar');
    _appendLog('Cancellation requested', level: CommandLogLevel.warning);
    _notify();
  }

  // ---------------------------------------------------- remote configuration

  /// Adds or updates one remote and persists the namespaced configuration.
  ///
  /// Native Git is updated first. A non-zero Git exit is reported and the
  /// namespaced configuration is left untouched, so the saved state can never
  /// claim a remote that Git does not have.
  ///
  /// Returns an error message, or null on success.
  Future<String?> saveRemote(RemoteConfig remote, {String? previousName}) async {
    final repository = selectedRepository;
    if (repository == null) return 'No repository selected.';
    if (remote.name.trim().isEmpty) return 'Remote name must not be empty.';
    if (remote.url.trim().isEmpty) return 'Remote URL must not be empty.';
    if (MultiRemoteConfigStore.urlContainsCredentials(remote.url)) {
      return 'Remote URL must not contain credentials. Use the credential vault.';
    }

    RemoteConfig? original;
    for (final existing in _config.remotes) {
      if (existing.name == previousName) {
        original = existing;
        break;
      }
    }
    final others = _config.remotes
        .where((existing) => existing.name != previousName)
        .toList(growable: false);
    if (others.any((existing) => existing.name == remote.name)) {
      return 'A remote named "${remote.name}" already exists.';
    }

    try {
      if (previousName != null && previousName != remote.name) {
        final rename = await orchestrator.backend.execute(
          GitCommandRequest(
            arguments: <String>['remote', 'rename', previousName, remote.name],
            repositoryPath: repository.path,
            operation: GitOperationType.other,
            remoteName: remote.name,
            allowFailure: true,
          ),
        );
        if (!rename.isSuccess) {
          return 'Could not rename remote "$previousName": '
              '${rename.primaryMessage}';
        }
      }

      if (original == null) {
        final added = await orchestrator.backend.execute(
          GitCommandRequest(
            arguments: <String>['remote', 'add', remote.name, remote.url],
            repositoryPath: repository.path,
            operation: GitOperationType.other,
            remoteName: remote.name,
            allowFailure: true,
          ),
        );
        if (!added.isSuccess) {
          return 'Could not add remote "${remote.name}": '
              '${added.primaryMessage}';
        }
      } else if (original.url != remote.url) {
        await orchestrator.setRemoteUrl(
          repository.path,
          name: remote.name,
          url: remote.url,
        );
      }

      final updated = <RemoteConfig>[
        for (final existing in _config.remotes)
          if (existing.name != previousName) existing,
        remote,
      ];
      final groups = _renameInGroups(previousName, remote.name);
      final saved = _config.copyWith(remotes: updated, groups: groups);
      await configStore.save(repository.path, saved);
      _config = saved;

      if (previousName != null && previousName != remote.name) {
        if (_selectedRemoteNames.remove(previousName)) {
          _selectedRemoteNames.add(remote.name);
        }
      } else {
        _selectedRemoteNames.add(remote.name);
      }

      _appendLog(
        previousName == null
            ? 'Saved remote "${remote.name}"'
            : 'Renamed remote "$previousName" to "${remote.name}"',
      );
      _notify();
      await refreshStatus();
      return null;
    } on ConfigSecurityException catch (error) {
      return error.message;
    } on GitCommandException catch (error) {
      return error.message;
    } on Object catch (error) {
      return 'Could not save remote: $error';
    }
  }

  /// Rewrites group membership after a remote rename.
  List<RemoteGroup> _renameInGroups(String? previousName, String newName) {
    if (previousName == null || previousName == newName) return _config.groups;
    return <RemoteGroup>[
      for (final group in _config.groups)
        group.copyWith(
          remoteNames: group.remoteNames
              .map((name) => name == previousName ? newName : name)
              .toList(growable: false),
        ),
    ];
  }

  /// Replaces one group's membership, or adds it when [groupId] is new.
  ///
  /// Returns an error message, or null on success.
  Future<String?> saveGroupMembership(
    String groupId,
    List<String> remoteNames,
  ) async {
    final repository = selectedRepository;
    if (repository == null) return 'No repository selected.';
    final id = groupId.trim();
    if (id.isEmpty) return 'Group id must not be empty.';

    final known = _config.remotes.map((remote) => remote.name).toSet();
    final unknown = remoteNames.where((name) => !known.contains(name));
    if (unknown.isNotEmpty) {
      return 'Unknown remote(s): ${unknown.join(', ')}';
    }
    final members = List<String>.unmodifiable(remoteNames.toSet().toList());

    final existing = _config.groupById(id);
    final groups = <RemoteGroup>[
      for (final group in _config.groups)
        if (group.id == id)
          group.copyWith(remoteNames: members)
        else
          group,
      if (existing == null) RemoteGroup(id: id, remoteNames: members),
    ];

    // Keep per-remote group tags consistent with the new membership.
    final remotes = <RemoteConfig>[
      for (final remote in _config.remotes)
        remote.copyWith(
          groups: <String>{
            for (final tag in remote.groups)
              if (tag != id) tag,
            if (members.contains(remote.name)) id,
          }.toList(growable: false),
        ),
    ];

    try {
      final saved = _config.copyWith(remotes: remotes, groups: groups);
      await configStore.save(repository.path, saved);
      _config = saved;
      _appendLog('Saved group "$id" (${members.length} remotes)');
      _notify();
      return null;
    } on Object catch (error) {
      return 'Could not save group: $error';
    }
  }

  /// Deletes one group from the namespaced configuration.
  ///
  /// Only the group entry is removed; native Git remotes and their URLs are
  /// untouched.
  Future<String?> deleteGroup(String groupId) async {
    final repository = selectedRepository;
    if (repository == null) return 'No repository selected.';
    if (_config.groupById(groupId) == null) {
      return 'No group named "$groupId".';
    }
    final groups = _config.groups
        .where((group) => group.id != groupId)
        .toList(growable: false);
    final remotes = <RemoteConfig>[
      for (final remote in _config.remotes)
        remote.copyWith(
          groups: remote.groups
              .where((tag) => tag != groupId)
              .toList(growable: false),
        ),
    ];
    try {
      final saved = _config.copyWith(remotes: remotes, groups: groups);
      await configStore.save(repository.path, saved);
      _config = saved;
      if (_selectedGroupId == groupId) _selectedGroupId = null;
      _appendLog('Deleted group "$groupId"');
      _notify();
      return null;
    } on Object catch (error) {
      return 'Could not delete group: $error';
    }
  }

  /// Creates a remote group with the supplied membership.
  Future<String?> saveGroup(RemoteGroup group) async {
    final repository = selectedRepository;
    if (repository == null) return 'No repository selected.';
    final id = group.id.trim();
    if (id.isEmpty) return 'Group id must not be empty.';
    if (_config.groups.any((existing) => existing.id == id)) {
      return 'A group named "$id" already exists.';
    }
    try {
      final saved = _config.copyWith(
        groups: <RemoteGroup>[..._config.groups, group.copyWith(id: id)],
      );
      await configStore.save(repository.path, saved);
      _config = saved;
      _appendLog('Created group "$id"');
      _notify();
      return null;
    } on Object catch (error) {
      return 'Could not save group: $error';
    }
  }

  void _appendLog(
    String message, {
    CommandLogLevel level = CommandLogLevel.info,
    String? remoteName,
    GitOperationType? operation,
    Duration? elapsed,
  }) {
    _logs.add(
      CommandLogEntry(
        timestamp: _clock(),
        message: _redactor.redact(message),
        level: level,
        remoteName: remoteName,
        operation: operation,
        elapsed: elapsed,
      ),
    );
    if (_logs.length > maxLogEntries) {
      _logs.removeRange(0, _logs.length - maxLogEntries);
    }
  }

  /// Clears only the in-memory log view.
  void clearLog() {
    _logs.clear();
    _notify();
  }
}

/// Success/failure counters for one batch operation.
class OperationSummary {
  const OperationSummary({
    required this.success,
    required this.failed,
    required this.cancelled,
    required this.skipped,
  });

  const OperationSummary.empty()
      : success = 0,
        failed = 0,
        cancelled = 0,
        skipped = 0;

  final int success;
  final int failed;
  final int cancelled;
  final int skipped;

  int get total => success + failed + cancelled + skipped;

  bool get hasFailures => failed > 0;

  @override
  String toString() =>
      'OperationSummary(ok: $success, failed: $failed, cancelled: $cancelled, skipped: $skipped)';
}
