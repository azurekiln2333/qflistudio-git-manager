import 'dart:async';
import 'dart:io';

import 'package:git_multi_remote_core/git_multi_remote_core.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import '../support/fake_git_backend.dart';

/// Records requests and replays scripted results.
class ScriptedProcessRunner implements ProcessRunner {
  ScriptedProcessRunner(this.script);

  final Future<ProcessResultData> Function(ProcessRequest request, CancelToken? token) script;

  final List<ProcessRequest> requests = <ProcessRequest>[];

  @override
  Future<ProcessResultData> run(ProcessRequest request, {CancelToken? cancelToken}) async {
    requests.add(request);
    return script(request, cancelToken);
  }
}

void main() {
  group('parseGitVersion', () {
    test('parses plain semantic version', () {
      expect(DesktopGitCliBackend.parseGitVersion('git version 2.47.1'), '2.47.1');
    });

    test('parses Windows vendor suffix', () {
      expect(
        DesktopGitCliBackend.parseGitVersion('git version 2.47.1.windows.1'),
        '2.47.1',
      );
    });

    test('pads missing patch component', () {
      expect(DesktopGitCliBackend.parseGitVersion('git version 2.39'), '2.39.0');
    });

    test('returns null when output is not a git version', () {
      expect(DesktopGitCliBackend.parseGitVersion('not git'), isNull);
    });
  });

  group('compareVersionStrings', () {
    test('compares numeric segments', () {
      expect(compareVersionStrings('2.47.1', '2.20.0'), greaterThan(0));
      expect(compareVersionStrings('2.20.0', '2.20.0'), 0);
      expect(compareVersionStrings('2.19.9', '2.20.0'), lessThan(0));
      expect(compareVersionStrings('2.47', '2.47.0'), 0);
    });
  });

  group('GitEnvironment', () {
    test('installed reports satisfied minimum version', () {
      final env = GitEnvironment.installed(
        executablePath: '/usr/bin/git',
        version: '2.47.1',
      );
      expect(env.isInstalled, isTrue);
      expect(env.meetsMinimumVersion, isTrue);
      expect(env.toJson()['status'], 'installed');
    });

    test('installed downgrades to unsupported for old versions', () {
      final env = GitEnvironment.installed(
        executablePath: '/usr/bin/git',
        version: '2.10.0',
      );
      expect(env.isUnsupported, isTrue);
      expect(env.reason, contains('older'));
    });

    test('missing/unsupported expose reasons', () {
      final missing = GitEnvironment.missing(reason: 'not found');
      expect(missing.isMissing, isTrue);
      expect(missing.meetsMinimumVersion, isFalse);
      final unsupported = GitEnvironment.unsupported(
        reason: 'broken',
        executablePath: '/x/git',
      );
      expect(unsupported.isUnsupported, isTrue);
      expect(unsupported.toJson()['reason'], 'broken');
    });
  });

  group('DesktopGitCliBackend resolution', () {
    test('missing executable reports null and missing environment', () async {
      final backend = DesktopGitCliBackend(
        runner: ScriptedProcessRunner(
          (request, token) async => const ProcessResultData(
            exitCode: 0,
            stdout: 'git version 2.47.1',
            stderr: '',
            elapsed: Duration(milliseconds: 1),
          ),
        ),
        executable: '/definitely/missing/git-binary',
        executableSearchDirectories: const <String>[],
      );
      expect(await backend.resolveExecutable(), isNull);
      expect(await backend.version(), isNull);
      final env = await backend.detectEnvironment();
      expect(env.isMissing, isTrue);
    });

    test('explicit relative executable is resolved via search directories', () async {
      final tempDir = await Directory.systemTemp.createTemp('git-cli-backend-');
      addTearDown(() async {
        try {
          await tempDir.delete(recursive: true);
        } catch (_) {}
      });
      final executableName = Platform.isWindows ? 'git.exe' : 'git';
      final fakeGit = File(p.join(tempDir.path, executableName));
      await fakeGit.writeAsString('binary');

      final backend = DesktopGitCliBackend(
        runner: ScriptedProcessRunner(
          (request, token) async => const ProcessResultData(
            exitCode: 0,
            stdout: 'git version 2.47.1',
            stderr: '',
            elapsed: Duration(milliseconds: 1),
          ),
        ),
        executable: 'git',
        executableSearchDirectories: <String>[tempDir.path],
      );
      expect(await backend.resolveExecutable(), fakeGit.path);
      expect(await backend.version(), '2.47.1');
      final env = await backend.detectEnvironment();
      expect(env.isInstalled, isTrue);
      expect(env.executablePath, fakeGit.path);
    });

    test('version failure downgrades to unsupported', () async {
      final tempDir = await Directory.systemTemp.createTemp('git-cli-backend-');
      addTearDown(() async {
        try {
          await tempDir.delete(recursive: true);
        } catch (_) {}
      });
      final executableName = Platform.isWindows ? 'git.exe' : 'git';
      final fakeGit = File(p.join(tempDir.path, executableName));
      await fakeGit.writeAsString('binary');

      final backend = DesktopGitCliBackend(
        runner: ScriptedProcessRunner(
          (request, token) async => const ProcessResultData(
            exitCode: 1,
            stdout: '',
            stderr: 'error',
            elapsed: Duration(milliseconds: 1),
          ),
        ),
        executable: fakeGit.path,
      );
      final env = await backend.detectEnvironment();
      expect(env.isUnsupported, isTrue);
      expect(env.executablePath, fakeGit.path);
    });
  });

  group('DesktopGitCliBackend execution', () {
    test('passes arguments, working directory, and safe environment', () async {
      final runner = ScriptedProcessRunner(
        (request, token) async => const ProcessResultData(
          exitCode: 0,
          stdout: 'ok',
          stderr: '',
          elapsed: Duration(milliseconds: 2),
        ),
      );
      final backend = DesktopGitCliBackend(
        runner: runner,
        executable: '/usr/bin/git',
      );
      final result = await backend.execute(
        GitCommandRequest(
          arguments: const <String>['status', '--short'],
          repositoryPath: '/repo',
          operation: GitOperationType.status,
          remoteName: 'origin',
          environment: const <String, String>{'GIT_TRACE': '0'},
        ),
      );
      final request = runner.requests.single;
      expect(request.executable, '/usr/bin/git');
      expect(request.arguments, <String>['status', '--short']);
      expect(request.workingDirectory, '/repo');
      expect(request.environment['GIT_TERMINAL_PROMPT'], '0');
      expect(request.environment['GIT_OPTIONAL_LOCKS'], '0');
      expect(request.environment['GIT_TRACE'], '0');
      expect(result.isSuccess, isTrue);
      expect(result.command, contains('status'));
      expect(result.operation, GitOperationType.status);
      expect(result.remoteName, 'origin');
    });

    test('redacts credentials from stdout and stderr', () async {
      final runner = ScriptedProcessRunner(
        (request, token) async => const ProcessResultData(
          exitCode: 1,
          stdout: 'https://user:tok@example.com/repo.git failed',
          stderr: 'password=hunter2 rejected',
          elapsed: Duration(milliseconds: 2),
        ),
      );
      final backend = DesktopGitCliBackend(
        runner: runner,
        executable: '/usr/bin/git',
        secrets: const <String>['hunter2'],
      );
      final result = await backend.execute(
        GitCommandRequest(
          arguments: const <String>['fetch', 'origin'],
          repositoryPath: '/repo',
          allowFailure: true,
        ),
      );
      expect(result.stdout, isNot(contains('tok')));
      expect(result.stderr, isNot(contains('hunter2')));
      expect(result.exitCode, 1);
      expect(result.primaryMessage, contains('rejected'));
    });

    test('throws GitCommandException on non-zero exit unless allowed', () async {
      final runner = ScriptedProcessRunner(
        (request, token) async => const ProcessResultData(
          exitCode: 128,
          stdout: '',
          stderr: 'fatal: not a git repository',
          elapsed: Duration(milliseconds: 2),
        ),
      );
      final backend = DesktopGitCliBackend(
        runner: runner,
        executable: '/usr/bin/git',
      );
      await expectLater(
        backend.execute(
          GitCommandRequest(arguments: const <String>['status'], repositoryPath: '/repo'),
        ),
        throwsA(
          isA<GitCommandException>()
              .having((e) => e.exitCode, 'exitCode', 128)
              .having((e) => e.message, 'message', contains('not a git repository')),
        ),
      );
    });

    test('cancelled token prevents execution', () async {
      final runner = ScriptedProcessRunner(
        (request, token) async => const ProcessResultData(
          exitCode: 0,
          stdout: '',
          stderr: '',
          elapsed: Duration(milliseconds: 1),
        ),
      );
      final backend = DesktopGitCliBackend(
        runner: runner,
        executable: '/usr/bin/git',
      );
      final token = CancelToken()..cancel();
      await expectLater(
        backend.execute(
          GitCommandRequest(arguments: const <String>['status'], repositoryPath: '/repo'),
          cancelToken: token,
        ),
        throwsA(isA<OperationCancelledException>()),
      );
      expect(runner.requests, isEmpty);
    });

    test('process start failure returns failed result', () async {
      const runner = SystemProcessRunner();
      final result = await runner.run(
        ProcessRequest(
          executable: '/definitely/missing/git-binary',
          arguments: const <String>['--version'],
        ),
      );
      expect(result.isSuccess, isFalse);
      expect(result.stderr, contains('Failed to start'));
    });
  });

  group('helper okResult', () {
    test('produces success result without process', () {
      final result = okResult(
        const GitCommandRequest(arguments: <String>['status'], repositoryPath: '/repo'),
      );
      expect(result.isSuccess, isTrue);
      expect(result.command, 'git status');
    });
  });

  group('FakeGitBackend', () {
    test('records calls and honours cancel tokens', () async {
      final backend = FakeGitBackend();
      await backend.execute(
        GitCommandRequest(arguments: const <String>['remote'], repositoryPath: '/repo'),
      );
      expect(backend.callsFor('remote').length, 1);
      final token = CancelToken()..cancel();
      await expectLater(
        backend.execute(
          GitCommandRequest(arguments: const <String>['fetch'], repositoryPath: '/repo'),
          cancelToken: token,
        ),
        throwsA(isA<OperationCancelledException>()),
      );
    });

    test('injected errors propagate', () async {
      final backend = FakeGitBackend()
        ..errors['push'] = StateError('boom');
      await expectLater(
        backend.execute(
          GitCommandRequest(arguments: const <String>['push'], repositoryPath: '/repo'),
        ),
        throwsA(isA<StateError>()),
      );
    });

    test('gates allow awaiting concurrency control', () async {
      final backend = FakeGitBackend();
      final gate = Completer<void>();
      backend.gates['fetch'] = gate.future;
      final future = backend.execute(
        GitCommandRequest(arguments: const <String>['fetch'], repositoryPath: '/repo'),
      );
      var completed = false;
      unawaited(future.then((_) => completed = true));
      await pumpEventQueue();
      expect(completed, isFalse);
      gate.complete();
      await future;
      expect(completed, isTrue);
    });
  });
}
