import 'package:flutter_test/flutter_test.dart';
import 'package:git_manager_app/shell/app_home.dart';
import 'package:git_manager_app/shell/environment_probe.dart';

void main() {
  group('resolveShellRoute', () {
    test('a null result means the probe is still running', () {
      expect(resolveShellRoute(null), ShellRoute.probing);
    });

    test('an unknown result means the probe is still running', () {
      expect(
        resolveShellRoute(const ShellEnvironmentResult.unknown()),
        ShellRoute.probing,
      );
    });

    test('installed Git shows the repository manager', () {
      const result = ShellEnvironmentResult.installed(
        executablePath: '/usr/bin/git',
        version: '2.47.1',
      );

      expect(resolveShellRoute(result), ShellRoute.repositoryManager);
    });

    test('missing Git shows the environment-check page', () {
      const result = ShellEnvironmentResult.missing('not on PATH');

      expect(resolveShellRoute(result), ShellRoute.environmentCheck);
    });

    test('unsupported Git shows the environment-check page', () {
      const result = ShellEnvironmentResult.unsupported('too old');

      expect(resolveShellRoute(result), ShellRoute.environmentCheck);
    });

    test('a failed probe shows the error route', () {
      const result = ShellEnvironmentResult.failed('boom');

      expect(resolveShellRoute(result), ShellRoute.probeError);
    });
  });

  group('ShellEnvironmentResult', () {
    test('an installed result does not need the environment page', () {
      const result = ShellEnvironmentResult.installed(
        executablePath: '/usr/bin/git',
        version: '2.47.1',
      );

      expect(result.isInstalled, isTrue);
      expect(result.needsEnvironmentPage, isFalse);
    });

    test('every non-installed result needs the environment page', () {
      const results = <ShellEnvironmentResult>[
        ShellEnvironmentResult.unknown(),
        ShellEnvironmentResult.missing(),
        ShellEnvironmentResult.unsupported(),
        ShellEnvironmentResult.failed(),
      ];

      for (final result in results) {
        expect(result.needsEnvironmentPage, isTrue, reason: result.status.name);
      }
    });

    test('copyWith keeps untouched fields', () {
      const result = ShellEnvironmentResult.installed(
        executablePath: '/usr/bin/git',
        version: '2.47.1',
      );

      final updated = result.copyWith(message: 'note');

      expect(updated.executablePath, '/usr/bin/git');
      expect(updated.version, '2.47.1');
      expect(updated.message, 'note');
      expect(updated.status, ShellGitStatus.installed);
    });
  });
}
