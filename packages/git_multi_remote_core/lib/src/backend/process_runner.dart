/// Injectable process runner used by the desktop Git CLI backend.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../orchestration/cancel_token.dart';

/// A structured request to run one process.
class ProcessRequest {
  ProcessRequest({
    required this.executable,
    required this.arguments,
    this.workingDirectory,
    Map<String, String>? environment,
    this.includeParentEnvironment = true,
    this.encoding = utf8,
  }) : environment = environment ?? const <String, String>{};

  final String executable;
  final List<String> arguments;
  final String? workingDirectory;
  final Map<String, String> environment;
  final bool includeParentEnvironment;
  final Encoding encoding;

  /// Builds a request with [environment] merged over the parent environment.
  ProcessRequest withEnvironment(Map<String, String> extra) {
    return ProcessRequest(
      executable: executable,
      arguments: arguments,
      workingDirectory: workingDirectory,
      environment: <String, String>{...environment, ...extra},
      includeParentEnvironment: includeParentEnvironment,
      encoding: encoding,
    );
  }

  String get displayCommand {
    final parts = <String>[executable, ...arguments];
    return parts.map(_quoteIfNeeded).join(' ');
  }

  static String _quoteIfNeeded(String value) {
    if (value.isEmpty) return '""';
    if (value.contains(' ')) return '"$value"';
    return value;
  }
}

/// Structured process result.
class ProcessResultData {
  const ProcessResultData({
    required this.exitCode,
    required this.stdout,
    required this.stderr,
    required this.elapsed,
  });

  final int exitCode;
  final String stdout;
  final String stderr;
  final Duration elapsed;

  bool get isSuccess => exitCode == 0;

  ProcessResultData copyWith({
    int? exitCode,
    String? stdout,
    String? stderr,
    Duration? elapsed,
  }) {
    return ProcessResultData(
      exitCode: exitCode ?? this.exitCode,
      stdout: stdout ?? this.stdout,
      stderr: stderr ?? this.stderr,
      elapsed: elapsed ?? this.elapsed,
    );
  }
}

/// Abstraction over process execution so tests can inject fakes.
abstract class ProcessRunner {
  /// Runs [request], honouring [cancelToken] by terminating the process.
  Future<ProcessResultData> run(
    ProcessRequest request, {
    CancelToken? cancelToken,
  });
}

/// Real process runner backed by `dart:io`.
class SystemProcessRunner implements ProcessRunner {
  const SystemProcessRunner();

  @override
  Future<ProcessResultData> run(
    ProcessRequest request, {
    CancelToken? cancelToken,
  }) async {
    cancelToken?.throwIfCancelled();
    final stopwatch = Stopwatch()..start();
    Process process;
    try {
      process = await Process.start(
        request.executable,
        request.arguments,
        workingDirectory: request.workingDirectory,
        environment: request.environment.isEmpty ? null : request.environment,
        includeParentEnvironment: request.includeParentEnvironment,
        runInShell: false,
      );
    } catch (error) {
      stopwatch.stop();
      return ProcessResultData(
        exitCode: -1,
        stdout: '',
        stderr: 'Failed to start ${request.executable}: $error',
        elapsed: stopwatch.elapsed,
      );
    }

    final stdoutBuffer = StringBuffer();
    final stderrBuffer = StringBuffer();
    final stdoutDone = Completer<void>();
    final stderrDone = Completer<void>();

    final stdoutSub = process.stdout
        .transform(request.encoding.decoder)
        .listen(stdoutBuffer.write, onDone: stdoutDone.complete, onError: (_) => stdoutDone.complete());
    final stderrSub = process.stderr
        .transform(request.encoding.decoder)
        .listen(stderrBuffer.write, onDone: stderrDone.complete, onError: (_) => stderrDone.complete());

    var cancelled = false;
    void Function()? removeListener;
    if (cancelToken != null) {
      removeListener = cancelToken.onCancel(() {
        cancelled = true;
        process.kill();
      });
    }

    final exitCode = await process.exitCode;
    await Future.wait<void>(<Future<void>>[stdoutDone.future, stderrDone.future]);
    await stdoutSub.cancel();
    await stderrSub.cancel();
    removeListener?.call();
    stopwatch.stop();

    if (cancelled || (cancelToken?.isCancelled ?? false)) {
      throw OperationCancelledException(
        'git process terminated: ${request.displayCommand}',
      );
    }

    return ProcessResultData(
      exitCode: exitCode,
      stdout: stdoutBuffer.toString(),
      stderr: stderrBuffer.toString(),
      elapsed: stopwatch.elapsed,
    );
  }
}
