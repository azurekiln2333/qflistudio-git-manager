/// A local repository the embedding host asks the UI to manage.
library;

/// Immutable description of one repository shown in the sidebar.
///
/// The UI never persists this list; the embedding host owns discovery and
/// persistence, and passes fresh instances when the list changes.
class ManagedRepository {
  const ManagedRepository({
    required this.path,
    this.displayName,
    this.group,
  });

  /// Absolute path of the local working tree.
  final String path;

  /// Optional label shown instead of the folder name.
  final String? displayName;

  /// Optional sidebar grouping label.
  final String? group;

  /// Label rendered in the sidebar.
  String get label {
    final custom = displayName?.trim();
    if (custom != null && custom.isNotEmpty) return custom;
    return folderName(path);
  }

  /// Last path segment of [path], tolerating both separators.
  static String folderName(String path) {
    var normalized = path.trim().replaceAll('\\', '/');
    while (normalized.length > 1 && normalized.endsWith('/')) {
      normalized = normalized.substring(0, normalized.length - 1);
    }
    final index = normalized.lastIndexOf('/');
    final name = index >= 0 ? normalized.substring(index + 1) : normalized;
    return name.isEmpty ? normalized : name;
  }

  /// Stable comparison key: separators unified, trailing separators removed.
  String get key {
    var normalized = path.trim().replaceAll('\\', '/');
    while (normalized.length > 1 && normalized.endsWith('/')) {
      normalized = normalized.substring(0, normalized.length - 1);
    }
    return normalized;
  }

  ManagedRepository copyWith({
    String? path,
    String? displayName,
    String? group,
  }) {
    return ManagedRepository(
      path: path ?? this.path,
      displayName: displayName ?? this.displayName,
      group: group ?? this.group,
    );
  }

  @override
  String toString() => 'ManagedRepository($path)';
}

/// Normalizes a repository path for selection comparison.
String repositorySelectionKey(String path) {
  return ManagedRepository(path: path).key;
}
