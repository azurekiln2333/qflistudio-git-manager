/// Per-remote configuration model.
library;

import 'branch_mapping.dart';
import 'remote_policy.dart';

export 'remote_policy.dart';

/// Configuration for one Git remote in a repository.
class RemoteConfig {
  const RemoteConfig({
    required this.name,
    required this.url,
    this.groups = const <String>[],
    this.fetchPolicy = FetchPolicy.allHeads,
    this.pushPolicy = PushPolicy.currentBranchOnly,
    this.branchMappings = const <BranchMapping>[],
    this.flags = const <String, Object?>{},
  });

  /// Native Git remote name, e.g. `origin`, `gitee`.
  final String name;

  /// Remote URL. Credential-bearing URLs are rejected on save and redacted
  /// when read from existing Git configuration.
  final String url;

  /// Group IDs this remote belongs to.
  final List<String> groups;

  final FetchPolicy fetchPolicy;

  final PushPolicy pushPolicy;

  /// Explicit local-to-remote branch mappings.
  final List<BranchMapping> branchMappings;

  /// Additional namespaced metadata preserved verbatim across save/load.
  final Map<String, Object?> flags;

  RemoteConfig copyWith({
    String? name,
    String? url,
    List<String>? groups,
    FetchPolicy? fetchPolicy,
    PushPolicy? pushPolicy,
    List<BranchMapping>? branchMappings,
    Map<String, Object?>? flags,
  }) {
    return RemoteConfig(
      name: name ?? this.name,
      url: url ?? this.url,
      groups: groups ?? this.groups,
      fetchPolicy: fetchPolicy ?? this.fetchPolicy,
      pushPolicy: pushPolicy ?? this.pushPolicy,
      branchMappings: branchMappings ?? this.branchMappings,
      flags: flags ?? this.flags,
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'name': name,
        'url': url,
        'groups': groups,
        'fetchPolicy': fetchPolicy.name,
        'pushPolicy': pushPolicy.name,
        'branchMappings': branchMappings.map((m) => m.toJson()).toList(),
        'flags': flags,
      };

  factory RemoteConfig.fromJson(Map<String, Object?> json) {
    final groups = <String>[];
    final rawGroups = json['groups'];
    if (rawGroups is List) {
      for (final g in rawGroups) {
        if (g is String && g.isNotEmpty) groups.add(g);
      }
    }
    final mappings = <BranchMapping>[];
    final rawMappings = json['branchMappings'];
    if (rawMappings is List) {
      for (final raw in rawMappings) {
        if (raw is Map) {
          mappings.add(
            BranchMapping.fromJson(
              raw.map((k, v) => MapEntry(k.toString(), v)),
            ),
          );
        }
      }
    }
    final flags = <String, Object?>{};
    final rawFlags = json['flags'];
    if (rawFlags is Map) {
      rawFlags.forEach((k, v) => flags[k.toString()] = v);
    }
    return RemoteConfig(
      name: (json['name'] as String?) ?? '',
      url: (json['url'] as String?) ?? '',
      groups: List<String>.unmodifiable(groups),
      fetchPolicy: FetchPolicy.fromString(json['fetchPolicy'] as String?),
      pushPolicy: PushPolicy.fromString(json['pushPolicy'] as String?),
      branchMappings: List<BranchMapping>.unmodifiable(mappings),
      flags: Map<String, Object?>.unmodifiable(flags),
    );
  }

  /// Whether this remote is a member of [groupId].
  bool isInGroup(String groupId) => groups.contains(groupId);

  @override
  String toString() => 'RemoteConfig($name -> $url)';
}
