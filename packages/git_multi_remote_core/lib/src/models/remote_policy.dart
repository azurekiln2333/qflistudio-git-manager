/// Fetch and push policies for a configured remote.
library;

/// How much a remote fetches when requested.
enum FetchPolicy {
  /// Fetch all remote heads.
  allHeads,

  /// Fetch only remote heads referenced by explicit branch mappings.
  mappedBranchesOnly;

  static FetchPolicy fromString(String? value) {
    switch (value) {
      case 'mappedBranchesOnly':
        return FetchPolicy.mappedBranchesOnly;
      case 'allHeads':
      default:
        return FetchPolicy.allHeads;
    }
  }
}

/// Which branch mappings a remote may push.
enum PushPolicy {
  /// No push is performed for this remote.
  disabled,

  /// Push only the currently checked-out local branch (if mapped).
  currentBranchOnly,

  /// Push every mapped local branch whose upstream head already exists.
  mappedBranchesOnly,

  /// Push all mapped local branches, creating remote heads as needed.
  allMappedBranches;

  static PushPolicy fromString(String? value) {
    switch (value) {
      case 'disabled':
        return PushPolicy.disabled;
      case 'currentBranchOnly':
        return PushPolicy.currentBranchOnly;
      case 'allMappedBranches':
        return PushPolicy.allMappedBranches;
      case 'mappedBranchesOnly':
      default:
        return PushPolicy.mappedBranchesOnly;
    }
  }
}
