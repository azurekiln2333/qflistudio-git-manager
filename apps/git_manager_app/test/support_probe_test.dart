import 'package:flutter_test/flutter_test.dart';
import 'package:git_manager_app/shell/environment_probe.dart';

import 'support/workspace_test_support.dart';

void main() {
  group('FakeEnvironmentProbe', () {
    test('reports the scripted results in order', () async {
      final probe = FakeEnvironmentProbe(<ShellEnvironmentResult>[
        const ShellEnvironmentResult.missing('not installed'),
        const ShellEnvironmentResult.installed(
          executablePath: '/usr/bin/git',
          version: '2.47.1',
        ),
      ]);

      final first = await probe.recheck();
      final second = await probe.recheck();

      expect(first.status, ShellGitStatus.missing);
      expect(second.status, ShellGitStatus.installed);
      expect(probe.calls, 2);
    });

    test('repeats the last scripted result once the queue is drained',
        () async {
      final probe = FakeEnvironmentProbe(<ShellEnvironmentResult>[
        const ShellEnvironmentResult.missing(),
      ]);

      await probe.recheck();

      expect((await probe.recheck()).status, ShellGitStatus.missing);
      expect((await probe.recheck()).status, ShellGitStatus.missing);
      expect(probe.calls, 3);
    });
  });
}
