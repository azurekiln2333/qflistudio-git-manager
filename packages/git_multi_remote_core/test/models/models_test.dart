import 'package:git_multi_remote_core/git_multi_remote_core.dart';
import 'package:test/test.dart';

void main() {
  group('BranchMapping', () {
    test('equal when local and remote branch match', () {
      const a = BranchMapping(localBranch: 'main', remoteBranch: 'main');
      const b = BranchMapping(localBranch: 'main', remoteBranch: 'main');
      expect(a, equals(b));
      expect(a.hashCode, equals(b.hashCode));
    });

    test('round-trips through JSON', () {
      const mapping = BranchMapping(localBranch: 'dev', remoteBranch: 'develop');
      final decoded = BranchMapping.fromJson(mapping.toJson());
      expect(decoded, equals(mapping));
    });

    test('fromJson tolerates missing fields', () {
      final decoded = BranchMapping.fromJson(const <String, Object?>{});
      expect(decoded.localBranch, isEmpty);
      expect(decoded.remoteBranch, isEmpty);
    });
  });

  group('RemoteConfig', () {
    test('round-trips groups policies mappings and flags', () {
      const remote = RemoteConfig(
        name: 'origin',
        url: 'https://github.com/example/repo.git',
        groups: <String>['public', 'backup'],
        fetchPolicy: FetchPolicy.mappedBranchesOnly,
        pushPolicy: PushPolicy.mappedBranchesOnly,
        branchMappings: <BranchMapping>[
          BranchMapping(localBranch: 'main', remoteBranch: 'main'),
          BranchMapping(localBranch: 'dev', remoteBranch: 'develop'),
        ],
        flags: <String, Object?>{'mirror': false, 'weight': 2},
      );
      final decoded = RemoteConfig.fromJson(remote.toJson());
      expect(decoded.name, remote.name);
      expect(decoded.url, remote.url);
      expect(decoded.groups, equals(remote.groups));
      expect(decoded.fetchPolicy, FetchPolicy.mappedBranchesOnly);
      expect(decoded.pushPolicy, PushPolicy.mappedBranchesOnly);
      expect(decoded.branchMappings, equals(remote.branchMappings));
      expect(decoded.flags, equals(remote.flags));
    });

    test('fromJson defaults invalid policies safely', () {
      final decoded = RemoteConfig.fromJson(<String, Object?>{
        'name': 'origin',
        'url': 'https://example.com/repo.git',
        'fetchPolicy': 'bogus',
        'pushPolicy': 'bogus',
      });
      expect(decoded.fetchPolicy, FetchPolicy.allHeads);
      expect(decoded.pushPolicy, PushPolicy.mappedBranchesOnly);
      expect(decoded.groups, isEmpty);
      expect(decoded.branchMappings, isEmpty);
      expect(decoded.flags, isEmpty);
    });

    test('isInGroup checks membership', () {
      const remote = RemoteConfig(
        name: 'gitee',
        url: 'https://gitee.com/example/repo.git',
        groups: <String>['backup'],
      );
      expect(remote.isInGroup('backup'), isTrue);
      expect(remote.isInGroup('none'), isFalse);
    });

    test('copyWith replaces only provided fields', () {
      const remote = RemoteConfig(
        name: 'origin',
        url: 'https://example.com/repo.git',
        pushPolicy: PushPolicy.disabled,
      );
      final updated = remote.copyWith(pushPolicy: PushPolicy.allMappedBranches);
      expect(updated.name, 'origin');
      expect(updated.url, remote.url);
      expect(updated.pushPolicy, PushPolicy.allMappedBranches);
    });
  });

  group('RepositoryConfig', () {
    test('round-trips remotes and groups', () {
      final config = RepositoryConfig(
        remotes: const <RemoteConfig>[
          RemoteConfig(
            name: 'origin',
            url: 'https://github.com/example/repo.git',
            groups: <String>['core'],
          ),
          RemoteConfig(
            name: 'backup',
            url: 'https://gitee.com/example/repo.git',
            groups: <String>['mirror'],
          ),
        ],
        groups: const <RemoteGroup>[
          RemoteGroup(id: 'core', label: 'Core', remoteNames: <String>['origin']),
          RemoteGroup(id: 'mirror', label: 'Mirror', remoteNames: <String>['backup']),
        ],
      );
      final decoded = RepositoryConfig.fromJson(config.toJson());
      expect(decoded.remotes.length, 2);
      expect(decoded.groups.length, 2);
      expect(decoded.remoteByName('origin')?.url, config.remotes.first.url);
      expect(decoded.groupById('core')?.label, 'Core');
    });

    test('remoteNamesInGroup unions group membership and remote groups', () {
      final config = RepositoryConfig(
        remotes: const <RemoteConfig>[
          RemoteConfig(
            name: 'a',
            url: 'https://example.com/a.git',
            groups: <String>['team'],
          ),
          RemoteConfig(
            name: 'b',
            url: 'https://example.com/b.git',
          ),
        ],
        groups: const <RemoteGroup>[
          RemoteGroup(id: 'team', remoteNames: <String>['b']),
        ],
      );
      expect(config.remoteNamesInGroup('team'), equals(<String>{'a', 'b'}));
      expect(config.remoteNamesInGroup('missing'), isEmpty);
    });

    test('remoteByName/groupById return null when absent', () {
      final config = RepositoryConfig();
      expect(config.remoteByName('x'), isNull);
      expect(config.groupById('x'), isNull);
    });

    test('fromJson tolerates missing lists', () {
      final decoded = RepositoryConfig.fromJson(const <String, Object?>{});
      expect(decoded.schemaVersion, 1);
      expect(decoded.remotes, isEmpty);
      expect(decoded.groups, isEmpty);
    });
  });

  group('policy parsing', () {
    test('unknown policy strings fall back to safe defaults', () {
      expect(FetchPolicy.fromString(null), FetchPolicy.allHeads);
      expect(PushPolicy.fromString(null), PushPolicy.mappedBranchesOnly);
      expect(PushPolicy.fromString('disabled'), PushPolicy.disabled);
      expect(PushPolicy.fromString('currentBranchOnly'), PushPolicy.currentBranchOnly);
    });
  });
}
