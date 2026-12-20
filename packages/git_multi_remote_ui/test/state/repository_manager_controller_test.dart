import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:git_multi_remote_core/git_multi_remote_core.dart';
import 'package:git_multi_remote_ui/git_multi_remote_ui.dart';

import '../support/fakes.dart';

class _ScriptedBackend implements GitBackend {
  _ScriptedBackend(this._handler);

  final GitCommandResult Function(GitCommandRequest request) _handler;
  final List<GitCommandRequest> requests = <GitCommandRequest>[];
  final List<CancelToken?> tokens = <CancelToken?>[];

  @override
  Future<String?> resolveExecutable() async => null;

  @override
  Future<String?> version() async => null;

  @override
  Future<GitCommandResult> execute(
    GitCommandRequest request, {
    CancelToken? cancelToken,
  }) async {
    requests.add(request);
    tokens.add(cancelToken);
    cancelToken?.throwIfCancelled();
    return _handler(request);
  }
}

GitCommandResult _result(
  GitCommandRequest request, {
  int exitCode = 0,
  String stdout = '',
  String stderr = '',
}) {
  return GitCommandResult(
    exitCode: exitCode,
    stdout: stdout,
    stderr: stderr,
    elapsed: const Duration(milliseconds: 12),
    command: 'git ${request.arguments.join(' ')}',
    operation: request.operation,
    remoteName: request.remoteName,
  );
}

RepositoryConfig _twoRemoteConfig() {
  return RepositoryConfig(
    remotes: const <RemoteConfig>[
      RemoteConfig(
        name: 'origin',
        url: 'https://example.com/origin.git',
        groups: <String>['backup'],
        branchMappings: <BranchMapping>[
          BranchMapping(localBranch: 'main', remoteBranch: 'main'),
        ],
      ),
      RemoteConfig(
        name: 'gitee',
        url: 'https://example.com/gitee.git',
        groups: <String>['backup'],
        branchMappings: <BranchMapping>[
          BranchMapping(localBranch: 'main', remoteBranch: 'master'),
        ],
      ),
    ],
    groups: const <RemoteGroup>[
      RemoteGroup(id: 'backup', label: 'Backup', remoteNames: <String>[
        'origin',
        'gitee',
      ]),
    ],
  );
}

void main() {
  group('RepositoryManagerController', () {
    test('loads configuration and computes ahead/behind per remote', () async {
      final backend = _ScriptedBackend((request) {
        if (request.arguments.first == 'rev-list') {
          final left = request.arguments.last;
          final isOrigin = left.contains('origin');
          return _result(
            request,
            stdout: isOrigin ? '3\t1' : '0\t2',
          );
        }
        return _result(request, stdout: 'main');
      });
      final store = MemoryConfigStore(config: _twoRemoteConfig());
      final controller = RepositoryManagerController(
        orchestrator: MultiRemoteOrchestrator(backend: backend),
        configStore: store,
        repositories: const <ManagedRepository>[
          ManagedRepository(path: '/work/alpha'),
        ],
      );
      addTearDown(controller.dispose);

      await controller.initialize();

      expect(controller.config.remotes.length, 2);
      expect(controller.statusFor('origin')!.branches.single.ahead, 3);
      expect(controller.statusFor('origin')!.branches.single.behind, 1);
      expect(controller.statusFor('gitee')!.branches.single.ahead, 0);
      expect(controller.statusFor('gitee')!.branches.single.behind, 2);
      expect(controller.isBusy, isFalse);
    });

    test('isolates one remote failure while keeping the other result',
        () async {
      final backend = _ScriptedBackend((request) {
        if (request.arguments.first == 'fetch') {
          final remote = request.arguments.last;
          if (remote == 'gitee') {
            return _result(
              request,
              exitCode: 128,
              stderr: 'fatal: could not read Username',
            );
          }
          return _result(request, stdout: 'origin/main');
        }
        return _result(request, stdout: '1\t0');
      });
      final store = MemoryConfigStore(config: _twoRemoteConfig());
      final controller = RepositoryManagerController(
        orchestrator: MultiRemoteOrchestrator(backend: backend),
        configStore: store,
        repositories: const <ManagedRepository>[
          ManagedRepository(path: '/work/alpha'),
        ],
      );
      addTearDown(controller.dispose);

      await controller.initialize();
      await controller.fetchAll();

      expect(controller.resultFor('origin')!.status,
          RemoteOperationStatus.success);
      expect(
        controller.resultFor('gitee')!.status,
        RemoteOperationStatus.failed,
      );
      expect(controller.resultFor('gitee')!.errorMessage,
          contains('could not read Username'));
      expect(controller.lastSummary.success, 1);
      expect(controller.lastSummary.failed, 1);
    });

    test('selected fetch only queries the selected remotes', () async {
      final backend = _ScriptedBackend((request) {
        if (request.arguments.first == 'fetch') return _result(request);
        return _result(request, stdout: '0\t0');
      });
      final store = MemoryConfigStore(config: _twoRemoteConfig());
      final controller = RepositoryManagerController(
        orchestrator: MultiRemoteOrchestrator(backend: backend),
        configStore: store,
        repositories: const <ManagedRepository>[
          ManagedRepository(path: '/work/alpha'),
        ],
      );
      addTearDown(controller.dispose);

      await controller.initialize();
      controller.clearRemoteSelection();
      controller.toggleRemoteSelection('gitee', true);
      await controller.fetchSelected();

      final fetches = backend.requests
          .where((r) => r.arguments.first == 'fetch')
          .toList(growable: false);
      expect(fetches.single.arguments.last, 'gitee');
      expect(fetches.single.remoteName, 'gitee');
    });

    test('push respects per-remote policy eligibility', () async {
      final backend = _ScriptedBackend((request) {
        if (request.arguments.last == '--abbrev-ref') {
          return _result(request, stdout: 'main');
        }
        return _result(request);
      });
      final store = MemoryConfigStore(
        config: RepositoryConfig(
          remotes: const <RemoteConfig>[
            RemoteConfig(
              name: 'origin',
              url: 'https://example.com/origin.git',
              branchMappings: <BranchMapping>[
                BranchMapping(localBranch: 'main', remoteBranch: 'main'),
              ],
            ),
            RemoteConfig(
              name: 'disabled',
              url: 'https://example.com/disabled.git',
              pushPolicy: PushPolicy.disabled,
              branchMappings: <BranchMapping>[
                BranchMapping(localBranch: 'main', remoteBranch: 'main'),
              ],
            ),
          ],
        ),
      );
      final controller = RepositoryManagerController(
        orchestrator: MultiRemoteOrchestrator(backend: backend),
        configStore: store,
        repositories: const <ManagedRepository>[
          ManagedRepository(path: '/work/alpha'),
        ],
      );
      addTearDown(controller.dispose);

      await controller.initialize();
      await controller.pushAll();

      final pushes = backend.requests
          .where((r) => r.arguments.first == 'push')
          .toList(growable: false);
      expect(pushes.single.remoteName, 'origin');
      expect(pushes.single.arguments, contains('main:refs/heads/main'));
      expect(controller.resultFor('disabled')!.status,
          RemoteOperationStatus.skipped);
    });

    test('sync group fetches and pushes every member of the group', () async {
      final backend = _ScriptedBackend((request) {
        if (request.arguments.first == 'rev-list') {
          return _result(request, stdout: '0\t0');
        }
        return _result(request, stdout: 'main');
      });
      final store = MemoryConfigStore(config: _twoRemoteConfig());
      final controller = RepositoryManagerController(
        orchestrator: MultiRemoteOrchestrator(backend: backend),
        configStore: store,
        repositories: const <ManagedRepository>[
          ManagedRepository(path: '/work/alpha'),
        ],
      );
      addTearDown(controller.dispose);

      await controller.initialize();
      controller.selectGroup('backup');
      await controller.syncSelectedGroup();

      final operations = backend.requests
          .where((r) =>
              r.arguments.first == 'fetch' || r.arguments.first == 'push')
          .map((r) => r.arguments.first)
          .toList(growable: false);
      expect(operations.where((op) => op == 'fetch').length, 2);
      expect(operations.where((op) => op == 'push').length, 2);
      expect(controller.lastSummary.success, 2);
    });

    test('cancel marks in-flight remotes cancelled and logs it', () async {
      final gate = Completer<GitCommandResult>();
      final backend = _CancellingBackend(gate);
      final store = MemoryConfigStore(config: _twoRemoteConfig());
      final controller = RepositoryManagerController(
        orchestrator: MultiRemoteOrchestrator(backend: backend),
        configStore: store,
        repositories: const <ManagedRepository>[
          ManagedRepository(path: '/work/alpha'),
        ],
      );
      addTearDown(controller.dispose);

      await controller.initialize();
      final future = controller.fetchAll();
      controller.cancelCurrent();
      gate.complete(_result(GitCommandRequest(
        arguments: const <String>['fetch'],
        repositoryPath: '/work/alpha',
      )));
      await future;

      expect(controller.resultFor('origin')!.status,
          RemoteOperationStatus.cancelled);
      expect(controller.resultFor('gitee')!.status,
          RemoteOperationStatus.cancelled);
      expect(
        controller.logEntries.any((entry) =>
            entry.message.contains('Cancellation requested')),
        isTrue,
      );
      expect(controller.isBusy, isFalse);
    });

    test('editor rejections and successful saves are reported', () async {
      final backend = _ScriptedBackend((request) {
        if (request.arguments.first == 'rev-list') {
          return _result(request, stdout: '0\t0');
        }
        return _result(request, stdout: 'main');
      });
      final store = MemoryConfigStore(config: _twoRemoteConfig());
      final controller = RepositoryManagerController(
        orchestrator: MultiRemoteOrchestrator(backend: backend),
        configStore: store,
        repositories: const <ManagedRepository>[
          ManagedRepository(path: '/work/alpha'),
        ],
      );
      addTearDown(controller.dispose);

      await controller.initialize();

      expect(
        await controller.saveRemote(
          const RemoteConfig(name: 'x', url: 'https://u:p@example.com/x.git'),
        ),
        contains('must not contain credentials'),
      );
      expect(
        await controller.saveRemote(
          const RemoteConfig(name: 'origin', url: 'https://example.com/y.git'),
        ),
        contains('already exists'),
      );

      final error = await controller.saveRemote(
        const RemoteConfig(
          name: 'backup',
          url: 'https://example.com/backup.git',
          branchMappings: <BranchMapping>[
            BranchMapping(localBranch: 'main', remoteBranch: 'main'),
          ],
        ),
      );
      expect(error, isNull);
      expect(controller.config.remoteByName('backup'), isNotNull);
      expect(store.saved, isNotEmpty);
    });

    test('logs redacted remote output', () async {
      final redactor = CredentialRedactor()
        ..addSecret('super-secret-token');
      final backend = _ScriptedBackend((request) {
        if (request.arguments.first == 'fetch') {
          return _result(
            request,
            exitCode: 1,
            stderr: 'fatal: token super-secret-token rejected',
          );
        }
        return _result(request, stdout: '0\t0');
      });
      final controller = RepositoryManagerController(
        orchestrator: MultiRemoteOrchestrator(backend: backend),
        configStore: MemoryConfigStore(config: _twoRemoteConfig()),
        repositories: const <ManagedRepository>[
          ManagedRepository(path: '/work/alpha'),
        ],
        redactor: redactor,
      );
      addTearDown(controller.dispose);

      await controller.initialize();
      controller.clearRemoteSelection();
      controller.toggleRemoteSelection('origin', true);
      await controller.fetchSelected();

      final joined = controller.logEntries
          .map((entry) => entry.message)
          .join('\n');
      expect(joined, isNot(contains('super-secret-token')));
      expect(joined, contains('***'));
    });
  });
}

class _CancellingBackend implements GitBackend {
  _CancellingBackend(this.gate);

  final Completer<GitCommandResult> gate;

  @override
  Future<String?> resolveExecutable() async => null;

  @override
  Future<String?> version() async => null;

  @override
  Future<GitCommandResult> execute(
    GitCommandRequest request, {
    CancelToken? cancelToken,
  }) async {
    if (request.arguments.first == 'fetch') {
      if (cancelToken?.isCancelled ?? false) {
        throw OperationCancelledException('cancelled');
      }
      await gate.future;
      if (cancelToken?.isCancelled ?? false) {
        throw OperationCancelledException('cancelled');
      }
    }
    return _result(request, stdout: '0\t0');
  }
}
