import 'dart:io';

import 'package:git_multi_remote_core/git_multi_remote_core.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

/// Runs a real `git` process for fixture setup and assertions.
Future<ProcessResult> _git(List<String> arguments, String workingDirectory) {
  return Process.run(
    'git',
    arguments,
    workingDirectory: workingDirectory,
    environment: const <String, String>{'GIT_TERMINAL_PROMPT': '0'},
  );
}

Future<void> _gitOk(List<String> arguments, String workingDirectory) async {
  final result = await _git(arguments, workingDirectory);
  if (result.exitCode != 0) {
    fail(
      'git ${arguments.join(' ')} failed (${result.exitCode}): ${result.stderr}',
    );
  }
}

void main() {
  late Directory sandbox;
  late String workRepo;
  late String bareOne;
  late String bareTwo;
  late String bareBroken;
  late DesktopGitCliBackend backend;

  setUpAll(() async {
    sandbox = Directory.systemTemp.createTempSync('git-multi-remote-int-');
    workRepo = p.join(sandbox.path, 'work');
    bareOne = p.join(sandbox.path, 'remote-one.git');
    bareTwo = p.join(sandbox.path, 'remote-two.git');
    // Deliberately never created: fetch against it must fail.
    bareBroken = p.join(sandbox.path, 'missing-remote.git');

    Directory(workRepo).createSync(recursive: true);
    await _gitOk(<String>['init', '-q', '--initial-branch=main', workRepo], sandbox.path);
    await _gitOk(<String>['config', 'user.email', 'ci@example.com'], workRepo);
    await _gitOk(<String>['config', 'user.name', 'CI Runner'], workRepo);
    await _gitOk(<String>['config', 'commit.gpgsign', 'false'], workRepo);
    File(p.join(workRepo, 'README.md')).writeAsStringSync('# fixture\n');
    await _gitOk(<String>['add', 'README.md'], workRepo);
    await _gitOk(<String>['commit', '-q', '-m', 'chore: seed fixture'], workRepo);

    await _gitOk(<String>['init', '-q', '--bare', '--initial-branch=main', bareOne], sandbox.path);
    await _gitOk(<String>['init', '-q', '--bare', '--initial-branch=main', bareTwo], sandbox.path);

    backend = DesktopGitCliBackend();
  });

  tearDownAll(() {
    try {
      sandbox.deleteSync(recursive: true);
    } catch (_) {}
  });

  test('detects the real system git version and path', () async {
    final environment = await backend.detectEnvironment();
    expect(environment.isInstalled, isTrue, reason: environment.reason);
    expect(environment.executablePath, isNotNull);
    expect(environment.version, isNotNull);
    expect(environment.meetsMinimumVersion, isTrue);
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('manages multiple remotes on one repository and pushes to all', () async {
    final orchestrator = MultiRemoteOrchestrator(backend: backend);

    await orchestrator.addRemote(workRepo, name: 'origin', url: bareOne);
    await orchestrator.addRemote(workRepo, name: 'backup', url: bareTwo);

    final remotes = await orchestrator.listGitRemotes(workRepo);
    expect(remotes, containsAll(<String>['origin', 'backup']));

    expect(await orchestrator.currentBranch(workRepo), 'main');

    final store = MultiRemoteConfigStore();
    final config = RepositoryConfig(
      remotes: <RemoteConfig>[
        RemoteConfig(
          name: 'origin',
          url: bareOne,
          groups: const <String>['mirror'],
          pushPolicy: PushPolicy.mappedBranchesOnly,
          branchMappings: const <BranchMapping>[
            BranchMapping(localBranch: 'main', remoteBranch: 'main'),
          ],
        ),
        RemoteConfig(
          name: 'backup',
          url: bareTwo,
          groups: const <String>['mirror'],
          pushPolicy: PushPolicy.mappedBranchesOnly,
          branchMappings: const <BranchMapping>[
            BranchMapping(localBranch: 'main', remoteBranch: 'main'),
          ],
        ),
      ],
      groups: const <RemoteGroup>[
        RemoteGroup(id: 'mirror', label: 'Mirrors'),
      ],
    );
    await store.save(workRepo, config);

    final loaded = await store.load(workRepo);
    expect(loaded.migrationRequiredRemotes, isEmpty);
    expect(loaded.config.remotes.length, 2);
    expect(loaded.config.groups.single.id, 'mirror');
    expect(loaded.config.remoteNamesInGroup('mirror'), <String>{'origin', 'backup'});

    final pushResults = await orchestrator.pushAll(workRepo, loaded.config);
    expect(
      pushResults.every((r) => r.status == RemoteOperationStatus.success),
      isTrue,
      reason: pushResults
          .map((r) => '${r.remoteName}: ${r.errorMessage}')
          .join('; '),
    );

    for (final bare in <String>[bareOne, bareTwo]) {
      final refs = await _git(
        <String>['rev-parse', '--verify', 'refs/heads/main'],
        bare,
      );
      expect(refs.exitCode, 0, reason: '$bare is missing main: ${refs.stderr}');
    }
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('concurrent fetch keeps remote tracking refs isolated', () async {
    final orchestrator = MultiRemoteOrchestrator(backend: backend);
    final results = await orchestrator.fetchSelected(
      workRepo,
      const <RemoteConfig>[
        RemoteConfig(name: 'origin', url: 'origin'),
        RemoteConfig(name: 'backup', url: 'backup'),
      ],
    );
    expect(
      results.every((r) => r.status == RemoteOperationStatus.success),
      isTrue,
      reason: results
          .map((r) => '${r.remoteName}: ${r.errorMessage}')
          .join('; '),
    );

    final originHead = await _git(
      <String>['rev-parse', '--verify', 'refs/remotes/origin/main'],
      workRepo,
    );
    final backupHead = await _git(
      <String>['rev-parse', '--verify', 'refs/remotes/backup/main'],
      workRepo,
    );
    expect(originHead.exitCode, 0, reason: originHead.stderr.toString());
    expect(backupHead.exitCode, 0, reason: backupHead.stderr.toString());
    expect(originHead.stdout.trim(), isNotEmpty);
    expect(backupHead.stdout.trim(), isNotEmpty);
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('unreachable remote fails in isolation without breaking peers', () async {
    final orchestrator = MultiRemoteOrchestrator(backend: backend);
    await orchestrator.addRemote(workRepo, name: 'broken', url: bareBroken);

    final results = await orchestrator.fetchSelected(
      workRepo,
      const <RemoteConfig>[
        RemoteConfig(name: 'origin', url: 'origin'),
        RemoteConfig(name: 'backup', url: 'backup'),
        RemoteConfig(name: 'broken', url: 'broken'),
      ],
    );
    final byName = <String, RemoteOperationResult>{
      for (final r in results) r.remoteName: r,
    };
    expect(byName['origin']!.status, RemoteOperationStatus.success);
    expect(byName['backup']!.status, RemoteOperationStatus.success);
    expect(byName['broken']!.status, RemoteOperationStatus.failed);

    // The successful remotes must still have fresh tracking refs.
    final originHead = await _git(
      <String>['rev-parse', '--verify', 'refs/remotes/origin/main'],
      workRepo,
    );
    expect(originHead.exitCode, 0);
    await orchestrator.removeRemote(workRepo, name: 'broken');
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('ahead/behind reflects real divergence', () async {
    final clonePath = p.join(sandbox.path, 'clone');
    await _gitOk(<String>['clone', '-q', bareOne, clonePath], sandbox.path);
    await _gitOk(<String>['config', 'user.email', 'ci@example.com'], clonePath);
    await _gitOk(<String>['config', 'user.name', 'CI Runner'], clonePath);
    await _gitOk(<String>['config', 'commit.gpgsign', 'false'], clonePath);

    File(p.join(clonePath, 'remote-change.txt')).writeAsStringSync('remote\n');
    await _gitOk(<String>['add', '.'], clonePath);
    await _gitOk(<String>['commit', '-q', '-m', 'feat: remote change'], clonePath);
    await _gitOk(<String>['push', '-q', 'origin', 'main'], clonePath);

    File(p.join(workRepo, 'local-change.txt')).writeAsStringSync('local\n');
    await _gitOk(<String>['add', '.'], workRepo);
    await _gitOk(<String>['commit', '-q', '-m', 'feat: local change'], workRepo);
    await _gitOk(<String>['fetch', '-q', 'origin'], workRepo);

    final orchestrator = MultiRemoteOrchestrator(backend: backend);
    final status = await orchestrator.statusForRemote(
      workRepo,
      RemoteConfig(
        name: 'origin',
        url: bareOne,
        branchMappings: const <BranchMapping>[
          BranchMapping(localBranch: 'main', remoteBranch: 'main'),
        ],
      ),
    );
    final branch = status.branches.single;
    expect(branch.ahead, 1);
    expect(branch.behind, 1);
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('cancel token stops a queued real git operation', () async {
    final orchestrator = MultiRemoteOrchestrator(backend: backend);
    final token = CancelToken()..cancel('test');
    final results = await orchestrator.fetchSelected(
      workRepo,
      const <RemoteConfig>[
        RemoteConfig(name: 'origin', url: 'origin'),
      ],
      cancelToken: token,
    );
    expect(results.single.status, RemoteOperationStatus.cancelled);
  });

  test('group sync fetches then pushes only group members', () async {
    final orchestrator = MultiRemoteOrchestrator(backend: backend);
    final store = MultiRemoteConfigStore();
    final config = (await store.load(workRepo)).config;
    final results = await orchestrator.syncGroup(
      workRepo,
      config,
      groupId: 'mirror',
    );
    expect(results.length, 2);
    expect(
      results.every((r) => r.status == RemoteOperationStatus.success),
      isTrue,
      reason: results.map((r) => '${r.remoteName}: ${r.errorMessage}').join('; '),
    );
  }, timeout: const Timeout(Duration(minutes: 3)));
}
