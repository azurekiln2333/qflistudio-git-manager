import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:git_multi_remote_core/git_multi_remote_core.dart';
import 'package:git_multi_remote_ui/git_multi_remote_ui.dart';

import '../support/fakes.dart';

class _ScenarioBackend implements GitBackend {
  _ScenarioBackend({
    this.executable = '/usr/bin/git',
    this.version = '2.47.1',
    Map<String, int>? aheadBehind,
  }) : _aheadBehind = aheadBehind ?? <String, int>{};

  final String? executable;
  final String? version;
  final Map<String, int> _aheadBehind;

  final List<GitCommandRequest> requests = <GitCommandRequest>[];

  @override
  Future<String?> resolveExecutable() async => executable;

  @override
  Future<String?> version() async => version;

  @override
  Future<GitCommandResult> execute(
    GitCommandRequest request, {
    CancelToken? cancelToken,
  }) async {
    requests.add(request);
    cancelToken?.throwIfCancelled();
    final first = request.arguments.first;
    if (first == 'rev-list') {
      final remote = request.arguments.last;
      final ahead = _aheadBehind[remote] ?? 0;
      return GitCommandResult(
        exitCode: 0,
        stdout: '$ahead\t0',
        stderr: '',
        elapsed: const Duration(milliseconds: 3),
        command: 'git ${request.arguments.join(' ')}',
        operation: request.operation,
        remoteName: request.remoteName,
      );
    }
    if (request.arguments.last == '--abbrev-ref') {
      return GitCommandResult(
        exitCode: 0,
        stdout: 'main\n',
        stderr: '',
        elapsed: const Duration(milliseconds: 2),
        command: 'git rev-parse --abbrev-ref HEAD',
        operation: request.operation,
        remoteName: request.remoteName,
      );
    }
    final remote = request.remoteName ?? 'origin';
    if (first == 'fetch' && remote == 'gitee') {
      return GitCommandResult(
        exitCode: 128,
        stdout: '',
        stderr: 'fatal: could not read Username for gitee',
        elapsed: const Duration(milliseconds: 5),
        command: 'git fetch --prune gitee',
        operation: GitOperationType.fetch,
        remoteName: 'gitee',
      );
    }
    return GitCommandResult(
      exitCode: 0,
      stdout: '',
      stderr: '',
      elapsed: const Duration(milliseconds: 4),
      command: 'git ${request.arguments.join(' ')}',
      operation: request.operation,
      remoteName: request.remoteName,
    );
  }
}

RepositoryConfig _config() {
  return const RepositoryConfig(
    remotes: <RemoteConfig>[
      RemoteConfig(
        name: 'origin',
        url: 'https://example.com/origin.git',
        branchMappings: <BranchMapping>[
          BranchMapping(localBranch: 'main', remoteBranch: 'main'),
        ],
      ),
      RemoteConfig(
        name: 'gitee',
        url: 'https://example.com/gitee.git',
        branchMappings: <BranchMapping>[
          BranchMapping(localBranch: 'main', remoteBranch: 'main'),
        ],
      ),
    ],
  );
}

Widget _manager({
  required GitBackend backend,
  RepositoryConfig? config,
  List<ManagedRepository>? repositories,
  MemoryConfigStore? store,
}) {
  final configStore = store ?? MemoryConfigStore(config: config ?? _config());
  return MaterialApp(
    home: RepositoryManagerPage(
      orchestrator: MultiRemoteOrchestrator(backend: backend),
      configStore: configStore,
      repositories: repositories ??
          <ManagedRepository>[
            const ManagedRepository(path: '/work/alpha'),
          ],
    ),
  );
}

void main() {
  group('RepositoryManagerPage', () {
    testWidgets('shows repositories, remote matrix, policies, mappings',
        (tester) async {
      final backend = _ScenarioBackend(
        aheadBehind: <String, int>{'refs/remotes/origin/main': 3},
      );
      await tester.pumpWidget(_manager(backend: backend));
      await tester.pumpAndSettle();

      expect(find.text('alpha'), findsWidgets);
      expect(find.text('origin'), findsOneWidget);
      expect(find.text('gitee'), findsOneWidget);
      expect(find.text('main → main'), findsNWidgets(2));
      expect(find.text('fetch:allHeads'), findsNWidgets(2));
      expect(find.text('push:currentBranchOnly'), findsNWidgets(2));

      final originAhead = tester.widget<Text>(
        find.descendant(
          of: find.byKey(
            const ValueKey<String>('ahead-badge-origin-main-main'),
          ),
          matching: find.text('3'),
        ),
      );
      expect(originAhead.data, '3');
    });

    testWidgets('isolates a failing remote during fetch all', (tester) async {
      final backend = _ScenarioBackend();
      await tester.pumpWidget(_manager(backend: backend));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey<String>('fetch-all')));
      await tester.pumpAndSettle();

      expect(find.textContaining('succeeded'), findsWidgets);
      expect(
        find.textContaining('failed in 0.0s — fatal: could not read Username'),
        findsOneWidget,
      );
      expect(find.textContaining('Command log'), findsOneWidget);
      expect(find.textContaining('origin fetch: success'), findsOneWidget);
      expect(find.textContaining('gitee fetch: failed'), findsOneWidget);
    });

    testWidgets('selected fetch only runs for checked remotes', (tester) async {
      final backend = _ScenarioBackend();
      await tester.pumpWidget(_manager(backend: backend));
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(const ValueKey<String>('remote-checkbox-gitee')),
      );
      await tester.pump();
      await tester.tap(
        find.byKey(const ValueKey<String>('fetch-selected')),
      );
      await tester.pumpAndSettle();

      final fetches = backend.requests
          .where((r) => r.arguments.first == 'fetch')
          .map((r) => r.remoteName)
          .toList(growable: false);
      expect(fetches, <String>['origin']);
    });

    testWidgets('push all honours the disabled policy', (tester) async {
      final backend = _ScenarioBackend();
      await tester.pumpWidget(
        _manager(
          backend: backend,
          config: const RepositoryConfig(
            remotes: <RemoteConfig>[
              RemoteConfig(
                name: 'origin',
                url: 'https://example.com/origin.git',
                branchMappings: <BranchMapping>[
                  BranchMapping(localBranch: 'main', remoteBranch: 'main'),
                ],
              ),
              RemoteConfig(
                name: 'frozen',
                url: 'https://example.com/frozen.git',
                pushPolicy: PushPolicy.disabled,
                branchMappings: <BranchMapping>[
                  BranchMapping(localBranch: 'main', remoteBranch: 'main'),
                ],
              ),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey<String>('push-all')));
      await tester.pumpAndSettle();

      expect(find.textContaining('frozen push: skipped'), findsOneWidget);
      expect(find.textContaining('origin push: success'), findsOneWidget);
    });

    testWidgets('shows migration warnings from the config store',
        (tester) async {
      final backend = _ScenarioBackend();
      await tester.pumpWidget(
        _manager(
          backend: backend,
          store: MemoryConfigStore(
            config: _config(),
            warnings: const <String>[
              'Remote "origin" has credentials embedded in its URL.',
            ],
            migrationRequiredRemotes: const <String>['origin'],
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.textContaining('Migrate credentials out of .git/config: origin'),
        findsOneWidget,
      );
    });

    testWidgets('adds a remote through the editor dialog', (tester) async {
      final backend = _ScenarioBackend();
      final store = MemoryConfigStore(config: _config());
      await tester.pumpWidget(_manager(backend: backend, store: store));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey<String>('add-remote-button')));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const ValueKey<String>('remote-name-field')),
        'backup',
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('remote-url-field')),
        'https://example.com/backup.git',
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('mapping-local-field')),
        'main',
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('mapping-remote-field')),
        'main',
      );
      await tester.tap(find.byKey(const ValueKey<String>('mapping-add-button')));
      await tester.pump();
      await tester.enterText(
        find.byKey(const ValueKey<String>('group-new-field')),
        'backup',
      );
      await tester.tap(find.byKey(const ValueKey<String>('group-add-button')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey<String>('group-chip-backup')));
      await tester.pump();

      await tester.tap(find.byKey(const ValueKey<String>('remote-save-button')));
      await tester.pumpAndSettle();

      expect(find.text('backup'), findsOneWidget);
      expect(store.saved, isNotEmpty);
      expect(store.saved.last.remoteByName('backup'), isNotNull);
    });

    testWidgets('opens the environment surface from the header',
        (tester) async {
      final backend = _ScenarioBackend();
      var invoked = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: RepositoryManagerPage(
            orchestrator: MultiRemoteOrchestrator(backend: backend),
            configStore: MemoryConfigStore(config: _config()),
            repositories: <ManagedRepository>[
              const ManagedRepository(path: '/work/alpha'),
            ],
            onOpenEnvironmentCheck: () => invoked += 1,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(const ValueKey<String>('open-environment-check')),
      );
      await tester.pump();

      expect(invoked, 1);
    });

    testWidgets('shows the empty state when no repository is managed',
        (tester) async {
      var added = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: RepositoryManagerPage(
            orchestrator: MultiRemoteOrchestrator(backend: _ScenarioBackend()),
            configStore: MemoryConfigStore(),
            repositories: const <ManagedRepository>[],
            onAddRepository: () => added += 1,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('No repository selected'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey<String>('empty-add-repository')));
      await tester.pump();
      expect(added, 1);
    });

    testWidgets('selecting a repository reloads its configuration',
        (tester) async {
      final backend = _ScenarioBackend();
      final store = MemoryConfigStore(config: _config());
      await tester.pumpWidget(
        _manager(
          backend: backend,
          store: store,
          repositories: <ManagedRepository>[
            const ManagedRepository(path: '/work/alpha'),
            const ManagedRepository(path: '/work/beta'),
          ],
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('beta'));
      await tester.pumpAndSettle();

      expect(store.loadedPaths, contains('/work/beta'));
      expect(find.text('/work/beta'), findsOneWidget);
    });
  });
}
