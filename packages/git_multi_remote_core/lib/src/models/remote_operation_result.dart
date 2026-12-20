/// Structured per-remote operation result models.
library;

/// Kind of repository operation.
enum GitOperationType {
  fetch,
  push,
  sync,
  status,
  version,
  other;

  static GitOperationType fromString(String? value) {
    switch (value) {
      case 'fetch':
        return GitOperationType.fetch;
      case 'push':
        return GitOperationType.push;
      case 'sync':
        return GitOperationType.sync;
      case 'status':
        return GitOperationType.status;
      case 'version':
        return GitOperationType.version;
      default:
        return GitOperationType.other;
    }
  }
}

/// Terminal state of one per-remote operation.
enum RemoteOperationStatus {
  success,
  failed,
  cancelled,
  skipped,
}

/// Per-remote operation outcome with structured, already-redacted output.
class RemoteOperationResult {
  const RemoteOperationResult({
    required this.operation,
    required this.remoteName,
    required this.status,
    required this.elapsed,
    this.exitCode,
    this.stdout = '',
    this.stderr = '',
    this.errorMessage,
    this.branches = const <String>[],
    this.commands = const <String>[],
  });

  final GitOperationType operation;
  final String remoteName;
  final RemoteOperationStatus status;
  final Duration elapsed;
  final int? exitCode;
  final String stdout;
  final String stderr;
  final String? errorMessage;

  /// Branch names affected (pushed/fetched/mapped).
  final List<String> branches;

  /// Redacted command lines executed for this remote.
  final List<String> commands;

  bool get isSuccess => status == RemoteOperationStatus.success;

  bool get isCancelled => status == RemoteOperationStatus.cancelled;

  bool get isFailed => status == RemoteOperationStatus.failed;

  Map<String, Object?> toJson() => <String, Object?>{
        'operation': operation.name,
        'remoteName': remoteName,
        'status': status.name,
        'elapsedMs': elapsed.inMilliseconds,
        'exitCode': exitCode,
        'stdout': stdout,
        'stderr': stderr,
        'errorMessage': errorMessage,
        'branches': branches,
        'commands': commands,
      };

  @override
  String toString() =>
      'RemoteOperationResult(${operation.name} $remoteName ${status.name})';
}

/// Ahead/behind counts for one local branch relative to a remote branch.
class BranchAheadBehind {
  const BranchAheadBehind({
    required this.localBranch,
    required this.remoteBranch,
    required this.ahead,
    required this.behind,
    this.remoteHasBranch = true,
    this.localHasBranch = true,
  });

  final String localBranch;
  final String remoteBranch;
  final int ahead;
  final int behind;
  final bool remoteHasBranch;
  final bool localHasBranch;

  Map<String, Object?> toJson() => <String, Object?>{
        'localBranch': localBranch,
        'remoteBranch': remoteBranch,
        'ahead': ahead,
        'behind': behind,
        'remoteHasBranch': remoteHasBranch,
        'localHasBranch': localHasBranch,
      };
}

/// Ahead/behind matrix row for one remote.
class RemoteStatus {
  const RemoteStatus({
    required this.remoteName,
    required this.branches,
  });

  final String remoteName;
  final List<BranchAheadBehind> branches;

  Map<String, Object?> toJson() => <String, Object?>{
        'remoteName': remoteName,
        'branches': branches.map((b) => b.toJson()).toList(),
      };
}
