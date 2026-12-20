import 'package:flutter_test/flutter_test.dart';
import 'package:git_manager_app/platform/directory_picker.dart';

void main() {
  group('FixedDirectoryPicker', () {
    test('returns the queued paths in order', () async {
      final picker = FixedDirectoryPicker(<String?>['/repo/one', null]);

      expect(await picker.pickRepositoryDirectory(), '/repo/one');
      expect(await picker.pickRepositoryDirectory(), isNull);
    });

    test('keeps returning null after the queue is drained', () async {
      final picker = FixedDirectoryPicker(<String?>['/repo/one']);

      await picker.pickRepositoryDirectory();

      expect(await picker.pickRepositoryDirectory(), isNull);
      expect(await picker.pickRepositoryDirectory(), isNull);
    });
  });

  group('directoryOrNull', () {
    test('returns null for empty input', () {
      expect(directoryOrNull(null), isNull);
      expect(directoryOrNull(''), isNull);
    });

    test('returns a directory for a non-empty path', () {
      expect(directoryOrNull('/repo/one')?.path, '/repo/one');
    });
  });

  group('DirectoryPicker contract', () {
    test('FileSelectorDirectoryPicker implements the contract', () {
      expect(const FileSelectorDirectoryPicker(), isA<DirectoryPicker>());
    });
  });
}
