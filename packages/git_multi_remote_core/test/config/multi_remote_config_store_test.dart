import 'dart:io';

import 'package:git_multi_remote_core/git_multi_remote_core.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

Directory _createRepoDir(String prefix) {
  final dir = Directory.systemTemp.createTempSync(prefix);
  Directory(p.join(dir.path, '.git')).createSync(recursive: true);
  return dir;
}

void main() {
  group('MultiRemoteConfigStore save/load', () {
    test('missing config yields empty repository config', () async {
      final repo = _createRepoDir('git-store-empty-');
      addTearDown(() {
        try {
          repo.deleteSync(recursive: true);
        } catch (_) {}
      });
      final store = MultiRemoteConfigStore();
      final result = await store.load(repo.path);
      expect(result.config.remotes, isEmpty);
      expect(result.config.groups, isEmpty);
      expect(result.warnings, isEmpty);
    });

    test('round-trips remotes groups mappings and policies', () async {
      final repo = _createRepoDir('git-store-roundtrip-');
      addTearDown(() {
        try {
          repo.deleteSync(recursive: true);
        } catch (_) {}
      });
      final store = MultiRemoteConfigStore();
      final config = RepositoryConfig(
        remotes: const <RemoteConfig>[
          RemoteConfig(
            name: 'origin',
            url: 'https://github.com/example/repo.git',
            groups: <String>['public'],
            fetchPolicy: FetchPolicy.mappedBranchesOnly,
            pushPolicy: PushPolicy.allMappedBranches,
            branchMappings: <BranchMapping>[
              BranchMapping(localBranch: 'main', remoteBranch: 'main'),
              BranchMapping(localBranch: 'dev', remoteBranch: 'develop'),
            ],
          ),
          RemoteConfig(
            name: 'gitee',
            url: 'https://gitee.com/example/repo.git',
            pushPolicy: PushPolicy.disabled,
          ),
        ],
        groups: const <RemoteGroup>[
          RemoteGroup(id: 'public', label: 'Public', remoteNames: <String>['origin']),
        ],
      );
      await store.save(repo.path, config);

      final reloaded = await store.load(repo.path);
      expect(reloaded.warnings, isEmpty);
      expect(reloaded.config.remotes.length, 2);
      expect(reloaded.config.groups.single.id, 'public');
      final origin = reloaded.config.remoteByName('origin')!;
      expect(origin.fetchPolicy, FetchPolicy.mappedBranchesOnly);
      expect(origin.pushPolicy, PushPolicy.allMappedBranches);
      expect(origin.branchMappings.length, 2);
      expect(reloaded.config.remoteByName('gitee')!.pushPolicy, PushPolicy.disabled);
    });

    test('writes config file inside .git directory', () async {
      final repo = _createRepoDir('git-store-location-');
      addTearDown(() {
        try {
          repo.deleteSync(recursive: true);
        } catch (_) {}
      });
      final store = MultiRemoteConfigStore();
      await store.save(
        repo.path,
        RepositoryConfig(
          remotes: const <RemoteConfig>[
            RemoteConfig(name: 'origin', url: 'https://example.com/r.git'),
          ],
        ),
      );
      final configPath = await store.configPathFor(repo.path);
      expect(p.isWithin(p.join(repo.path, '.git'), configPath), isTrue);
      expect(File(configPath).existsSync(), isTrue);
    });

    test('rejects URLs containing credentials', () async {
      final repo = _createRepoDir('git-store-secure-');
      addTearDown(() {
        try {
          repo.deleteSync(recursive: true);
        } catch (_) {}
      });
      final store = MultiRemoteConfigStore();
      await expectLater(
        store.save(
          repo.path,
          RepositoryConfig(
            remotes: const <RemoteConfig>[
              RemoteConfig(
                name: 'origin',
                url: 'https://user:token@github.com/example/repo.git',
              ),
            ],
          ),
        ),
        throwsA(isA<ConfigSecurityException>()),
      );
      final configPath = await store.configPathFor(repo.path);
      expect(File(configPath).existsSync(), isFalse);
    });

    test('rejects duplicate and empty remote names', () async {
      final repo = _createRepoDir('git-store-names-');
      addTearDown(() {
        try {
          repo.deleteSync(recursive: true);
        } catch (_) {}
      });
      final store = MultiRemoteConfigStore();
      await expectLater(
        store.save(
          repo.path,
          RepositoryConfig(
            remotes: const <RemoteConfig>[
              RemoteConfig(name: 'origin', url: 'https://example.com/a.git'),
              RemoteConfig(name: 'origin', url: 'https://example.com/b.git'),
            ],
          ),
        ),
        throwsA(isA<ConfigSecurityException>()),
      );
      await expectLater(
        store.save(
          repo.path,
          RepositoryConfig(
            remotes: const <RemoteConfig>[
              RemoteConfig(name: '  ', url: 'https://example.com/a.git'),
            ],
          ),
        ),
        throwsA(isA<ConfigSecurityException>()),
      );
    });

    test('corrupt config file reports warning and defaults', () async {
      final repo = _createRepoDir('git-store-corrupt-');
      addTearDown(() {
        try {
          repo.deleteSync(recursive: true);
        } catch (_) {}
      });
      final store = MultiRemoteConfigStore();
      final configPath = await store.configPathFor(repo.path);
      await File(configPath).writeAsString('{not valid json');
      final result = await store.load(repo.path);
      expect(result.warnings.single, contains('Failed to parse'));
      expect(result.config.remotes, isEmpty);
    });

    test('loads native git remotes and redacts embedded credentials', () async {
      final repo = _createRepoDir('git-store-native-');
      addTearDown(() {
        try {
          repo.deleteSync(recursive: true);
        } catch (_) {}
      });
      final gitConfig = File(p.join(repo.path, '.git', 'config'));
      await gitConfig.writeAsString(
        '[core]\n'
        '\trepositoryformatversion = 0\n'
        '[remote "origin"]\n'
        '\turl = https://user:secret@github.com/example/repo.git\n'
        '\tfetch = +refs/heads/*:refs/remotes/origin/*\n'
        '[remote "gitee"]\n'
        '\turl = https://gitee.com/example/repo.git\n',
      );
      final store = MultiRemoteConfigStore();
      final result = await store.load(repo.path);

      expect(result.migrationRequiredRemotes, contains('origin'));
      expect(result.warnings.single, contains('credentials'));
      final origin = result.config.remoteByName('origin')!;
      expect(origin.url, 'https://***@github.com/example/repo.git');
      expect(origin.url, isNot(contains('secret')));
      expect(result.config.remoteByName('gitee')!.url, 'https://gitee.com/example/repo.git');
      expect(await store.listNativeRemotes(repo.path), <String>['origin', 'gitee']);
    });

    test('saved config overrides native URL and re-syncs native remotes', () async {
      final repo = _createRepoDir('git-store-merge-');
      addTearDown(() {
        try {
          repo.deleteSync(recursive: true);
        } catch (_) {}
      });
      final gitConfig = File(p.join(repo.path, '.git', 'config'));
      await gitConfig.writeAsString(
        '[remote "origin"]\n\turl = https://github.com/example/native.git\n'
        '[remote "legacy"]\n\turl = https://example.com/legacy.git\n',
      );
      final store = MultiRemoteConfigStore();
      await store.save(
        repo.path,
        RepositoryConfig(
          remotes: const <RemoteConfig>[
            RemoteConfig(name: 'origin', url: 'https://github.com/example/saved.git'),
          ],
        ),
      );
      final result = await store.load(repo.path);
      expect(result.config.remoteByName('origin')!.url, 'https://github.com/example/saved.git');
      expect(result.config.remoteByName('legacy')!.url, 'https://example.com/legacy.git');
      expect(result.migrationRequiredRemotes, isEmpty);
    });

    test('supports gitdir file when .git is a file', () async {
      final parent = Directory.systemTemp.createTempSync('git-store-gitdir-');
      addTearDown(() {
        try {
          parent.deleteSync(recursive: true);
        } catch (_) {}
      });
      final worktree = Directory(p.join(parent.path, 'worktree'))
        ..createSync(recursive: true);
      final actualGitDir = Directory(p.join(parent.path, 'actual-gitdir'))
        ..createSync(recursive: true);
      await File(p.join(worktree.path, '.git'))
          .writeAsString('gitdir: ${actualGitDir.path}\n');
      final store = MultiRemoteConfigStore();
      final dir = await store.gitDirectoryFor(worktree.path);
      expect(dir.path, actualGitDir.path);
      final configPath = await store.configPathFor(worktree.path);
      expect(p.isWithin(actualGitDir.path, configPath), isTrue);
    });
  });
}
