import 'package:flutter_test/flutter_test.dart';
import 'package:git_manager_app/platform/secure_key_value_store.dart';

void main() {
  group('InMemorySecureKeyValueStore', () {
    late InMemorySecureKeyValueStore store;

    setUp(() {
      store = InMemorySecureKeyValueStore();
    });

    test('returns null for a missing key', () async {
      expect(await store.read('repo/remote'), isNull);
    });

    test('round trips a value', () async {
      await store.write('repo/remote', 'secret-token');

      expect(await store.read('repo/remote'), 'secret-token');
    });

    test('overwrites an existing value', () async {
      await store.write('repo/remote', 'first');
      await store.write('repo/remote', 'second');

      expect(await store.read('repo/remote'), 'second');
    });

    test('deletes a single key without touching others', () async {
      await store.write('a', '1');
      await store.write('b', '2');

      await store.delete('a');

      expect(await store.read('a'), isNull);
      expect(await store.read('b'), '2');
    });

    test('deleteAll clears every key', () async {
      await store.write('a', '1');
      await store.write('b', '2');

      await store.deleteAll();

      expect(store.snapshot, isEmpty);
    });

    test('snapshot is a read-only view of the stored values', () async {
      await store.write('a', '1');

      expect(() => store.snapshot['b'] = '2', throwsUnsupportedError);
      expect(store.snapshot['a'], '1');
    });
  });

  group('FlutterSecureKeyValueStore', () {
    test('namespaces keys with the application prefix', () {
      expect(
        FlutterSecureKeyValueStore.keyPrefix,
        'qflistudio.git_manager.',
      );
    });
  });
}
