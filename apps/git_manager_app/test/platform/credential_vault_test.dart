import 'package:flutter_test/flutter_test.dart';
import 'package:git_manager_app/platform/desktop_git_environment_probe.dart';
import 'package:git_manager_app/platform/secure_credential_vault.dart';
import 'package:git_manager_app/platform/secure_key_value_store.dart';
import 'package:git_multi_remote_core/git_multi_remote_core.dart';

void main() {
  group('SecureStorageCredentialVault', () {
    late InMemorySecureKeyValueStore store;
    late SecureStorageCredentialVault vault;

    setUp(() {
      store = InMemorySecureKeyValueStore();
      vault = SecureStorageCredentialVault(store);
    });

    test('returns null when nothing was stored', () async {
      expect(
        await vault.read(
          repositoryId: '/repo/one',
          remoteName: 'origin',
          host: 'github.com',
        ),
        isNull,
      );
    });

    test('round trips username and token', () async {
      await vault.write(
        repositoryId: '/repo/one',
        remoteName: 'origin',
        host: 'github.com',
        credential: const GitCredential(username: 'octocat', password: 'tok'),
      );

      final read = await vault.read(
        repositoryId: '/repo/one',
        remoteName: 'origin',
        host: 'github.com',
      );

      expect(read, isNotNull);
      expect(read!.username, 'octocat');
      expect(read.password, 'tok');
    });

    test('stores a token-only credential with a null username', () async {
      await vault.write(
        repositoryId: '/repo/one',
        remoteName: 'origin',
        host: 'github.com',
        credential: const GitCredential(password: 'tok'),
      );

      final read = await vault.read(
        repositoryId: '/repo/one',
        remoteName: 'origin',
        host: 'github.com',
      );

      expect(read!.username, isNull);
      expect(read.password, 'tok');
    });

    test('rejects a credential without a password or token', () async {
      expect(
        () => vault.write(
          repositoryId: '/repo/one',
          remoteName: 'origin',
          host: 'github.com',
          credential: const GitCredential(username: 'octocat'),
        ),
        throwsArgumentError,
      );
      expect(store.snapshot, isEmpty);
    });

    test('scopes entries by repository, remote name, and host', () async {
      await vault.write(
        repositoryId: '/repo/one',
        remoteName: 'github',
        host: 'github.com',
        credential: const GitCredential(password: 'token-one'),
      );
      await vault.write(
        repositoryId: '/repo/two',
        remoteName: 'github',
        host: 'github.com',
        credential: const GitCredential(password: 'token-two'),
      );
      await vault.write(
        repositoryId: '/repo/one',
        remoteName: 'gitee',
        host: 'gitee.com',
        credential: const GitCredential(password: 'token-three'),
      );

      expect(
        (await vault.read(
          repositoryId: '/repo/one',
          remoteName: 'github',
          host: 'github.com',
        ))!
            .password,
        'token-one',
      );
      expect(
        (await vault.read(
          repositoryId: '/repo/two',
          remoteName: 'github',
          host: 'github.com',
        ))!
            .password,
        'token-two',
      );
      expect(
        (await vault.read(
          repositoryId: '/repo/one',
          remoteName: 'gitee',
          host: 'gitee.com',
        ))!
            .password,
        'token-three',
      );
    });

    test('delete removes only the requested entry', () async {
      await vault.write(
        repositoryId: '/repo/one',
        remoteName: 'origin',
        host: 'github.com',
        credential: const GitCredential(password: 'keep'),
      );
      await vault.write(
        repositoryId: '/repo/one',
        remoteName: 'backup',
        host: 'gitee.com',
        credential: const GitCredential(password: 'drop'),
      );

      await vault.delete(
        repositoryId: '/repo/one',
        remoteName: 'backup',
        host: 'gitee.com',
      );

      expect(
        await vault.read(
          repositoryId: '/repo/one',
          remoteName: 'backup',
          host: 'gitee.com',
        ),
        isNull,
      );
      expect(
        (await vault.read(
          repositoryId: '/repo/one',
          remoteName: 'origin',
          host: 'github.com',
        ))!
            .password,
        'keep',
      );
    });

    test('persisted payload is JSON containing the password', () async {
      await vault.write(
        repositoryId: '/repo/one',
        remoteName: 'origin',
        host: 'github.com',
        credential: const GitCredential(username: 'octocat', password: 'tok'),
      );

      final raw = store.snapshot.values.single;

      expect(raw.contains('"tok"'), isTrue);
      expect(raw.contains('octocat'), isTrue);
    });

    test('corrupt stored payload reads as null instead of throwing', () async {
      await store.write(
        SecureStorageCredentialVault.storageKey(
          repositoryId: '/repo/one',
          remoteName: 'origin',
          host: 'github.com',
        ),
        '{not json',
      );

      expect(
        await vault.read(
          repositoryId: '/repo/one',
          remoteName: 'origin',
          host: 'github.com',
        ),
        isNull,
      );
    });

    test('storage keys never contain path separators from the host', () {
      final key = SecureStorageCredentialVault.storageKey(
        repositoryId: 'C:/Users/dev/repo',
        remoteName: 'origin',
        host: 'github.com',
      );

      final segments = key.split('/');

      expect(segments.first, 'credentials');
      expect(segments, hasLength(4));
      expect(segments.every((segment) => segment.isNotEmpty), isTrue);
    });
  });

  group('DesktopGitEnvironmentProbe.toShellResult', () {
    test('maps an installed environment to installed with path and version', () {
      final result = DesktopGitEnvironmentProbe.toShellResult(
        GitEnvironment.installed(
          executablePath: '/usr/bin/git',
          version: '2.47.1',
        ),
      );

      expect(result.status, ShellGitStatus.installed);
      expect(result.isInstalled, isTrue);
      expect(result.executablePath, '/usr/bin/git');
      expect(result.version, '2.47.1');
      expect(result.needsEnvironmentPage, isFalse);
    });

    test('maps a missing environment to missing and keeps the reason', () {
      final result = DesktopGitEnvironmentProbe.toShellResult(
        GitEnvironment.missing(reason: 'not on PATH'),
      );

      expect(result.status, ShellGitStatus.missing);
      expect(result.message, 'not on PATH');
      expect(result.needsEnvironmentPage, isTrue);
    });

    test('maps an unsupported environment to unsupported', () {
      final result = DesktopGitEnvironmentProbe.toShellResult(
        GitEnvironment.unsupported(reason: 'too old'),
      );

      expect(result.status, ShellGitStatus.unsupported);
      expect(result.message, 'too old');
    });

    test('treats an installed environment without a path as unsupported', () {
      const environment = GitEnvironment(
        status: GitEnvironmentStatus.installed,
        version: '2.47.1',
      );

      final result = DesktopGitEnvironmentProbe.toShellResult(environment);

      expect(result.status, ShellGitStatus.unsupported);
    });

    test('a Git version below the minimum is reported as unsupported', () {
      final result = DesktopGitEnvironmentProbe.toShellResult(
        GitEnvironment.installed(
          executablePath: '/usr/bin/git',
          version: '2.19.0',
        ),
      );

      expect(result.status, ShellGitStatus.unsupported);
      expect(result.needsEnvironmentPage, isTrue);
    });
  });
}
