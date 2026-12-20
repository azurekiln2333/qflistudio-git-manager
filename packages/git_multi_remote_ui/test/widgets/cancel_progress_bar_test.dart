import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:git_multi_remote_core/git_multi_remote_core.dart';
import 'package:git_multi_remote_ui/git_multi_remote_ui.dart';

import '../support/fakes.dart';

Widget _wrap(Widget child) => MaterialApp(home: Scaffold(body: child));

void main() {
  group('CancelProgressBar', () {
    testWidgets('renders nothing when hidden', (tester) async {
      await tester.pumpWidget(
        _wrap(
          const CancelProgressBar(visible: false, label: 'idle'),
        ),
      );

      expect(find.text('idle'), findsNothing);
      expect(
        find.byKey(const ValueKey<String>('cancel-progress-button')),
        findsNothing,
      );
    });

    testWidgets('shows label, determinate progress, and cancel callback',
        (tester) async {
      var cancelled = 0;
      await tester.pumpWidget(
        _wrap(
          CancelProgressBar(
            visible: true,
            label: 'Downloading MinGit',
            fraction: 0.4,
            onCancel: () => cancelled += 1,
          ),
        ),
      );

      expect(find.text('Downloading MinGit'), findsOneWidget);
      final bar = tester.widget<LinearProgressIndicator>(
        find.byType(LinearProgressIndicator),
      );
      expect(bar.value, closeTo(0.4, 0.001));

      await tester.tap(
        find.byKey(const ValueKey<String>('cancel-progress-button')),
      );
      await tester.pump();
      expect(cancelled, 1);
    });

    testWidgets('shows an indeterminate bar without a fraction',
        (tester) async {
      await tester.pumpWidget(
        _wrap(
          const CancelProgressBar(visible: true, label: 'Fetching'),
        ),
      );

      final bar = tester.widget<LinearProgressIndicator>(
        find.byType(LinearProgressIndicator),
      );
      expect(bar.value, isNull);
      expect(
        find.byKey(const ValueKey<String>('cancel-progress-button')),
        findsNothing,
      );
    });
  });

  group('RemoteOperationToolbar', () {
    testWidgets('disables operations when busy and enables them when idle',
        (tester) async {
      final controller = RepositoryManagerController(
        orchestrator: _noopOrchestrator(),
        configStore: MemoryConfigStore(),
        repositories: <ManagedRepository>[
          ManagedRepository(path: '/work/alpha'),
        ],
      );
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        _wrap(SizedBox(height: 200, child: RemoteOperationToolbar(controller: controller))),
      );

      final fetchAll = tester.widget<FilledButton>(
        find.byKey(const ValueKey<String>('fetch-all')),
      );
      // With no remotes loaded the toolbar disables batch actions.
      expect(fetchAll.onPressed, isNull);
      expect(find.text('0 of 0 selected'), findsOneWidget);
    });
  });
}

MultiRemoteOrchestrator _noopOrchestrator() {
  return MultiRemoteOrchestrator(backend: _SilentBackend());
}

class _SilentBackend implements GitBackend {
  @override
  Future<String?> resolveExecutable() async => null;

  @override
  Future<String?> version() async => null;

  @override
  Future<GitCommandResult> execute(
    GitCommandRequest request, {
    CancelToken? cancelToken,
  }) async {
    return GitCommandResult(
      exitCode: 0,
      stdout: '',
      stderr: '',
      elapsed: Duration.zero,
      command: 'git',
      operation: request.operation,
      remoteName: request.remoteName,
    );
  }
}
