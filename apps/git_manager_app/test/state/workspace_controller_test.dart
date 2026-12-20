import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:git_manager_app/state/repository_registry.dart';
import 'package:git_multi_remote_core/git_multi_remote_core.dart';

import '../support/workspace_test_support.dart';

void main() {
  late Directory sandbox;

  setUp(() {
    sandbox = newSandbox('workspace_controller_test_');
  });

  test('initialize starts empty when nothing was persisted', () async {
    final controller = buildTestController(sandbox);

    final snapshot = await controller.initialize();

    expect(snapshot.registry.repositories, isEmpty);
    expect(snapshot.session, isNull);
    controller.dispose();
  });

  test('adding a repository persists it and selects it', () async {
    final controller = buildTestController(sandbox);
    final repo = createRepository(sandbox);

    final snapshot = await controller.addRepository(
      RepositoryRegistryEntry(path: repo.path),
    );

    expect(snapshot.registry.repositories.single.path, repo.path);
    expect(snapshot.registry.selectedPath, repo.path);
    expect(snapshot.session?.path, repo.path);
    expect(snapshot.session?.config.remotes, isEmpty);

    controller.dispose();
  });

  test('adding a repository writes the registry document to disk', () async {
    final controller = buildTestController(sandbox);
    final repo = createRepository(sandbox);

    await controller.addRepository(RepositoryRegistryEntry(path: repo.path));

    final store = RepositoryRegistryStore(directory: sandbox);
    final reloaded = await store.load();

    expect(reloaded.repositories.single.path, repo.path);
    expect(reloaded.selectedPath, repo.path);

    controller.dispose();
  });

  test('a new controller restores the persisted registry and selection',
      () async {
    final first = buildTestController(sandbox);
    final repo = createRepository(sandbox);
    await first.addRepository(RepositoryRegistryEntry(path: repo.path));
    first.dispose();

    final second = buildTestController(sandbox);
    final snapshot = await second.initialize();

    expect(snapshot.registry.selectedPath, repo.path);
    expect(snapshot.session?.path, repo.path);

    second.dispose();
  });

  test('forgetting the selected repository clears the session', () async {
    final controller = buildTestController(sandbox);
    final repo = createRepository(sandbox);
    await controller.addRepository(RepositoryRegistryEntry(path: repo.path));

    final snapshot = await controller.forgetRepository(repo.path);

    expect(snapshot.registry.repositories, isEmpty);
    expect(snapshot.session, isNull);

    controller.dispose();
  });

  test('forgetting a non-selected repository keeps the session', () async {
    final controller = buildTestController(sandbox);
    final first = createRepository(sandbox, name: 'one');
    final second = createRepository(sandbox, name: 'two');
    await controller.addRepository(RepositoryRegistryEntry(path: first.path));
    await controller.addRepository(RepositoryRegistryEntry(path: second.path));

    final snapshot = await controller.forgetRepository(first.path);

    expect(snapshot.registry.repositories.single.path, second.path);
    expect(snapshot.session?.path, second.path);

    controller.dispose();
  });

  test('selecting a path that is not in the registry changes nothing',
      () async {
    final controller = buildTestController(sandbox);
    final plain = newSandbox('workspace_plain_');

    final snapshot = await controller.selectRepository(plain.path);

    expect(snapshot.registry.selectedPath, isNull);
    expect(snapshot.session, isNull);

    controller.dispose();
  });

  test('selecting loads remotes from the persisted configuration', () async {
    final repo = createRepository(sandbox);
    final store = MultiRemoteConfigStore();
    await store.save(
      repo.path,
      RepositoryConfig(
        remotes: const <RemoteConfig>[
          RemoteConfig(
            name: 'origin',
            url: 'https://github.com/example/repo.git',
            pushPolicy: PushPolicy.currentBranchOnly,
          ),
        ],
      ),
    );

    final controller = buildTestController(sandbox);
    final snapshot = await controller.selectRepository(repo.path);

    expect(snapshot.session?.config.remotes.single.name, 'origin');

    controller.dispose();
  });

  test('selecting flags a remote whose URL still embeds credentials', () async {
    final repo = createRepository(
      sandbox,
      gitConfig: '[remote "origin"]\n'
          '\turl = https://user:token@github.com/example/repo.git\n'
          '\tfetch = +refs/heads/*:refs/remotes/origin/*\n',
    );

    final controller = buildTestController(sandbox);
    final snapshot = await controller.selectRepository(repo.path);

    expect(snapshot.session?.hasMigrationRequired, isTrue);
    expect(snapshot.session?.migrationRequiredRemotes, contains('origin'));
    expect(
      snapshot.session?.config.remotes.single.url,
      isNot(contains('token')),
    );

    controller.dispose();
  });

  test('saveConfig rejects a credential-bearing remote URL', () async {
    final controller = buildTestController(sandbox);
    final repo = createRepository(sandbox);
    await controller.addRepository(RepositoryRegistryEntry(path: repo.path));

    final snapshot = await controller.saveConfig(
      RepositoryConfig(
        remotes: const <RemoteConfig>[
          RemoteConfig(
            name: 'origin',
            url: 'https://user:token@github.com/example/repo.git',
          ),
        ],
      ),
    );

    expect(snapshot.error, isNotNull);
    expect(snapshot.error, contains('credentials'));
    expect(snapshot.session?.config.remotes, isEmpty);

    controller.dispose();
  });

  test('saveConfig persists a clean configuration', () async {
    final controller = buildTestController(sandbox);
    final repo = createRepository(sandbox);
    await controller.addRepository(RepositoryRegistryEntry(path: repo.path));

    await controller.saveConfig(
      RepositoryConfig(
        remotes: const <RemoteConfig>[
          RemoteConfig(
            name: 'origin',
            url: 'https://github.com/example/repo.git',
          ),
        ],
      ),
    );

    final persisted = await MultiRemoteConfigStore().loadConfig(repo.path);

    expect(persisted.remotes.single.name, 'origin');

    controller.dispose();
  });

  test('clearError removes the transient error banner', () async {
    final controller = buildTestController(sandbox);
    final repo = createRepository(sandbox);
    await controller.addRepository(RepositoryRegistryEntry(path: repo.path));
    await controller.saveConfig(
      RepositoryConfig(
        remotes: const <RemoteConfig>[
          RemoteConfig(
            name: 'origin',
            url: 'https://user:token@github.com/example/repo.git',
          ),
        ],
      ),
    );
    expect(controller.snapshot.error, isNotNull);

    controller.clearError();

    expect(controller.snapshot.error, isNull);

    controller.dispose();
  });

  test('changes stream emits on selection', () async {
    final controller = buildTestController(sandbox);
    final repo = createRepository(sandbox);
    final seen = <String?>[];
    final subscription = controller.changes.listen(
      (snapshot) => seen.add(snapshot.registry.selectedPath),
    );

    await controller.addRepository(RepositoryRegistryEntry(path: repo.path));
    await Future<void>.delayed(Duration.zero);

    expect(seen, isNotEmpty);
    expect(seen.last, repo.path);

    await subscription.cancel();
    controller.dispose();
  });
}
