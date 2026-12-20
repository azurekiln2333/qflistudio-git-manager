import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:git_multi_remote_core/git_multi_remote_core.dart';
import 'package:git_multi_remote_ui/git_multi_remote_ui.dart';

import '../support/fakes.dart';

const _version = '2.47.1';

InstallerAsset _zipAsset({String? sha256}) {
  return InstallerAsset(
    channel: OfficialGitChannel.windowsMinGit,
    displayName: 'MinGit $_version (64-bit)',
    sourceUrl: 'https://example.com/MinGit-$_version-64-bit.zip',
    version: _version,
    sha256: sha256 ?? 'a' * 64,
    archiveKind: ArchiveKind.zip,
  );
}

OfficialGitInstaller _installer({
  InstallerAsset? asset,
  required List<int> bytes,
  String? platform,
  void Function(int, int?)? onProgress,
}) {
  return OfficialGitInstaller(
    manifestProvider: FakeManifestProvider(asset: asset ?? _zipAsset()),
    httpClient: FakeInstallerHttpClient(
      bytes: bytes,
      onProgress: onProgress,
    ),
    toolsDirectory: '${Directory.systemTemp.path}/qfli-git-ui-tools',
    platformOverride: platform ?? 'windows',
  );
}

void main() {
  group('EnvironmentCheckController', () {
    test('detects an installed Git through the injected backend', () async {
      final controller = EnvironmentCheckController(
        backend: FakeGitBackend(
          executable: '/usr/bin/git',
          reportedVersion: _version,
        ),
        installer: _installer(bytes: const <int>[1, 2, 3]),
      );
      addTearDown(controller.dispose);

      await controller.detect();

      expect(controller.environment!.status, GitEnvironmentStatus.installed);
      expect(controller.environment!.executablePath, '/usr/bin/git');
      expect(controller.environment!.version, _version);
      expect(controller.isBusy, isFalse);
      expect(controller.statusMessage, contains('/usr/bin/git'));
    });

    test('reports a missing Git with an actionable reason', () async {
      final controller = EnvironmentCheckController(
        backend: const MissingGitBackend(),
        installer: _installer(bytes: const <int>[1]),
      );
      addTearDown(controller.dispose);

      await controller.detect();

      expect(controller.isMissing, isTrue);
      expect(controller.statusMessage, contains('not found'));
      expect(controller.environment!.executablePath, isNull);
    });

    test('reports unsupported Git when the version probe fails', () async {
      final controller = EnvironmentCheckController(
        backend: FakeGitBackend(executable: '/usr/bin/git'),
        installer: _installer(bytes: const <int>[1]),
      );
      addTearDown(controller.dispose);

      await controller.detect();

      expect(controller.isUnsupported, isTrue);
      expect(controller.statusMessage, contains('git --version'));
    });

    test('uses a host-supplied detector when provided', () async {
      var calls = 0;
      final controller = EnvironmentCheckController(
        backend: const MissingGitBackend(),
        installer: _installer(bytes: const <int>[1]),
        environmentDetector: () async {
          calls += 1;
          return GitEnvironment.installed(
            executablePath: '/custom/git',
            version: _version,
          );
        },
      );
      addTearDown(controller.dispose);

      await controller.detect();

      expect(calls, 1);
      expect(controller.environment!.executablePath, '/custom/git');
    });

    test('resolves the official asset for the platform', () async {
      final controller = EnvironmentCheckController(
        backend: const MissingGitBackend(),
        installer: _installer(bytes: const <int>[1]),
      );
      addTearDown(controller.dispose);

      await controller.resolveAsset();

      expect(controller.asset, isNotNull);
      expect(controller.asset!.displayName, contains('MinGit'));
      expect(controller.canDownload, isTrue);
    });

    test('marks package-manager assets as guided flows', () async {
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
      final controller = EnvironmentCheckController(
        backend: const MissingGitBackend(),
        installer: _installer(asset: asset, bytes: const <int>[1]),
        platformLabel: 'Linux',
      );
      addTearDown(controller.dispose);

      await controller.resolveAsset();

      expect(controller.isGuidedPackageFlow, isTrue);
      expect(controller.canDownload, isTrue);
      expect(controller.platformLabel, 'Linux');
    });

    test('fails closed on a checksum mismatch without installing', () async {
      final asset = _zipAsset(sha256: 'b' * 64);
      final controller = EnvironmentCheckController(
        backend: const MissingGitBackend(),
        installer: _installer(asset: asset, bytes: <int>[9, 9, 9]),
      );
      addTearDown(controller.dispose);

      await controller.install();

      expect(controller.phase, EnvironmentPhase.failed);
      expect(controller.result, isNotNull);
      expect(controller.result!.isSuccess, isFalse);
      expect(controller.result!.message, contains('SHA-256 mismatch'));
    });

    test('reports a missing authoritative checksum as needs-user-action',
        () async {
      const asset = InstallerAsset(
        channel: OfficialGitChannel.windowsMinGit,
        displayName: 'MinGit (no digest)',
        sourceUrl: 'https://example.com/MinGit.zip',
        version: '2.47.1',
        archiveKind: ArchiveKind.zip,
      );
      final controller = EnvironmentCheckController(
        backend: const MissingGitBackend(),
        installer: _installer(asset: asset, bytes: const <int>[1]),
      );
      addTearDown(controller.dispose);

      await controller.install();

      expect(controller.phase, EnvironmentPhase.needsUserAction);
      expect(controller.result!.needsUserAction, isTrue);
    });

    test('re-check refreshes the detected environment', () async {
      var version = '2.20.0';
      final backend = FakeGitBackend(
        executable: '/usr/bin/git',
        reportedVersion: version,
      );
      final controller = EnvironmentCheckController(
        backend: backend,
        installer: _installer(bytes: const <int>[1]),
      );
      addTearDown(controller.dispose);

      await controller.detect();
      expect(controller.environment!.version, '2.20.0');

      version = '2.47.1';
      await controller.recheck();
      expect(controller.statusMessage, contains('2.47.1'));
    });

    test('cancel is idempotent and safe when idle', () {
      final controller = EnvironmentCheckController(
        backend: const MissingGitBackend(),
        installer: _installer(bytes: const <int>[1]),
      );
      addTearDown(controller.dispose);

      controller.cancel();
      controller.cancel();

      expect(controller.phase, EnvironmentPhase.idle);
    });
  });
}
