import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:git_manager_app/state/repository_registry.dart';

void main() {
  group('RepositoryRegistry', () {
    const entryA = RepositoryRegistryEntry(
      path: '/home/dev/alpha',
      displayName: 'alpha',
      group: 'clients',
    );
    const entryB = RepositoryRegistryEntry(path: '/home/dev/beta');

    test('starts empty with no selection', () {
      const registry = RepositoryRegistry();

      expect(registry.repositories, isEmpty);
      expect(registry.selectedPath, isNull);
      expect(registry.selectedRepository, isNull);
    });

    test('adding a repository keeps insertion order', () {
      final registry = const RepositoryRegistry()
          .addRepository(entryA)
          .addRepository(entryB);

      expect(
        registry.repositories.map((entry) => entry.path),
        <String>['/home/dev/alpha', '/home/dev/beta'],
      );
    });

    test('adding the same path twice does not duplicate it', () {
      final registry = const RepositoryRegistry()
          .addRepository(entryA)
          .addRepository(entryA.copyWith(displayName: 'renamed'));

      expect(registry.repositories, hasLength(1));
      expect(registry.repositories.single.displayName, 'renamed');
    });

    test('duplicate detection ignores trailing separators and case', () {
      final registry = const RepositoryRegistry()
          .addRepository(const RepositoryRegistryEntry(path: '/home/dev/Alpha/'))
          .addRepository(
            const RepositoryRegistryEntry(path: '/home/dev/Alpha'),
            caseInsensitive: true,
          );

      expect(registry.repositories, hasLength(1));
    });

    test('removing the selected repository clears the selection', () {
      final registry = const RepositoryRegistry()
          .addRepository(entryA)
          .addRepository(entryB)
          .select('/home/dev/beta')
          .removeRepository('/home/dev/beta');

      expect(registry.repositories, hasLength(1));
      expect(registry.selectedPath, isNull);
      expect(registry.selectedRepository, isNull);
    });

    test('selecting an unknown path leaves the registry unchanged', () {
      final registry =
          const RepositoryRegistry().addRepository(entryA).select('/nope');

      expect(registry.selectedPath, isNull);
    });

    test('removing a non-selected repository keeps the selection', () {
      final registry = const RepositoryRegistry()
          .addRepository(entryA)
          .addRepository(entryB)
          .select('/home/dev/alpha')
          .removeRepository('/home/dev/beta');

      expect(registry.selectedPath, '/home/dev/alpha');
      expect(registry.selectedRepository?.path, '/home/dev/alpha');
    });

    test('round trips through JSON', () {
      final registry = const RepositoryRegistry()
          .addRepository(entryA)
          .addRepository(entryB)
          .select('/home/dev/alpha');

      final restored = RepositoryRegistry.fromJson(
        jsonDecode(jsonEncode(registry.toJson())) as Map<String, Object?>,
      );

      expect(restored.selectedPath, '/home/dev/alpha');
      expect(restored.repositories, hasLength(2));
      expect(restored.repositories.first.group, 'clients');
    });

    test('ignores malformed repository entries instead of throwing', () {
      final restored = RepositoryRegistry.fromJson(<String, Object?>{
        'version': 1,
        'selectedPath': '/home/dev/alpha',
        'repositories': <Object?>[
          <String, Object?>{'path': '/home/dev/alpha'},
          <String, Object?>{'displayName': 'no path'},
          'not-a-map',
        ],
      });

      expect(restored.repositories, hasLength(1));
      expect(restored.selectedPath, '/home/dev/alpha');
    });

    test('drops a selection that no longer has a matching repository', () {
      final restored = RepositoryRegistry.fromJson(<String, Object?>{
        'version': 1,
        'selectedPath': '/home/dev/gone',
        'repositories': <Object?>[
          <String, Object?>{'path': '/home/dev/alpha'},
        ],
      });

      expect(restored.selectedPath, isNull);
    });
  });

  group('RepositoryRegistryStore', () {
    late Directory sandbox;

    setUp(() {
      sandbox = Directory.systemTemp.createTempSync('registry_test_');
    });

    tearDown(() {
      if (sandbox.existsSync()) {
        sandbox.deleteSync(recursive: true);
      }
    });

    test('creates the directory and file on first save', () async {
      final target = Directory('${sandbox.path}/nested/support');
      final store = RepositoryRegistryStore(directory: target);

      await store.save(
        const RepositoryRegistry()
            .addRepository(const RepositoryRegistryEntry(path: '/repo/one'))
            .select('/repo/one'),
      );

      expect(target.existsSync(), isTrue);
      expect(store.file.existsSync(), isTrue);
    });

    test('round trips a registry through disk', () async {
      final store = RepositoryRegistryStore(directory: sandbox);
      final registry = const RepositoryRegistry()
          .addRepository(
            const RepositoryRegistryEntry(path: '/repo/one', group: 'g'),
          )
          .addRepository(const RepositoryRegistryEntry(path: '/repo/two'))
          .select('/repo/two');

      await store.save(registry);
      final loaded = await store.load();

      expect(loaded.repositories, hasLength(2));
      expect(loaded.selectedPath, '/repo/two');
      expect(loaded.repositories.first.group, 'g');
    });

    test('leaves no temporary file behind after a save', () async {
      final store = RepositoryRegistryStore(directory: sandbox);

      await store.save(
        const RepositoryRegistry()
            .addRepository(const RepositoryRegistryEntry(path: '/repo/one')),
      );

      final leftovers = sandbox
          .listSync()
          .whereType<File>()
          .map((file) => file.path)
          .where((path) => path.contains('.tmp'))
          .toList();

      expect(leftovers, isEmpty);
    });

    test('returns an empty registry when nothing was saved yet', () async {
      final store = RepositoryRegistryStore(directory: sandbox);

      final loaded = await store.load();

      expect(loaded.repositories, isEmpty);
      expect(loaded.selectedPath, isNull);
    });

    test('returns an empty registry when the file is corrupt', () async {
      final store = RepositoryRegistryStore(directory: sandbox);
      store.file.writeAsStringSync('{not json');

      final loaded = await store.load();

      expect(loaded.repositories, isEmpty);
    });

    test('returns an empty registry for a future schema version', () async {
      final store = RepositoryRegistryStore(directory: sandbox);
      store.file.writeAsStringSync(
        jsonEncode(<String, Object?>{'version': 99, 'repositories': <Object?>[]}),
      );

      final loaded = await store.load();

      expect(loaded.repositories, isEmpty);
    });

    test('overwrites the previous registry without merging', () async {
      final store = RepositoryRegistryStore(directory: sandbox);

      await store.save(
        const RepositoryRegistry()
            .addRepository(const RepositoryRegistryEntry(path: '/repo/one'))
            .addRepository(const RepositoryRegistryEntry(path: '/repo/two')),
      );
      await store.save(
        const RepositoryRegistry()
            .addRepository(const RepositoryRegistryEntry(path: '/repo/three')),
      );

      final loaded = await store.load();

      expect(loaded.repositories.single.path, '/repo/three');
    });
  });

  group('repositoryPathKey', () {
    test('keeps a single leading separator for a root repository', () {
      expect(repositoryPathKey('/'), '/');
    });

    test('strips trailing separators', () {
      expect(repositoryPathKey('/repo/one///'), '/repo/one');
    });

    test('lowercases only when case-insensitive', () {
      expect(repositoryPathKey('/Repo/One'), '/Repo/One');
      expect(repositoryPathKey('/Repo/One', caseInsensitive: true), '/repo/one');
    });
  });
}
