/// Explicit local-to-remote branch mapping.
library;

/// Declares that [localBranch] is pushed to [remoteBranch].
class BranchMapping {
  const BranchMapping({
    required this.localBranch,
    required this.remoteBranch,
  });

  final String localBranch;
  final String remoteBranch;

  Map<String, Object?> toJson() => <String, Object?>{
        'localBranch': localBranch,
        'remoteBranch': remoteBranch,
      };

  factory BranchMapping.fromJson(Map<String, Object?> json) {
    return BranchMapping(
      localBranch: (json['localBranch'] as String?) ?? '',
      remoteBranch: (json['remoteBranch'] as String?) ?? '',
    );
  }

  BranchMapping copyWith({String? localBranch, String? remoteBranch}) {
    return BranchMapping(
      localBranch: localBranch ?? this.localBranch,
      remoteBranch: remoteBranch ?? this.remoteBranch,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is BranchMapping &&
      other.localBranch == localBranch &&
      other.remoteBranch == remoteBranch;

  @override
  int get hashCode => Object.hash(localBranch, remoteBranch);

  @override
  String toString() => 'BranchMapping($localBranch -> $remoteBranch)';
}
