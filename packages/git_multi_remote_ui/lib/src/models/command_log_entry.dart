/// Structured, already-redacted log entry rendered by the UI.
library;

import 'package:git_multi_remote_core/git_multi_remote_core.dart';

/// Severity of one structured log line.
enum CommandLogLevel {
  info,
  success,
  warning,
  error;

  static CommandLogLevel fromStatus(RemoteOperationStatus status) {
    switch (status) {
      case RemoteOperationStatus.success:
        return CommandLogLevel.success;
      case RemoteOperationStatus.failed:
        return CommandLogLevel.error;
      case RemoteOperationStatus.cancelled:
      case RemoteOperationStatus.skipped:
        return CommandLogLevel.warning;
    }
  }
}

/// One immutable line in the structured command log.
///
/// Text is redacted before it is stored, so widgets can render it verbatim.
class CommandLogEntry {
  const CommandLogEntry({
    required this.timestamp,
    required this.message,
    this.level = CommandLogLevel.info,
    this.remoteName,
    this.operation,
    this.elapsed,
  });

  final DateTime timestamp;
  final String message;
  final CommandLogLevel level;
  final String? remoteName;
  final GitOperationType? operation;
  final Duration? elapsed;

  /// `HH:mm:ss` timestamp used by the log widget.
  String get clockLabel {
    String two(int value) => value.toString().padLeft(2, '0');
    return '${two(timestamp.hour)}:${two(timestamp.minute)}:${two(timestamp.second)}';
  }

  CommandLogEntry copyWith({
    DateTime? timestamp,
    String? message,
    CommandLogLevel? level,
    String? remoteName,
    GitOperationType? operation,
    Duration? elapsed,
  }) {
    return CommandLogEntry(
      timestamp: timestamp ?? this.timestamp,
      message: message ?? this.message,
      level: level ?? this.level,
      remoteName: remoteName ?? this.remoteName,
      operation: operation ?? this.operation,
      elapsed: elapsed ?? this.elapsed,
    );
  }

  @override
  String toString() => '[$clockLabel] ${remoteName ?? '-'}: $message';
}
