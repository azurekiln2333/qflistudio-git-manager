import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:git_manager_app/platform/directory_picker.dart';
import 'package:git_manager_app/shell/environment_probe.dart';
import 'package:git_manager_app/shell/shell_home.dart';
import 'package:git_multi_remote_ui/git_multi_remote_ui.dart';

import 'support/workspace_test_support.dart';

void main() {
  testWidgets('shell shows the environment page when Git is missing',
      (tester) async {
    final sandbox = newSandbox('shell_env_missing_');
    final services = buildTestServices(
      sandbox,
      probeResults: <ShellEnvironmentResult>[
        const ShellEnvironmentResult.missing('not on PATH'),
      ],
    );

    await tester.pumpWidget(
      MaterialApp(home: ShellHome(services: services)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.byType(EnvironmentCheckPage), findsOneWidget);
    expect(find.byType(RepositoryManagerPage), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('shell shows the repository manager when Git is installed',
      (tester) async {
    final sandbox = newSandbox('shell_env_installed_');
    final services = buildTestServices(sandbox);

    await tester.pumpWidget(
      MaterialApp(home: ShellHome(services: services)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.byType(RepositoryManagerPage), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('adding a repository through the picker updates the sidebar',
      (tester) async {
    final sandbox = newSandbox('shell_add_repo_');
    final repo = createRepository(sandbox, name: 'picked');
    final services = buildTestServices(
      sandbox,
      pickerPaths: <String?>[repo.path],
    );

    await tester.pumpWidget(
      MaterialApp(home: ShellHome(services: services)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 50));

    expect(services.workspace.snapshot.registry.repositories, isEmpty);

    final addButton = find.byKey(const ValueKey<String>('add-repository-button'));
    expect(addButton, findsOneWidget);
    await tester.tap(addButton);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(
      services.workspace.snapshot.registry.repositories.single.path,
      repo.path,
    );

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('a non-desktop platform shows the unsupported notice',
      (tester) async {
    final sandbox = newSandbox('shell_unsupported_');
    final services = buildTestServices(sandbox, platformName: 'android');

    await tester.pumpWidget(
      MaterialApp(home: ShellHome(services: services)),
    );
    await tester.pump();

    expect(find.text('Desktop platforms only'), findsOneWidget);
    expect(find.byType(EnvironmentCheckPage), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('a failing probe shows the error view with a retry action',
      (tester) async {
    final sandbox = newSandbox('shell_probe_error_');
    final services = buildTestServices(
      sandbox,
      probeResults: <ShellEnvironmentResult>[
        const ShellEnvironmentResult.installed(
          executablePath: '/usr/bin/git',
          version: '2.47.1',
        ),
      ],
    );

    await tester.pumpWidget(
      MaterialApp(
        home: ShellHome(
          services: ShellServices(
            probe: _ThrowingProbe(),
            backend: services.backend,
            orchestrator: services.orchestrator,
            configStore: services.configStore,
            credentialVault: services.credentialVault,
            environmentInstaller: services.environmentInstaller,
            workspace: services.workspace,
            directoryPicker: const FixedDirectoryPicker(<String?>[]),
            platformName: 'linux',
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('Git environment check failed'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });
}

class _ThrowingProbe implements AppEnvironmentProbe {
  @override
  Future<ShellEnvironmentResult> recheck() async {
    throw StateError('probe exploded');
  }
}
