/// Repository-level configuration model.
library;

import 'remote_config.dart';

/// A configured remote group (e.g. `backup`, `fork`).
class RemoteGroup {
  const RemoteGroup({
    required this.id,
    this.label,
    this.remoteNames = const <String>[],
  });

  final String id;
  final String? label;
  final List<String> remoteNames;

  Map<String, Object?> toJson() => <String, Object?>{
        'id': id,
        'label': label,
        'remoteNames': remoteNames,
      };

  factory RemoteGroup.fromJson(Map<String, Object?> json) {
    final names = <String>[];
    final raw = json['remoteNames'];
    if (raw is List) {
      for (final n in raw) {
        if (n is String && n.isNotEmpty) names.add(n);
      }
    }
    return RemoteGroup(
      id: (json['id'] as String?) ?? '',
      label: json['label'] as String?,
      remoteNames: List<String>.unmodifiable(names),
    );
  }

  RemoteGroup copyWith({String? id, String? label, List<String>? remoteNames}) {
    return RemoteGroup(
      id: id ?? this.id,
      label: label ?? this.label,
      remoteNames: remoteNames ?? this.remoteNames,
    );
  }
}

/// Complete multi-remote configuration for one repository.
class RepositoryConfig {
  RepositoryConfig({
    this.schemaVersion = 1,
    List<RemoteConfig> remotes = const <RemoteConfig>[],
    List<RemoteGroup> groups = const <RemoteGroup>[],
  })  : remotes = List<RemoteConfig>.unmodifiable(remotes),
        groups = List<RemoteGroup>.unmodifiable(groups);

  final int schemaVersion;
  final List<RemoteConfig> remotes;
  final List<RemoteGroup> groups;

  RemoteConfig? remoteByName(String name) {
    for (final r in remotes) {
      if (r.name == name) return r;
    }
    return null;
  }

  RemoteGroup? groupById(String id) {
    for (final g in groups) {
      if (g.id == id) return g;
    }
    return null;
  }

  /// All remote names belonging to [groupId].
  Set<String> remoteNamesInGroup(String groupId) {
    final group = groupById(groupId);
    final names = <String>{};
    if (group != null) names.addAll(group.remoteNames);
    for (final remote in remotes) {
      if (remote.isInGroup(groupId)) names.add(remote.name);
    }
    return names;
  }

  RepositoryConfig copyWith({
    int? schemaVersion,
    List<RemoteConfig>? remotes,
    List<RemoteGroup>? groups,
  }) {
    return RepositoryConfig(
      schemaVersion: schemaVersion ?? this.schemaVersion,
      remotes: remotes ?? this.remotes,
      groups: groups ?? this.groups,
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'schemaVersion': schemaVersion,
        'remotes': remotes.map((r) => r.toJson()).toList(),
        'groups': groups.map((g) => g.toJson()).toList(),
      };

  factory RepositoryConfig.fromJson(Map<String, Object?> json) {
    final remotes = <RemoteConfig>[];
    final rawRemotes = json['remotes'];
    if (rawRemotes is List) {
      for (final raw in rawRemotes) {
        if (raw is Map) {
          remotes.add(
            RemoteConfig.fromJson(
              raw.map((k, v) => MapEntry(k.toString(), v)),
            ),
          );
        }
      }
    }
    final groups = <RemoteGroup>[];
    final rawGroups = json['groups'];
    if (rawGroups is List) {
      for (final raw in rawGroups) {
        if (raw is Map) {
          groups.add(
            RemoteGroup.fromJson(
              raw.map((k, v) => MapEntry(k.toString(), v)),
            ),
          );
        }
      }
    }
    return RepositoryConfig(
      schemaVersion: (json['schemaVersion'] as int?) ?? 1,
      remotes: remotes,
      groups: groups,
    );
  }
}
