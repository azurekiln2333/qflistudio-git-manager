import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:git_manager_app/app.dart';
import 'package:git_manager_app/app_wiring.dart';
import 'package:git_manager_app/shell/environment_probe.dart';
import 'package:git_multi_remote_ui/git_multi_remote_ui.dart';

import 'support/workspace_test_support.dart';

void main() {
  testWidgets('app boots and renders the environment-check page when Git is missing',
      (tester) async {
    final sandbox = newSandbox('app_smoke_missing_');
    final services = buildTestServices(
      sandbox,
      probeResults: <ShellEnvironmentResult>[
        const ShellEnvironmentResult.missing('not on PATH'),
      ],
    );
    final dependencies = TestGitManagerDependencies(services: services);

    await tester.pumpWidget(GitManagerApp(dependencies: dependencies));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.byKey(const ValueKey<String>('official-source-card')),
        findsOneWidget);
    expect(find.byType(EnvironmentCheckPage), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('app renders the repository manager when Git is installed',
      (tester) async {
    final sandbox = newSandbox('app_smoke_installed_');
    final services = buildTestServices(
      sandbox,
      probeResults: <ShellEnvironmentResult>[
        const ShellEnvironmentResult.installed(
          executablePath: '/usr/bin/git',
          version: '2.47.1',
        ),
      ],
    );
    final dependencies = TestGitManagerDependencies(services: services);

    await tester.pumpWidget(GitManagerApp(dependencies: dependencies));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.byType(RepositoryManagerPage), findsOneWidget);
    expect(find.byType(EnvironmentCheckPage), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('a non-desktop platform shows the unsupported notice',
      (tester) async {
    final sandbox = newSandbox('app_smoke_android_');
    final services = buildTestServices(
      sandbox,
      platformName: 'android',
      probeResults: <ShellEnvironmentResult>[
        const ShellEnvironmentResult.installed(
          executablePath: '/usr/bin/git',
          version: '2.47.1',
        ),
      ],
    );

    await tester.pumpWidget(
      GitManagerApp(
        dependencies: TestGitManagerDependencies(services: services),
      ),
    );
    await tester.pump();

    expect(find.text('Desktop platforms only'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('disposes workspace when the app is unmounted', (tester) async {
    final sandbox = newSandbox('app_smoke_dispose_');
    final services = buildTestServices(sandbox);
    final dependencies = TestGitManagerDependencies(services: services);

    await tester.pumpWidget(GitManagerApp(dependencies: dependencies));
    await tester.pump();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();

    expect(tester.takeException(), isNull);
  });
}
