import 'dart:io';

import 'package:file_selector/file_selector.dart' as file_selector;

/// Picks a local repository folder for the user.
///
/// The shell depends on this contract instead of a plugin call directly so
/// widget tests can return a canned path and CI never opens a native dialog.
abstract class DirectoryPicker {
  /// Returns the selected absolute path, or `null` when the user cancelled.
  Future<String?> pickRepositoryDirectory();
}

/// Directory picker backed by `file_selector` on Windows, Linux, and macOS.
///
/// `file_selector` is already a direct dependency of this package; the picker
/// needs no platform entitlement beyond the runner defaults.
class FileSelectorDirectoryPicker implements DirectoryPicker {
  const FileSelectorDirectoryPicker();

  @override
  Future<String?> pickRepositoryDirectory() async {
    final selected = await file_selector.getDirectoryPath(
      confirmButtonText: 'Select repository',
    );
    if (selected == null || selected.isEmpty) {
      return null;
    }
    return selected;
  }
}

/// Test double returning a fixed sequence of paths.
class FixedDirectoryPicker implements DirectoryPicker {
  FixedDirectoryPicker(this.paths);

  final List<String?> paths;
  int _index = 0;

  @override
  Future<String?> pickRepositoryDirectory() async {
    if (_index >= paths.length) {
      return null;
    }
    return paths[_index++];
  }
}

/// Returns a [Directory] for a non-empty path, else null.
Directory? directoryOrNull(String? path) {
  if (path == null || path.isEmpty) {
    return null;
  }
  return Directory(path);
}
