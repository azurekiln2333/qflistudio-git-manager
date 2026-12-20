import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:git_multi_remote_core/git_multi_remote_core.dart';
import 'package:git_multi_remote_ui/git_multi_remote_ui.dart';

import '../support/fakes.dart';

/// Minimal backend used to exercise the embedding surface.
class _EchoBackend implements GitBackend {
  _EchoBackend({this.executable = '/usr/bin/git', this.version = '2.47.1'});

  final String? executable;
  final String? version;

  @override
  Future<String?> resolveExecutable() async => executable;

  @override
  Future<String?> version() async => version;

  @override
  Future<GitCommandResult> execute(
    GitCommandRequest request, {
    CancelToken? cancelToken,
  }) async {
    final stdout = request.arguments.first == 'rev-list' ? '0\t0' : 'main';
    return GitCommandResult(
      exitCode: 0,
      stdout: stdout,
      stderr: '',
      elapsed: const Duration(milliseconds: 2),
      command: 'git ${request.arguments.join(' ')}',
      operation: request.operation,
      remoteName: request.remoteName,
    );
  }
}

RepositoryConfig _config() {
  return const RepositoryConfig(
    remotes: <RemoteConfig>[
      RemoteConfig(
        name: 'origin',
        url: 'https://example.com/origin.git',
        branchMappings: <BranchMapping>[
          BranchMapping(localBranch: 'main', remoteBranch: 'main'),
        ],
      ),
    ],
  );
}

OfficialGitInstaller _installer() {
  return OfficialGitInstaller(
    manifestProvider: FakeManifestProvider(
      asset: const InstallerAsset(
        channel: OfficialGitChannel.windowsMinGit,
        displayName: 'MinGit 2.47.1 (64-bit)',
        sourceUrl: 'https://example.com/MinGit-2.47.1-64-bit.zip',
        version: '2.47.1',
        sha256: 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
        archiveKind: ArchiveKind.zip,
      ),
    ),
    httpClient: FakeInstallerHttpClient(bytes: const <int>[1, 2, 3]),
    toolsDirectory: '${Directory.systemTemp.path}/qfli-git-ui-root',
    platformOverride: 'windows',
  );
}

GitMultiRemoteUi _ui({
  GitBackend? backend,
  OfficialGitInstaller? installer,
  GitManagerSurface surface = GitManagerSurface.repositories,
  List<ManagedRepository>? repositories,
  void Function(ManagedRepository)? onSelectRepository,
  VoidCallback? onAddRepository,
  ValueChanged<GitEnvironment>? onInstalled,
  MultiRemoteConfigStore? configStore,
  CredentialVault? credentialVault,
}) {
  final gitBackend = backend ?? _EchoBackend();
  return GitMultiRemoteUi(
    backend: gitBackend,
    orchestrator: MultiRemoteOrchestrator(backend: gitBackend),
    configStore: configStore ?? MemoryConfigStore(config: _config()),
    credentialVault: credentialVault,
    repositories: repositories ??
        <ManagedRepository>[const ManagedRepository(path: '/work/alpha')],
    initialSurface: surface,
    environmentInstaller: installer ?? _installer(),
    onSelectRepository: onSelectRepository,
    onAddRepository: onAddRepository,
    onInstalled: onInstalled,
  );
}

void main() {
  group('GitMultiRemoteUi', () {
    testWidgets('starts on the repository surface with injected services',
        (tester) async {
      await tester.pumpWidget(MaterialApp(home: _ui()));
      await tester.pumpAndSettle();

      expect(find.text('QFLIStudio Git Manager'), findsOneWidget);
      expect(find.text('origin'), findsOneWidget);
      expect(find.text('main → main'), findsOneWidget);
    });

    testWidgets('navigates to the environment surface and back',
        (tester) async {
      await tester.pumpWidget(MaterialApp(home: _ui()));
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(const ValueKey<String>('open-environment-check')),
      );
      await tester.pumpAndSettle();

      expect(find.text('Git environment'), findsOneWidget);
      expect(find.text('Git is installed'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey<String>('environment-back')));
      await tester.pumpAndSettle();

      expect(find.text('QFLIStudio Git Manager'), findsOneWidget);
    });

    testWidgets('can begin directly on the environment surface',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: _ui(
            backend: const MissingGitBackend(),
            surface: GitManagerSurface.environment,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Git is not installed'), findsOneWidget);
      expect(find.text('Missing'), findsOneWidget);
    });

    testWidgets('hides the environment entry when no installer is supplied',
        (tester) async {
      final backend = _EchoBackend();
      await tester.pumpWidget(
        MaterialApp(
          home: GitMultiRemoteUi(
            backend: backend,
            orchestrator: MultiRemoteOrchestrator(backend: backend),
            configStore: MemoryConfigStore(config: _config()),
            repositories: <ManagedRepository>[
              const ManagedRepository(path: '/work/alpha'),
            ],
            initialSurface: GitManagerSurface.environment,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Falls back to the repository surface instead of crashing.
      expect(find.text('QFLIStudio Git Manager'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('open-environment-check')),
        findsNothing,
      );
    });

    testWidgets('forwards repository selection and add callbacks',
        (tester) async {
      final selected = <ManagedRepository>[];
      var added = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: _ui(
            repositories: <ManagedRepository>[
              const ManagedRepository(path: '/work/alpha'),
              const ManagedRepository(path: '/work/beta'),
            ],
            onSelectRepository: selected.add,
            onAddRepository: () => added += 1,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('beta'));
      await tester.pumpAndSettle();
      expect(selected.single.path, '/work/beta');

      await tester.tap(find.byKey(const ValueKey<String>('add-repository-button')));
      await tester.pump();
      expect(added, 1);
    });

    testWidgets('reports a detected Git environment through onInstalled',
        (tester) async {
      final reported = <GitEnvironment>[];
      await tester.pumpWidget(
        MaterialApp(
          home: _ui(
            surface: GitManagerSurface.environment,
            onInstalled: reported.add,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(reported, isNotEmpty);
      expect(reported.first.version, '2.47.1');
    });
  });
}
