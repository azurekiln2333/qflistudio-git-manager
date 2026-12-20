import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:git_multi_remote_core/git_multi_remote_core.dart';
import 'package:git_multi_remote_ui/git_multi_remote_ui.dart';

import '../support/fakes.dart';

InstallerAsset _zipAsset({String? sha256}) {
  return InstallerAsset(
    channel: OfficialGitChannel.windowsMinGit,
    displayName: 'MinGit 2.47.1 (64-bit)',
    sourceUrl: 'https://example.com/MinGit-2.47.1-64-bit.zip',
    version: '2.47.1',
    sha256: sha256 ?? 'a' * 64,
    archiveKind: ArchiveKind.zip,
  );
}

OfficialGitInstaller _installer({
  InstallerAsset? asset,
  List<int> bytes = const <int>[1, 2, 3],
}) {
  return OfficialGitInstaller(
    manifestProvider: FakeManifestProvider(asset: asset ?? _zipAsset()),
    httpClient: FakeInstallerHttpClient(bytes: bytes),
    toolsDirectory: '${Directory.systemTemp.path}/qfli-git-ui-env',
    platformOverride: 'windows',
  );
}

Widget _page({
  required GitBackend backend,
  InstallerAsset? asset,
  OfficialGitInstaller? installer,
  ValueChanged<GitEnvironment>? onInstalled,
  VoidCallback? onBack,
}) {
  return MaterialApp(
    home: EnvironmentCheckPage(
      backend: backend,
      installer: installer ?? _installer(asset: asset),
      onInstalled: onInstalled,
      onBack: onBack,
    ),
  );
}

void main() {
  group('EnvironmentCheckPage', () {
    testWidgets('shows the installed state with path and version',
        (tester) async {
      await tester.pumpWidget(
        _page(
          backend: FakeGitBackend(
            executable: '/usr/bin/git',
            reportedVersion: '2.47.1',
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Git is installed'), findsOneWidget);
      expect(
        tester
            .widget<SelectableText>(
              find.byKey(const ValueKey<String>('environment-path-value')),
            )
            .data,
        '/usr/bin/git',
      );
      expect(
        tester
            .widget<SelectableText>(
              find.byKey(const ValueKey<String>('environment-version-value')),
            )
            .data,
        '2.47.1',
      );
      expect(find.text('Installed'), findsOneWidget);
    });

    testWidgets('shows the missing state and the official install affordance',
        (tester) async {
      await tester.pumpWidget(
        _page(backend: const MissingGitBackend()),
      );
      await tester.pumpAndSettle();

      expect(find.text('Git is not installed'), findsOneWidget);
      expect(find.text('Missing'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('environment-install-button')),
        findsOneWidget,
      );
      expect(
        tester
            .widget<SelectableText>(
              find.byKey(const ValueKey<String>('official-source-url')),
            )
            .data,
        contains('MinGit-2.47.1'),
      );
      expect(
        find.byKey(const ValueKey<String>('official-source-verification')),
        findsOneWidget,
      );
    });

    testWidgets('shows the unsupported state with its reason', (tester) async {
      await tester.pumpWidget(
        _page(backend: FakeGitBackend(executable: '/usr/bin/git')),
      );
      await tester.pumpAndSettle();

      expect(find.text('Git needs attention'), findsOneWidget);
      expect(find.text('Unsupported'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('environment-reason-text')),
        findsOneWidget,
      );
    });

    testWidgets('guided package flow shows the official command',
        (tester) async {
      const asset = InstallerAsset(
        channel: OfficialGitChannel.linuxDistributionPackage,
        displayName: 'Git (apt)',
        sourceUrl: 'https://git-scm.com/download/linux',
        version: 'distribution',
        verification: InstallerVerification.packageManager,
        archiveKind: ArchiveKind.raw,
        packageManager: 'apt',
        installCommand: <String>['sudo', 'apt-get', 'install', '-y', 'git'],
        requiresElevation: true,
      );
      await tester.pumpWidget(
        _page(backend: const MissingGitBackend(), asset: asset),
      );
      await tester.pumpAndSettle();

      expect(
        tester
            .widget<SelectableText>(
              find.byKey(const ValueKey<String>('official-source-command')),
            )
            .data,
        'sudo apt-get install -y git',
      );
      expect(find.textContaining('signed/verified package metadata'),
          findsOneWidget);
    });

    testWidgets('reports an installed environment through onInstalled',
        (tester) async {
      final reported = <GitEnvironment>[];
      await tester.pumpWidget(
        _page(
          backend: FakeGitBackend(
            executable: '/usr/bin/git',
            reportedVersion: '2.47.1',
          ),
          onInstalled: reported.add,
        ),
      );
      await tester.pumpAndSettle();

      expect(reported, isNotEmpty);
      expect(reported.first.executablePath, '/usr/bin/git');
    });

    testWidgets('re-check re-runs detection', (tester) async {
      var version = '2.20.0';
      final backend = FakeGitBackend(
        executable: '/usr/bin/git',
        reportedVersion: version,
      );
      await tester.pumpWidget(_page(backend: backend));
      await tester.pumpAndSettle();

      expect(
        tester
            .widget<SelectableText>(
              find.byKey(const ValueKey<String>('environment-version-value')),
            )
            .data,
        '2.20.0',
      );

      version = '2.47.1';
      await tester.tap(
        find.byKey(const ValueKey<String>('environment-recheck')),
      );
      await tester.pumpAndSettle();

      expect(
        tester
            .widget<SelectableText>(
              find.byKey(const ValueKey<String>('environment-version-value')),
            )
            .data,
        '2.47.1',
      );
    });

    testWidgets('renders a back affordance when a callback is supplied',
        (tester) async {
      var back = 0;
      await tester.pumpWidget(
        _page(backend: const MissingGitBackend(), onBack: () => back += 1),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey<String>('environment-back')));
      await tester.pump();
      expect(back, 1);
    });

    testWidgets('blocks automatic install when no trusted digest exists',
        (tester) async {
      const asset = InstallerAsset(
        channel: OfficialGitChannel.windowsMinGit,
        displayName: 'MinGit (no digest)',
        sourceUrl: 'https://example.com/MinGit.zip',
        version: '2.47.1',
        archiveKind: ArchiveKind.zip,
      );
      await tester.pumpWidget(
        _page(backend: const MissingGitBackend(), asset: asset),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('official-source-blocked-text')),
        findsOneWidget,
      );
      final button = tester.widget<FilledButton>(
        find.byKey(const ValueKey<String>('environment-install-button')),
      );
      expect(button.onPressed, isNull);
    });

    testWidgets('fails closed on checksum mismatch and shows the outcome',
        (tester) async {
      await tester.pumpWidget(
        _page(
          backend: const MissingGitBackend(),
          asset: _zipAsset(sha256: 'b' * 64),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(const ValueKey<String>('environment-install-button')),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('installer-result-card')),
        findsOneWidget,
      );
      expect(
        tester
            .widget<Text>(
              find.byKey(const ValueKey<String>('installer-result-message')),
            )
            .data,
        contains('SHA-256 mismatch'),
      );
    });
  });
}
