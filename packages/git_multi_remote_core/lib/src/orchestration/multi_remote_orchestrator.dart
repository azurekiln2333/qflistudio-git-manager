/// Multi-remote orchestration over a [GitBackend].
library;

import 'dart:convert';

import '../backend/git_backend.dart';
import '../credentials/credential_vault.dart';
import '../models/branch_mapping.dart';
import '../models/remote_config.dart';
import '../models/remote_operation_result.dart';
import '../models/repository_config.dart';
import 'cancel_token.dart';
import 'git_argument_validator.dart';

/// Coordinates fetch/push/sync across configured remotes.
///
/// Every Git invocation validates remote names, branch names, and refspecs
/// first so an option-like or credential-bearing value can never reach Git.
/// Credentials come from the injected [CredentialVault] and are handed to Git
/// through environment-only configuration; they never appear in arguments,
/// `.git/config`, or captured output.
class MultiRemoteOrchestrator {
  MultiRemoteOrchestrator({
    required this.backend,
    this.credentialVault,
  });

  final GitBackend backend;

  /// Optional host-scoped credential source.
  ///
  /// When null, Git uses the system credential helper because no secret is
  /// injected at all.
  final CredentialVault? credentialVault;

  /// Parses `git remote` output into trimmed remote names.
  Future<List<String>> listGitRemotes(
    String repositoryPath, {
    CancelToken? cancelToken,
  }) async {
    final result = await backend.execute(
      GitCommandRequest(
        arguments: const <String>['remote'],
        repositoryPath: repositoryPath,
        operation: GitOperationType.other,
      ),
      cancelToken: cancelToken,
    );
    return result.stdout
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList(growable: false);
  }

  /// Adds a native Git remote after validating the name and URL.
  ///
  /// Credential-bearing URLs are rejected before Git runs.
  Future<GitCommandResult> addRemote(
    String repositoryPath, {
    required String name,
    required String url,
    CancelToken? cancelToken,
  }) {
    GitArgumentValidator.validateRemoteName(name);
    GitArgumentValidator.validateRemoteUrl(url);
    return backend.execute(
      GitCommandRequest(
        arguments: <String>['remote', 'add', name, url],
        repositoryPath: repositoryPath,
        operation: GitOperationType.other,
        remoteName: name,
      ),
      cancelToken: cancelToken,
    );
  }

  /// Updates a native Git remote URL after the same validation.
  Future<GitCommandResult> setRemoteUrl(
    String repositoryPath, {
    required String name,
    required String url,
    CancelToken? cancelToken,
  }) {
    GitArgumentValidator.validateRemoteName(name);
    GitArgumentValidator.validateRemoteUrl(url);
    return backend.execute(
      GitCommandRequest(
        arguments: <String>['remote', 'set-url', name, url],
        repositoryPath: repositoryPath,
        operation: GitOperationType.other,
        remoteName: name,
      ),
      cancelToken: cancelToken,
    );
  }

  /// Removes a native Git remote.
  Future<GitCommandResult> removeRemote(
    String repositoryPath, {
    required String name,
    CancelToken? cancelToken,
  }) {
    GitArgumentValidator.validateRemoteName(name);
    return backend.execute(
      GitCommandRequest(
        arguments: <String>['remote', 'remove', name],
        repositoryPath: repositoryPath,
        operation: GitOperationType.other,
        remoteName: name,
      ),
      cancelToken: cancelToken,
    );
  }

  /// Reads the configured URL of [remoteName] as Git actually stores it.
  Future<String?> remoteUrl(
    String repositoryPath,
    String remoteName, {
    CancelToken? cancelToken,
  }) async {
    GitArgumentValidator.validateRemoteName(remoteName);
    final result = await backend.execute(
      GitCommandRequest(
        arguments: <String>['remote', 'get-url', remoteName],
        repositoryPath: repositoryPath,
        operation: GitOperationType.other,
        remoteName: remoteName,
        allowFailure: true,
      ),
      cancelToken: cancelToken,
    );
    if (!result.isSuccess) return null;
    final url = result.stdout.trim();
    return url.isEmpty ? null : url;
  }

  /// Current checked-out branch name (`HEAD` when detached).
  Future<String> currentBranch(
    String repositoryPath, {
    CancelToken? cancelToken,
  }) async {
    final result = await backend.execute(
      GitCommandRequest(
        arguments: const <String>['rev-parse', '--abbrev-ref', 'HEAD'],
        repositoryPath: repositoryPath,
        operation: GitOperationType.status,
      ),
      cancelToken: cancelToken,
    );
    return result.stdout.trim();
  }

  /// Lists local branches.
  Future<List<String>> localBranches(
    String repositoryPath, {
    CancelToken? cancelToken,
  }) async {
    final result = await backend.execute(
      GitCommandRequest(
        arguments: const <String>[
          'for-each-ref',
          '--format=%(refname:short)',
          'refs/heads',
        ],
        repositoryPath: repositoryPath,
        operation: GitOperationType.status,
      ),
      cancelToken: cancelToken,
    );
    return result.stdout
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList(growable: false);
  }

  /// Fetch from a subset of remotes concurrently, isolating ref namespaces.
  ///
  /// Mapped remotes use `git fetch --no-write-fetch-head <remote> <refspec>...`
  /// so concurrent fetches never contend for a single `FETCH_HEAD`, and one
  /// remote can never overwrite another remote's tracking refs. Pruning is not
  /// implied; callers that want pruning opt in explicitly.
  Future<List<RemoteOperationResult>> fetchSelected(
    String repositoryPath,
    Iterable<RemoteConfig> remotes, {
    CancelToken? cancelToken,
    bool prune = false,
  }) {
    final list = remotes.toList(growable: false);
    final futures = list.map(
      (remote) => _guarded(
        operation: GitOperationType.fetch,
        remoteName: remote.name,
        cancelToken: cancelToken,
        action: (token) =>
            _fetchRemote(repositoryPath, remote, token, prune: prune),
      ),
    );
    return Future.wait(futures);
  }

  /// Fetches all configured remotes concurrently.
  Future<List<RemoteOperationResult>> fetchAll(
    String repositoryPath,
    RepositoryConfig config, {
    CancelToken? cancelToken,
    bool prune = false,
  }) {
    return fetchSelected(
      repositoryPath,
      config.remotes,
      cancelToken: cancelToken,
      prune: prune,
    );
  }

  Future<RemoteOperationResult> _fetchRemote(
    String repositoryPath,
    RemoteConfig remote,
    CancelToken? cancelToken, {
    bool prune = false,
  }) async {
    cancelToken?.throwIfCancelled();
    final stopwatch = Stopwatch()..start();
    GitArgumentValidator.validateRemoteName(remote.name);

    final arguments = <String>['fetch', '--no-write-fetch-head'];
    if (prune) arguments.add('--prune');

    if (remote.fetchPolicy == FetchPolicy.mappedBranchesOnly) {
      if (remote.branchMappings.isEmpty) {
        stopwatch.stop();
        return RemoteOperationResult(
          operation: GitOperationType.fetch,
          remoteName: remote.name,
          status: RemoteOperationStatus.skipped,
          elapsed: stopwatch.elapsed,
          branches: const <String>[],
        );
      }
      // Remote first, then refspecs: this is the documented Git order.
      arguments.add(remote.name);
      for (final mapping in remote.branchMappings) {
        arguments.add(
          GitArgumentValidator.buildFetchRefspec(
            remote.name,
            mapping.remoteBranch,
          ),
        );
      }
    } else {
      arguments.add(remote.name);
    }

    final auth = await _credentialEnvironment(repositoryPath, remote);
    final result = await backend.execute(
      GitCommandRequest(
        arguments: arguments,
        repositoryPath: repositoryPath,
        operation: GitOperationType.fetch,
        remoteName: remote.name,
        environment: auth.environment,
        secrets: auth.secrets,
      ),
      cancelToken: cancelToken,
    );
    stopwatch.stop();
    return RemoteOperationResult(
      operation: GitOperationType.fetch,
      remoteName: remote.name,
      status: result.isSuccess
          ? RemoteOperationStatus.success
          : RemoteOperationStatus.failed,
      elapsed: stopwatch.elapsed,
      exitCode: result.exitCode,
      stdout: result.stdout,
      stderr: result.stderr,
      errorMessage: result.isSuccess ? null : result.primaryMessage,
      branches: _branchesFromOutput(result.stdout),
      commands: <String>[result.command],
    );
  }

  /// Pushes a subset of remotes concurrently according to their push policy.
  Future<List<RemoteOperationResult>> pushSelected(
    String repositoryPath,
    Iterable<RemoteConfig> remotes, {
    CancelToken? cancelToken,
  }) {
    final list = remotes.toList(growable: false);
    final futures = list.map(
      (remote) => _guarded(
        operation: GitOperationType.push,
        remoteName: remote.name,
        cancelToken: cancelToken,
        action: (token) => _pushRemote(repositoryPath, remote, token),
      ),
    );
    return Future.wait(futures);
  }

  /// Pushes all configured remotes concurrently.
  Future<List<RemoteOperationResult>> pushAll(
    String repositoryPath,
    RepositoryConfig config, {
    CancelToken? cancelToken,
  }) {
    return pushSelected(
      repositoryPath,
      config.remotes,
      cancelToken: cancelToken,
    );
  }

  Future<RemoteOperationResult> _pushRemote(
    String repositoryPath,
    RemoteConfig remote,
    CancelToken? cancelToken,
  ) async {
    cancelToken?.throwIfCancelled();
    final stopwatch = Stopwatch()..start();
    GitArgumentValidator.validateRemoteName(remote.name);

    if (remote.pushPolicy == PushPolicy.disabled) {
      stopwatch.stop();
      return RemoteOperationResult(
        operation: GitOperationType.push,
        remoteName: remote.name,
        status: RemoteOperationStatus.skipped,
        elapsed: stopwatch.elapsed,
        branches: const <String>[],
      );
    }

    final eligible = <BranchMapping>[];
    switch (remote.pushPolicy) {
      case PushPolicy.disabled:
        break;
      case PushPolicy.currentBranchOnly:
        final current = await currentBranch(
          repositoryPath,
          cancelToken: cancelToken,
        );
        for (final mapping in remote.branchMappings) {
          if (mapping.localBranch == current) {
            eligible.add(mapping);
            break;
          }
        }
      case PushPolicy.mappedBranchesOnly:
      case PushPolicy.allMappedBranches:
        eligible.addAll(remote.branchMappings);
    }

    if (eligible.isEmpty) {
      stopwatch.stop();
      return RemoteOperationResult(
        operation: GitOperationType.push,
        remoteName: remote.name,
        status: RemoteOperationStatus.skipped,
        elapsed: stopwatch.elapsed,
        branches: const <String>[],
      );
    }

    final localBranches = await this.localBranches(
      repositoryPath,
      cancelToken: cancelToken,
    );
    final pushable = <String>[];
    final branches = <String>[];
    for (final mapping in eligible) {
      // Never build an empty-source refspec (which means delete); skip local
      // branches that do not exist instead.
      if (!localBranches.contains(mapping.localBranch)) continue;
      pushable.add(
        GitArgumentValidator.buildPushRefspec(
          mapping.localBranch,
          mapping.remoteBranch,
        ),
      );
      branches.add(mapping.remoteBranch);
    }

    if (pushable.isEmpty) {
      stopwatch.stop();
      return RemoteOperationResult(
        operation: GitOperationType.push,
        remoteName: remote.name,
        status: RemoteOperationStatus.skipped,
        elapsed: stopwatch.elapsed,
        branches: const <String>[],
      );
    }

    final auth = await _credentialEnvironment(repositoryPath, remote);
    final result = await backend.execute(
      GitCommandRequest(
        arguments: <String>['push', remote.name, ...pushable],
        repositoryPath: repositoryPath,
        operation: GitOperationType.push,
        remoteName: remote.name,
        environment: auth.environment,
        secrets: auth.secrets,
      ),
      cancelToken: cancelToken,
    );
    stopwatch.stop();
    return RemoteOperationResult(
      operation: GitOperationType.push,
      remoteName: remote.name,
      status: result.isSuccess
          ? RemoteOperationStatus.success
          : RemoteOperationStatus.failed,
      elapsed: stopwatch.elapsed,
      exitCode: result.exitCode,
      stdout: result.stdout,
      stderr: result.stderr,
      errorMessage: result.isSuccess ? null : result.primaryMessage,
      branches: branches,
      commands: <String>[result.command],
    );
  }

  /// Fetches and then pushes every remote in [config] that belongs to [groupId].
  Future<List<RemoteOperationResult>> syncGroup(
    String repositoryPath,
    RepositoryConfig config, {
    required String groupId,
    CancelToken? cancelToken,
  }) async {
    final names = config.remoteNamesInGroup(groupId);
    final remotes =
        config.remotes.where((r) => names.contains(r.name)).toList(growable: false);
    final fetchResults = await fetchSelected(
      repositoryPath,
      remotes,
      cancelToken: cancelToken,
    );
    final results = <RemoteOperationResult>[];
    for (final remote in remotes) {
      RemoteOperationResult fetch;
      try {
        fetch = fetchResults.firstWhere((r) => r.remoteName == remote.name);
      } catch (_) {
        fetch = RemoteOperationResult(
          operation: GitOperationType.fetch,
          remoteName: remote.name,
          status: RemoteOperationStatus.failed,
          elapsed: Duration.zero,
          errorMessage: 'Remote fetch result missing.',
        );
      }
      if (fetch.isCancelled) {
        results.add(
          RemoteOperationResult(
            operation: GitOperationType.sync,
            remoteName: remote.name,
            status: RemoteOperationStatus.cancelled,
            elapsed: Duration.zero,
          ),
        );
        continue;
      }
      if (fetch.isFailed) {
        // Failure isolation: keep the fetch failure and never push this remote.
        results.add(
          RemoteOperationResult(
            operation: GitOperationType.sync,
            remoteName: remote.name,
            status: RemoteOperationStatus.failed,
            elapsed: fetch.elapsed,
            exitCode: fetch.exitCode,
            stdout: fetch.stdout,
            stderr: fetch.stderr,
            errorMessage: fetch.errorMessage,
            commands: fetch.commands,
          ),
        );
        continue;
      }
      try {
        results.add(await _pushRemote(repositoryPath, remote, cancelToken));
      } catch (error) {
        results.add(
          RemoteOperationResult(
            operation: GitOperationType.sync,
            remoteName: remote.name,
            status: error is OperationCancelledException
                ? RemoteOperationStatus.cancelled
                : RemoteOperationStatus.failed,
            elapsed: Duration.zero,
            errorMessage: error.toString(),
          ),
        );
      }
    }
    return results;
  }

  /// Computes ahead/behind status for one remote's branch mappings.
  Future<RemoteStatus> statusForRemote(
    String repositoryPath,
    RemoteConfig remote, {
    CancelToken? cancelToken,
  }) async {
    final branches = <BranchAheadBehind>[];
    for (final mapping in remote.branchMappings) {
      branches.add(
        await _aheadBehind(repositoryPath, remote.name, mapping, cancelToken),
      );
    }
    return RemoteStatus(remoteName: remote.name, branches: branches);
  }

  Future<BranchAheadBehind> _aheadBehind(
    String repositoryPath,
    String remoteName,
    BranchMapping mapping,
    CancelToken? cancelToken,
  ) async {
    GitArgumentValidator.validateRemoteName(remoteName);
    GitArgumentValidator.validateBranchName(mapping.localBranch);
    GitArgumentValidator.validateBranchName(mapping.remoteBranch);
    final left = 'refs/heads/${mapping.localBranch}';
    final right = 'refs/remotes/$remoteName/${mapping.remoteBranch}';
    final result = await backend.execute(
      GitCommandRequest(
        arguments: <String>[
          'rev-list',
          '--left-right',
          '--count',
          '$left...$right',
        ],
        repositoryPath: repositoryPath,
        operation: GitOperationType.status,
        remoteName: remoteName,
        allowFailure: true,
      ),
      cancelToken: cancelToken,
    );
    if (!result.isSuccess) {
      final local = await _refExists(repositoryPath, left, cancelToken);
      final remote = await _refExists(repositoryPath, right, cancelToken);
      return BranchAheadBehind(
        localBranch: mapping.localBranch,
        remoteBranch: mapping.remoteBranch,
        ahead: 0,
        behind: 0,
        localHasBranch: local,
        remoteHasBranch: remote,
      );
    }
    final parts = result.stdout.trim().split(RegExp(r'\s+'));
    final ahead = parts.isNotEmpty ? int.tryParse(parts[0]) ?? 0 : 0;
    final behind = parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0;
    return BranchAheadBehind(
      localBranch: mapping.localBranch,
      remoteBranch: mapping.remoteBranch,
      ahead: ahead,
      behind: behind,
    );
  }

  Future<bool> _refExists(
    String repositoryPath,
    String ref,
    CancelToken? cancelToken,
  ) async {
    final result = await backend.execute(
      GitCommandRequest(
        arguments: <String>['rev-parse', '--verify', '--quiet', ref],
        repositoryPath: repositoryPath,
        operation: GitOperationType.status,
        allowFailure: true,
      ),
      cancelToken: cancelToken,
    );
    return result.isSuccess;
  }

  /// Computes ahead/behind for all configured remotes concurrently.
  Future<List<RemoteStatus>> statusAll(
    String repositoryPath,
    RepositoryConfig config, {
    CancelToken? cancelToken,
  }) {
    return Future.wait(
      config.remotes.map(
        (r) => statusForRemote(repositoryPath, r, cancelToken: cancelToken),
      ),
    );
  }

  /// Resolves credentials for [remote] into environment-only Git config.
  ///
  /// Uses `GIT_CONFIG_COUNT`/`GIT_CONFIG_KEY_n`/`GIT_CONFIG_VALUE_n` so the
  /// secret reaches Git through the process environment only. It is never
  /// placed on the command line, written to `.git/config`, or logged; the
  /// secret value is also registered for output redaction.
  Future<_CredentialEnvironment> _credentialEnvironment(
    String repositoryPath,
    RemoteConfig remote,
  ) async {
    final vault = credentialVault;
    if (vault == null) {
      // No vault configured: rely on the system credential helper.
      return const _CredentialEnvironment.empty();
    }
    final url = remote.url.isNotEmpty
        ? remote.url
        : (await remoteUrl(repositoryPath, remote.name)) ?? '';
    final host = credentialHostFromUrl(url);
    if (host.isEmpty || host.startsWith('-')) {
      return const _CredentialEnvironment.empty();
    }
    final GitCredential? credential;
    try {
      credential = await vault.read(
        repositoryId: repositoryPath,
        remoteName: remote.name,
        host: host,
      );
    } catch (_) {
      // A vault failure must not fail the Git operation or leak details.
      return const _CredentialEnvironment.empty();
    }
    if (credential == null) return const _CredentialEnvironment.empty();

    final username = credential.username ?? 'git';
    final password = credential.password;
    if (password == null || password.isEmpty) {
      return const _CredentialEnvironment.empty();
    }

    final token = base64.encode(utf8.encode('$username:$password'));
    final scheme = Uri.tryParse(url)?.scheme ?? 'https';
    final scope = '$scheme://$host';
    return _CredentialEnvironment(
      environment: <String, String>{
        'GIT_CONFIG_COUNT': '1',
        'GIT_CONFIG_KEY_0': 'http.$scope/.extraheader',
        'GIT_CONFIG_VALUE_0': 'Authorization: Basic $token',
      },
      secrets: <String>[password, token],
    );
  }

  /// Wraps a per-remote action so failures and cancellation stay isolated.
  Future<RemoteOperationResult> _guarded({
    required GitOperationType operation,
    required String remoteName,
    required CancelToken? cancelToken,
    required Future<RemoteOperationResult> Function(CancelToken? token) action,
  }) async {
    final stopwatch = Stopwatch()..start();
    if (cancelToken?.isCancelled ?? false) {
      stopwatch.stop();
      return RemoteOperationResult(
        operation: operation,
        remoteName: remoteName,
        status: RemoteOperationStatus.cancelled,
        elapsed: stopwatch.elapsed,
        errorMessage: 'Cancelled before start.',
      );
    }
    try {
      return await action(cancelToken);
    } on OperationCancelledException catch (error) {
      stopwatch.stop();
      return RemoteOperationResult(
        operation: operation,
        remoteName: remoteName,
        status: RemoteOperationStatus.cancelled,
        elapsed: stopwatch.elapsed,
        errorMessage: error.message,
      );
    } on GitCommandException catch (error) {
      stopwatch.stop();
      return RemoteOperationResult(
        operation: operation,
        remoteName: remoteName,
        status: RemoteOperationStatus.failed,
        elapsed: error.result.elapsed,
        exitCode: error.exitCode,
        stdout: error.result.stdout,
        stderr: error.result.stderr,
        errorMessage: error.message,
        commands: <String>[error.result.command],
      );
    } catch (error) {
      stopwatch.stop();
      return RemoteOperationResult(
        operation: operation,
        remoteName: remoteName,
        status: RemoteOperationStatus.failed,
        elapsed: stopwatch.elapsed,
        errorMessage: error.toString(),
      );
    }
  }

  static List<String> _branchesFromOutput(String stdout) {
    final branches = <String>[];
    final regex = RegExp(r'\s->\s*([^\s\[]+)');
    for (final line in stdout.split('\n')) {
      final match = regex.firstMatch(line);
      if (match != null) branches.add(match.group(1)!);
    }
    return branches;
  }
}

/// Environment-only credential material for one remote.
class _CredentialEnvironment {
  const _CredentialEnvironment({
    required this.environment,
    required this.secrets,
  });

  const _CredentialEnvironment.empty()
      : environment = const <String, String>{},
        secrets = const <String>[];

  final Map<String, String> environment;
  final List<String> secrets;
}
