import 'dart:convert';
import 'dart:io';

/// Normalizes a repository path for comparison and persistence.
///
/// Windows and macOS compare paths case-insensitively by default because their
/// checkouts live on case-insensitive volumes. Callers that know better can
/// force either behaviour through [caseInsensitive].
String repositoryPathKey(String path, {bool? caseInsensitive}) {
  var normalized = path.trim().replaceAll('\\', '/');
  final insensitive = caseInsensitive ?? (Platform.isWindows || Platform.isMacOS);

  // Collapse duplicate separators without destroying a leading UNC prefix.
  final isUnc = normalized.startsWith('//');
  normalized = normalized.replaceAll(RegExp('/{2,}'), '/');
  if (isUnc && !normalized.startsWith('//')) {
    normalized = '/$normalized';
  }

  while (normalized.length > 1 && normalized.endsWith('/')) {
    normalized = normalized.substring(0, normalized.length - 1);
  }
  if (normalized.isEmpty) {
    return normalized;
  }
  return insensitive ? normalized.toLowerCase() : normalized;
}

/// One local repository known to the desktop shell.
class RepositoryRegistryEntry {
  const RepositoryRegistryEntry({
    required this.path,
    this.displayName,
    this.group,
  });

  /// Absolute path of the local working tree.
  final String path;

  /// Optional label shown in the shell instead of the folder name.
  final String? displayName;

  /// Optional user-defined grouping for the sidebar.
  final String? group;

  RepositoryRegistryEntry copyWith({
    String? path,
    String? displayName,
    String? group,
  }) {
    return RepositoryRegistryEntry(
      path: path ?? this.path,
      displayName: displayName ?? this.displayName,
      group: group ?? this.group,
    );
  }

  Map<String, Object?> toJson() {
    return <String, Object?>{
      'path': path,
      if (displayName != null && displayName!.isNotEmpty)
        'displayName': displayName,
      if (group != null && group!.isNotEmpty) 'group': group,
    };
  }

  static RepositoryRegistryEntry? fromJson(Object? value) {
    if (value is! Map) {
      return null;
    }
    final path = value['path'];
    if (path is! String || path.trim().isEmpty) {
      return null;
    }
    final displayName = value['displayName'];
    final group = value['group'];
    return RepositoryRegistryEntry(
      path: path,
      displayName: displayName is String && displayName.isNotEmpty
          ? displayName
          : null,
      group: group is String && group.isNotEmpty ? group : null,
    );
  }
}

/// Immutable list of known repositories plus the active selection.
class RepositoryRegistry {
  const RepositoryRegistry({
    this.repositories = const <RepositoryRegistryEntry>[],
    this.selectedPath,
  });

  static const int schemaVersion = 1;

  final List<RepositoryRegistryEntry> repositories;
  final String? selectedPath;

  RepositoryRegistryEntry? get selectedRepository {
    for (final entry in repositories) {
      if (repositoryPathKey(entry.path) ==
          repositoryPathKey(selectedPath ?? '')) {
        return entry;
      }
    }
    return null;
  }

  bool contains(String path) {
    final key = repositoryPathKey(path);
    return repositories.any((entry) => repositoryPathKey(entry.path) == key);
  }

  RepositoryRegistry addRepository(
    RepositoryRegistryEntry entry, {
    bool? caseInsensitive,
  }) {
    final key = repositoryPathKey(entry.path, caseInsensitive: caseInsensitive);
    final updated = <RepositoryRegistryEntry>[];
    var replaced = false;
    for (final existing in repositories) {
      if (repositoryPathKey(existing.path, caseInsensitive: caseInsensitive) ==
          key) {
        updated.add(entry);
        replaced = true;
      } else {
        updated.add(existing);
      }
    }
    if (!replaced) {
      updated.add(entry);
    }
    return RepositoryRegistry(
      repositories: List<RepositoryRegistryEntry>.unmodifiable(updated),
      selectedPath: selectedPath,
    );
  }

  RepositoryRegistry removeRepository(String path, {bool? caseInsensitive}) {
    final key = repositoryPathKey(path, caseInsensitive: caseInsensitive);
    final updated = repositories
        .where(
          (entry) =>
              repositoryPathKey(entry.path, caseInsensitive: caseInsensitive) !=
              key,
        )
        .toList(growable: false);
    final selection = selectedPath;
    final selectionStillValid = selection != null &&
        repositoryPathKey(selection, caseInsensitive: caseInsensitive) != key;
    return RepositoryRegistry(
      repositories: List<RepositoryRegistryEntry>.unmodifiable(updated),
      selectedPath: selectionStillValid ? selection : null,
    );
  }

  RepositoryRegistry select(String path, {bool? caseInsensitive}) {
    final key = repositoryPathKey(path, caseInsensitive: caseInsensitive);
    for (final entry in repositories) {
      if (repositoryPathKey(entry.path, caseInsensitive: caseInsensitive) ==
          key) {
        return RepositoryRegistry(
          repositories: repositories,
          selectedPath: entry.path,
        );
      }
    }
    return this;
  }

  Map<String, Object?> toJson() {
    return <String, Object?>{
      'version': schemaVersion,
      if (selectedPath != null) 'selectedPath': selectedPath,
      'repositories': repositories
          .map((entry) => entry.toJson())
          .toList(growable: false),
    };
  }

  static RepositoryRegistry fromJson(Map<String, Object?> json) {
    final version = json['version'];
    if (version is int && version > schemaVersion) {
      return const RepositoryRegistry();
    }

    final rawEntries = json['repositories'];
    final entries = <RepositoryRegistryEntry>[];
    if (rawEntries is List) {
      for (final raw in rawEntries) {
        final entry = RepositoryRegistryEntry.fromJson(raw);
        if (entry == null) {
          continue;
        }
        final key = repositoryPathKey(entry.path);
        if (entries.any((existing) => repositoryPathKey(existing.path) == key)) {
          continue;
        }
        entries.add(entry);
      }
    }

    final rawSelection = json['selectedPath'];
    String? selection;
    if (rawSelection is String) {
      final key = repositoryPathKey(rawSelection);
      for (final entry in entries) {
        if (repositoryPathKey(entry.path) == key) {
          selection = entry.path;
          break;
        }
      }
    }

    return RepositoryRegistry(
      repositories: List<RepositoryRegistryEntry>.unmodifiable(entries),
      selectedPath: selection,
    );
  }
}

/// Persists [RepositoryRegistry] as a single JSON document.
///
/// Writes are atomic: the document is written to a sibling temporary file and
/// then renamed over the previous one, so an interrupted save never leaves a
/// half-written registry behind.
class RepositoryRegistryStore {
  RepositoryRegistryStore({
    required this.directory,
    this.fileName = 'repositories.json',
  });

  final Directory directory;
  final String fileName;

  File get file => File(_join(directory.path, fileName));

  File get _temporaryFile => File('${file.path}.tmp');

  Future<RepositoryRegistry> load() async {
    try {
      final target = file;
      if (!await target.exists()) {
        return const RepositoryRegistry();
      }
      final raw = await target.readAsString();
      if (raw.trim().isEmpty) {
        return const RepositoryRegistry();
      }
      final decoded = jsonDecode(raw);
      if (decoded is! Map) {
        return const RepositoryRegistry();
      }
      return RepositoryRegistry.fromJson(
        decoded.map<String, Object?>((key, value) => MapEntry('$key', value)),
      );
    } on FormatException {
      return const RepositoryRegistry();
    } on FileSystemException {
      return const RepositoryRegistry();
    }
  }

  Future<void> save(RepositoryRegistry registry) async {
    await directory.create(recursive: true);
    final temporary = _temporaryFile;
    final encoded = const JsonEncoder.withIndent('  ')
        .convert(registry.toJson());
    await temporary.writeAsString(encoded, flush: true);
    await temporary.rename(file.path);
  }
}

String _join(String base, String name) {
  if (base.isEmpty) {
    return name;
  }
  final trimmed = base.replaceAll(RegExp(r'[\\/]+$'), '');
  return '$trimmed/$name';
}
