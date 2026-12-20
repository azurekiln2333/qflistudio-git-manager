import 'dart:async';

import 'package:git_multi_remote_core/git_multi_remote_core.dart';
import 'package:test/test.dart';

import '../support/fake_git_backend.dart';

void main() {
  group('CancelToken', () {
    test('starts uncancelled and completes when cancelled', () async {
      final token = CancelToken();
      expect(token.isCancelled, isFalse);
      expect(token.reason, isNull);
      token.cancel('because');
      expect(token.isCancelled, isTrue);
      expect(token.reason, 'because');
      await token.whenCancelled;
    });

    test('cancel is idempotent and keeps first reason', () {
      final token = CancelToken();
      token.cancel('first');
      token.cancel('second');
      expect(token.reason, 'first');
    });

    test('listeners fire once and disposer prevents later calls', () {
      final token = CancelToken();
      var count = 0;
      final dispose = token.onCancel(() => count++);
      dispose();
      token.cancel();
      expect(count, 0);

      final second = CancelToken();
      var fired = 0;
      second.onCancel(() => fired++);
      second.onCancel(() => fired++);
      second.cancel();
      second.cancel();
      expect(fired, 2);
    });

    test('registering after cancellation invokes listener immediately', () {
      final token = CancelToken()..cancel();
      var fired = false;
      token.onCancel(() => fired = true);
      expect(fired, isTrue);
    });

    test('throwIfCancelled throws OperationCancelledException', () {
      final token = CancelToken();
      token.throwIfCancelled();
      token.cancel('stop');
      expect(() => token.throwIfCancelled(), throwsA(isA<OperationCancelledException>()));
    });

    test('listener exceptions do not prevent other listeners', () {
      final token = CancelToken();
      var fired = false;
      token.onCancel(() => throw StateError('boom'));
      token.onCancel(() => fired = true);
      token.cancel();
      expect(fired, isTrue);
    });
  });

  group('MultiRemoteOrchestrator fetch', () {
    test('fetches all remotes concurrently and isolates results', () async {
      final backend = FakeGitBackend();
      final fetchGate = Completer<void>();
      var concurrent = 0;
      var maxConcurrent = 0;
      backend.handlers['fetch'] = (request) async {
        concurrent++;
        if (concurrent > maxConcurrent) maxConcurrent = concurrent;
        await fetchGate.future;
        concurrent--;
        if (request.remoteName == 'broken') {
          throw GitCommandException(
            GitCommandResult(
              exitCode: 128,
              stdout: '',
              stderr: 'fatal: unreachable',
              elapsed: const Duration(milliseconds: 2),
              command: 'git fetch broken',
              operation: GitOperationType.fetch,
              remoteName: 'broken',
            ),
          );
        }
        return okResult(request, stdout: ' * [new branch] main -> origin/main');
      };

      final orchestrator = MultiRemoteOrchestrator(backend: backend);
      final future = orchestrator.fetchAll(
        '/repo',
        RepositoryConfig(
          remotes: const <RemoteConfig>[
            RemoteConfig(name: 'origin', url: 'https://example.com/o.git'),
            RemoteConfig(name: 'gitee', url: 'https://example.com/g.git'),
            RemoteConfig(name: 'broken', url: 'https://example.com/b.git'),
          ],
        ),
      );
      await pumpEventQueue();
      expect(maxConcurrent, greaterThan(1));
      fetchGate.complete();
      final results = await future;

      expect(results.length, 3);
      final byName = <String, RemoteOperationResult>{
        for (final r in results) r.remoteName: r,
      };
      expect(byName['origin']!.status, RemoteOperationStatus.success);
      expect(byName['gitee']!.status, RemoteOperationStatus.success);
      expect(byName['broken']!.status, RemoteOperationStatus.failed);
      expect(byName['origin']!.branches, contains('origin/main'));
      expect(byName['broken']!.errorMessage, contains('unreachable'));
    });

    test('mappedBranchesOnly builds explicit refspecs', () async {
      final backend = FakeGitBackend();
      backend.handlers['fetch'] = (request) async => okResult(request);
      final orchestrator = MultiRemoteOrchestrator(backend: backend);
      await orchestrator.fetchSelected(
        '/repo',
        const <RemoteConfig>[
          RemoteConfig(
            name: 'origin',
            url: 'https://example.com/o.git',
            fetchPolicy: FetchPolicy.mappedBranchesOnly,
            branchMappings: <BranchMapping>[
              BranchMapping(localBranch: 'main', remoteBranch: 'main'),
              BranchMapping(localBranch: 'dev', remoteBranch: 'develop'),
            ],
          ),
        ],
      );
      final call = backend.callsFor('fetch').single;
      expect(call.arguments, contains('--prune'));
      expect(
        call.arguments,
        containsAll(<String>[
          '+refs/heads/main:refs/remotes/origin/main',
          '+refs/heads/develop:refs/remotes/origin/develop',
        ]),
      );
      expect(call.arguments.last, 'origin');
    });

    test('mappedBranchesOnly with no mappings is skipped', () async {
      final backend = FakeGitBackend();
      final orchestrator = MultiRemoteOrchestrator(backend: backend);
      final results = await orchestrator.fetchSelected(
        '/repo',
        const <RemoteConfig>[
          RemoteConfig(
            name: 'origin',
            url: 'https://example.com/o.git',
            fetchPolicy: FetchPolicy.mappedBranchesOnly,
          ),
        ],
      );
      expect(results.single.status, RemoteOperationStatus.skipped);
      expect(backend.callsFor('fetch'), isEmpty);
    });

    test('cancellation before start marks remotes cancelled', () async {
      final backend = FakeGitBackend();
      final token = CancelToken()..cancel('user');
      final orchestrator = MultiRemoteOrchestrator(backend: backend);
      final results = await orchestrator.fetchAll(
        '/repo',
        RepositoryConfig(
          remotes: const <RemoteConfig>[
            RemoteConfig(name: 'origin', url: 'https://example.com/o.git'),
          ],
        ),
        cancelToken: token,
      );
      expect(results.single.status, RemoteOperationStatus.cancelled);
    });

    test('cancellation during fetch maps to cancelled status', () async {
      final backend = FakeGitBackend();
      final gate = Completer<void>();
      backend.gates['fetch'] = gate.future;
      final orchestrator = MultiRemoteOrchestrator(backend: backend);
      final token = CancelToken();
      final future = orchestrator.fetchAll(
        '/repo',
        RepositoryConfig(
          remotes: const <RemoteConfig>[
            RemoteConfig(name: 'origin', url: 'https://example.com/o.git'),
          ],
        ),
        cancelToken: token,
      );
      await pumpEventQueue();
      token.cancel();
      gate.complete();
      final results = await future;
      expect(results.single.status, RemoteOperationStatus.cancelled);
    });
  });

  group('MultiRemoteOrchestrator push', () {
    test('disabled policy is skipped without invoking git', () async {
      final backend = FakeGitBackend();
      final orchestrator = MultiRemoteOrchestrator(backend: backend);
      final results = await orchestrator.pushSelected(
        '/repo',
        const <RemoteConfig>[
          RemoteConfig(
            name: 'origin',
            url: 'https://example.com/o.git',
            pushPolicy: PushPolicy.disabled,
          ),
        ],
      );
      expect(results.single.status, RemoteOperationStatus.skipped);
      expect(backend.callsFor('push'), isEmpty);
    });

    test('currentBranchOnly pushes only the mapped current branch', () async {
      final backend = FakeGitBackend();
      backend.handlers['rev-parse'] = (request) async {
        if (request.arguments.contains('--abbrev-ref')) {
          return okResult(request, stdout: 'dev\n');
        }
        return okResult(request);
      };
      backend.handlers['push'] = (request) async => okResult(request);
      final orchestrator = MultiRemoteOrchestrator(backend: backend);
      final results = await orchestrator.pushSelected(
        '/repo',
        const <RemoteConfig>[
          RemoteConfig(
            name: 'origin',
            url: 'https://example.com/o.git',
            pushPolicy: PushPolicy.currentBranchOnly,
            branchMappings: <BranchMapping>[
              BranchMapping(localBranch: 'main', remoteBranch: 'main'),
              BranchMapping(localBranch: 'dev', remoteBranch: 'develop'),
            ],
          ),
        ],
      );
      expect(results.single.status, RemoteOperationStatus.success);
      final pushCall = backend.callsFor('push').single;
      expect(pushCall.arguments, <String>['push', 'origin', 'dev:refs/heads/develop']);
      expect(results.single.branches, <String>['develop']);
    });

    test('mappedBranchesOnly pushes every mapping', () async {
      final backend = FakeGitBackend();
      backend.handlers['push'] = (request) async => okResult(request);
      final orchestrator = MultiRemoteOrchestrator(backend: backend);
      final results = await orchestrator.pushSelected(
        '/repo',
        const <RemoteConfig>[
          RemoteConfig(
            name: 'origin',
            url: 'https://example.com/o.git',
            pushPolicy: PushPolicy.mappedBranchesOnly,
            branchMappings: <BranchMapping>[
              BranchMapping(localBranch: 'main', remoteBranch: 'main'),
              BranchMapping(localBranch: 'dev', remoteBranch: 'dev'),
            ],
          ),
        ],
      );
      expect(results.single.status, RemoteOperationStatus.success);
      final args = backend.callsFor('push').single.arguments;
      expect(args.where((a) => a.contains(':refs/heads/')).length, 2);
    });

    test('one failing remote does not abort peers', () async {
      final backend = FakeGitBackend();
      backend.handlers['push'] = (request) async {
        if (request.remoteName == 'bad') {
          throw GitCommandException(
            GitCommandResult(
              exitCode: 1,
              stdout: '',
              stderr: 'error: rejected',
              elapsed: const Duration(milliseconds: 1),
              command: 'git push bad',
              operation: GitOperationType.push,
              remoteName: 'bad',
            ),
          );
        }
        return okResult(request);
      };
      final orchestrator = MultiRemoteOrchestrator(backend: backend);
      final results = await orchestrator.pushAll(
        '/repo',
        RepositoryConfig(
          remotes: const <RemoteConfig>[
            RemoteConfig(
              name: 'good',
              url: 'https://example.com/g.git',
              pushPolicy: PushPolicy.mappedBranchesOnly,
              branchMappings: <BranchMapping>[
                BranchMapping(localBranch: 'main', remoteBranch: 'main'),
              ],
            ),
            RemoteConfig(
              name: 'bad',
              url: 'https://example.com/b.git',
              pushPolicy: PushPolicy.mappedBranchesOnly,
              branchMappings: <BranchMapping>[
                BranchMapping(localBranch: 'main', remoteBranch: 'main'),
              ],
            ),
          ],
        ),
      );
      final byName = <String, RemoteOperationResult>{
        for (final r in results) r.remoteName: r,
      };
      expect(byName['good']!.status, RemoteOperationStatus.success);
      expect(byName['bad']!.status, RemoteOperationStatus.failed);
      expect(byName['bad']!.errorMessage, contains('rejected'));
    });

    test('push policy with no mappings is skipped', () async {
      final backend = FakeGitBackend();
      final orchestrator = MultiRemoteOrchestrator(backend: backend);
      final results = await orchestrator.pushSelected(
        '/repo',
        const <RemoteConfig>[
          RemoteConfig(
            name: 'origin',
            url: 'https://example.com/o.git',
            pushPolicy: PushPolicy.mappedBranchesOnly,
          ),
        ],
      );
      expect(results.single.status, RemoteOperationStatus.skipped);
    });
  });

  group('MultiRemoteOrchestrator syncGroup', () {
    test('fetches then pushes only group members', () async {
      final backend = FakeGitBackend();
      backend.handlers['fetch'] = (request) async => okResult(request);
      backend.handlers['push'] = (request) async => okResult(request);
      backend.handlers['rev-parse'] = (request) async {
        if (request.arguments.contains('--abbrev-ref')) {
          return okResult(request, stdout: 'main\n');
        }
        return okResult(request);
      };
      final orchestrator = MultiRemoteOrchestrator(backend: backend);
      final config = RepositoryConfig(
        remotes: const <RemoteConfig>[
          RemoteConfig(
            name: 'origin',
            url: 'https://example.com/o.git',
            groups: <String>['backup'],
            pushPolicy: PushPolicy.currentBranchOnly,
            branchMappings: <BranchMapping>[
              BranchMapping(localBranch: 'main', remoteBranch: 'main'),
            ],
          ),
          RemoteConfig(
            name: 'other',
            url: 'https://example.com/x.git',
            pushPolicy: PushPolicy.currentBranchOnly,
            branchMappings: <BranchMapping>[
              BranchMapping(localBranch: 'main', remoteBranch: 'main'),
            ],
          ),
        ],
      );
      final results = await orchestrator.syncGroup(
        '/repo',
        config,
        groupId: 'backup',
      );
      expect(results.single.remoteName, 'origin');
      expect(results.single.status, RemoteOperationStatus.success);
      expect(backend.callsFor('fetch').single.remoteName, 'origin');
      expect(backend.callsFor('push').single.remoteName, 'origin');
    });

    test('failed fetch blocks push for that remote only', () async {
      final backend = FakeGitBackend();
      backend.handlers['fetch'] = (request) async {
        if (request.remoteName == 'broken') {
          throw GitCommandException(
            GitCommandResult(
              exitCode: 128,
              stdout: '',
              stderr: 'fatal: could not read from remote',
              elapsed: const Duration(milliseconds: 1),
              command: 'git fetch broken',
              operation: GitOperationType.fetch,
            ),
          );
        }
        return okResult(request);
      };
      backend.handlers['push'] = (request) async => okResult(request);
      backend.handlers['rev-parse'] = (request) async => okResult(request, stdout: 'main\n');
      final orchestrator = MultiRemoteOrchestrator(backend: backend);
      final config = RepositoryConfig(
        remotes: const <RemoteConfig>[
          RemoteConfig(
            name: 'ok',
            url: 'https://example.com/o.git',
            groups: <String>['g'],
            pushPolicy: PushPolicy.currentBranchOnly,
            branchMappings: <BranchMapping>[
              BranchMapping(localBranch: 'main', remoteBranch: 'main'),
            ],
          ),
          RemoteConfig(
            name: 'broken',
            url: 'https://example.com/b.git',
            groups: <String>['g'],
            pushPolicy: PushPolicy.currentBranchOnly,
            branchMappings: <BranchMapping>[
              BranchMapping(localBranch: 'main', remoteBranch: 'main'),
            ],
          ),
        ],
      );
      final results = await orchestrator.syncGroup('/repo', config, groupId: 'g');
      final byName = <String, RemoteOperationResult>{
        for (final r in results) r.remoteName: r,
      };
      expect(byName['ok']!.status, RemoteOperationStatus.success);
      expect(byName['broken']!.status, RemoteOperationStatus.failed);
      expect(
        backend.callsFor('push').map((c) => c.remoteName),
        <String>['ok'],
      );
    });
  });

  group('MultiRemoteOrchestrator status', () {
    test('parses ahead/behind counts', () async {
      final backend = FakeGitBackend();
      backend.handlers['rev-list'] = (request) async => okResult(request, stdout: '2\t3\n');
      final orchestrator = MultiRemoteOrchestrator(backend: backend);
      final status = await orchestrator.statusForRemote(
        '/repo',
        const RemoteConfig(
          name: 'origin',
          url: 'https://example.com/o.git',
          branchMappings: <BranchMapping>[
            BranchMapping(localBranch: 'main', remoteBranch: 'main'),
          ],
        ),
      );
      expect(status.branches.single.ahead, 2);
      expect(status.branches.single.behind, 3);
    });

    test('missing refs degrade to zero counts with flags', () async {
      final backend = FakeGitBackend();
      backend.handlers['rev-list'] = (request) async {
        throw GitCommandException(
          GitCommandResult(
            exitCode: 128,
            stdout: '',
            stderr: 'fatal: bad revision',
            elapsed: const Duration(milliseconds: 1),
            command: 'git rev-list',
            operation: GitOperationType.status,
          ),
        );
      };
      backend.handlers['rev-parse'] = (request) async {
        final isRemote = request.arguments.last.contains('refs/remotes');
        if (isRemote) {
          throw GitCommandException(
            GitCommandResult(
              exitCode: 1,
              stdout: '',
              stderr: '',
              elapsed: const Duration(milliseconds: 1),
              command: 'git rev-parse',
              operation: GitOperationType.status,
            ),
          );
        }
        return okResult(request);
      };
      final orchestrator = MultiRemoteOrchestrator(backend: backend);
      final status = await orchestrator.statusForRemote(
        '/repo',
        const RemoteConfig(
          name: 'origin',
          url: 'https://example.com/o.git',
          branchMappings: <BranchMapping>[
            BranchMapping(localBranch: 'main', remoteBranch: 'main'),
          ],
        ),
      );
      final branch = status.branches.single;
      expect(branch.ahead, 0);
      expect(branch.behind, 0);
      expect(branch.localHasBranch, isTrue);
      expect(branch.remoteHasBranch, isFalse);
    });
  });

  group('MultiRemoteOrchestrator remote management', () {
    test('addRemote/setRemoteUrl/removeRemote build expected arguments', () async {
      final backend = FakeGitBackend();
      backend.handlers['remote'] = (request) async => okResult(request);
      final orchestrator = MultiRemoteOrchestrator(backend: backend);
      await orchestrator.addRemote('/repo', name: 'origin', url: 'https://example.com/r.git');
      await orchestrator.setRemoteUrl('/repo', name: 'origin', url: 'https://example.com/s.git');
      await orchestrator.removeRemote('/repo', name: 'origin');
      final calls = backend.callsFor('remote');
      expect(calls[0].arguments, <String>['remote', 'add', 'origin', 'https://example.com/r.git']);
      expect(calls[1].arguments, <String>['remote', 'set-url', 'origin', 'https://example.com/s.git']);
      expect(calls[2].arguments, <String>['remote', 'remove', 'origin']);
      expect(calls.every((c) => c.remoteName == 'origin'), isTrue);
    });

    test('listGitRemotes splits stdout lines', () async {
      final backend = FakeGitBackend();
      backend.handlers['remote'] = (request) async => okResult(request, stdout: 'origin\ngitee\n\n');
      final orchestrator = MultiRemoteOrchestrator(backend: backend);
      expect(await orchestrator.listGitRemotes('/repo'), <String>['origin', 'gitee']);
    });

    test('localBranches returns trimmed branch names', () async {
      final backend = FakeGitBackend();
      backend.handlers['for-each-ref'] = (request) async => okResult(request, stdout: 'main\ndev\n');
      final orchestrator = MultiRemoteOrchestrator(backend: backend);
      expect(await orchestrator.localBranches('/repo'), <String>['main', 'dev']);
    });

    test('currentBranch returns trimmed branch', () async {
      final backend = FakeGitBackend();
      backend.handlers['rev-parse'] = (request) async => okResult(request, stdout: 'feature\n');
      final orchestrator = MultiRemoteOrchestrator(backend: backend);
      expect(await orchestrator.currentBranch('/repo'), 'feature');
    });
  });
}
