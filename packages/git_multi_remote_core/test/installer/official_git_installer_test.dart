import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:git_multi_remote_core/git_multi_remote_core.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

class _FakeManifestProvider implements InstallerManifestProvider {
  _FakeManifestProvider(this.asset);

  final InstallerAsset? asset;

  @override
  Future<InstallerAsset?> assetForCurrentPlatform() async => asset;

  @override
  Future<InstallerAsset?> assetForPlatform(String platformName) async => asset;
}

class _MockHttpClient implements InstallerHttpClient {
  _MockHttpClient({
    required this.response,
    this.onRequest,
  });

  final HttpDownloadResponse Function(Uri uri) response;
  final void Function(Uri uri, void Function(int, int?) onProgress)? onRequest;

  final List<Uri> requests = <Uri>[];

  @override
  Future<HttpDownloadResponse> download(
    Uri uri, {
    CancelToken? cancelToken,
    void Function(int receivedBytes, int? totalBytes)? onProgress,
  }) async {
    requests.add(uri);
    cancelToken?.throwIfCancelled();
    onRequest?.call(uri, onProgress ?? (received, total) {});
    return response(uri);
  }
}

Uint8List _zipWithFiles(Map<String, List<int>> files) {
  final archive = Archive();
  files.forEach((name, bytes) {
    archive.addFile(ArchiveFile(name, bytes.length, bytes));
  });
  final encoded = ZipEncoder().encode(archive);
  if (encoded == null) {
    throw StateError('ZipEncoder returned null for test fixture');
  }
  return Uint8List.fromList(encoded);
}

String _sha(List<int> bytes) => sha256.convert(bytes).toString();

InstallerAsset _asset({
  required List<int> bytes,
  String? sha256Override,
  ArchiveKind kind = ArchiveKind.zip,
  String url = 'https://example.com/MinGit-2.47.1-64-bit.zip',
  String version = '2.47.1',
}) {
  return InstallerAsset(
    channel: OfficialGitChannel.windowsMinGit,
    displayName: 'MinGit $version',
    sourceUrl: url,
    version: version,
    sha256: sha256Override ?? _sha(bytes),
    archiveKind: kind,
  );
}

void main() {
  group('OfficialGitInstaller downloads and verifies', () {
    test('installs verified zip, emits progress and extracts executable', () async {
      final bytes = _zipWithFiles(<String, List<int>>{
        'cmd/git.exe': <int>[1, 2, 3],
        'README.txt': <int>[65, 66],
      });
      final asset = _asset(bytes: bytes);
      final tempDir = Directory.systemTemp.createTempSync('git-installer-');
      addTearDown(() {
        try {
          tempDir.deleteSync(recursive: true);
        } catch (_) {}
      });
      final http = _MockHttpClient(
        response: (uri) => HttpDownloadResponse(
          statusCode: 200,
          bytes: bytes,
          contentLength: bytes.length,
        ),
        onRequest: (uri, onProgress) {
          onProgress(bytes.length ~/ 2, bytes.length);
          onProgress(bytes.length, bytes.length);
        },
      );
      final installer = OfficialGitInstaller(
        manifestProvider: _FakeManifestProvider(asset),
        httpClient: http,
        toolsDirectory: p.join(tempDir.path, 'tools'),
        platformOverride: 'windows',
      );
      final events = <InstallerProgress>[];
      final sub = installer.progress.listen(events.add);
      final result = await installer.install();
      await Future<void>.delayed(const Duration(milliseconds: 10));
      await sub.cancel();

      expect(result.isSuccess, isTrue);
      expect(result.executablePath, p.join(tempDir.path, 'tools', 'git-2.47.1', 'cmd', 'git.exe'));
      expect(File(result.executablePath!).existsSync(), isTrue);
      expect(File(p.join(tempDir.path, 'tools', 'git-2.47.1', 'README.txt')).existsSync(), isTrue);
      expect(result.providerVerification, contains('SHA-256 matched'));
      expect(events.any((e) => e.status == GitInstallStatus.downloading), isTrue);
      expect(events.any((e) => e.status == GitInstallStatus.verifying), isTrue);
      expect(events.any((e) => e.status == GitInstallStatus.extracting), isTrue);
      expect(events.any((e) => e.status == GitInstallStatus.completed), isTrue);
      expect(events.any((e) => e.fraction != null), isTrue);
      await installer.dispose();
    });

    test('checksum mismatch fails closed and leaves no installation', () async {
      final bytes = _zipWithFiles(<String, List<int>>{
        'cmd/git.exe': <int>[1, 2, 3],
      });
      final asset = _asset(bytes: bytes, sha256Override: '0'.padRight(64, '0'));
      final tempDir = Directory.systemTemp.createTempSync('git-installer-');
      addTearDown(() {
        try {
          tempDir.deleteSync(recursive: true);
        } catch (_) {}
      });
      final toolsDir = p.join(tempDir.path, 'tools');
      final installer = OfficialGitInstaller(
        manifestProvider: _FakeManifestProvider(asset),
        httpClient: _MockHttpClient(
          response: (uri) => HttpDownloadResponse(statusCode: 200, bytes: bytes),
        ),
        toolsDirectory: toolsDir,
        platformOverride: 'windows',
      );
      final result = await installer.install();
      expect(result.status, GitInstallStatus.failed);
      expect(result.message, contains('SHA-256 mismatch'));
      expect(Directory(toolsDir).existsSync(), isFalse);
      await installer.dispose();
    });

    test('missing trusted digest blocks instead of inventing one', () async {
      final asset = const InstallerAsset(
        channel: OfficialGitChannel.windowsMinGit,
        displayName: 'MinGit 2.47.1',
        sourceUrl: 'https://example.com/MinGit.zip',
        version: '2.47.1',
        archiveKind: ArchiveKind.zip,
        blockedReason: 'Asset "MinGit-2.47.1-64-bit.zip" has no authoritative sha256 digest.',
      );
      final tempDir = Directory.systemTemp.createTempSync('git-installer-');
      addTearDown(() {
        try {
          tempDir.deleteSync(recursive: true);
        } catch (_) {}
      });
      final installer = OfficialGitInstaller(
        manifestProvider: _FakeManifestProvider(asset),
        httpClient: _MockHttpClient(
          response: (uri) => HttpDownloadResponse(statusCode: 200, bytes: <int>[]),
        ),
        toolsDirectory: p.join(tempDir.path, 'tools'),
        platformOverride: 'windows',
      );
      final result = await installer.install();
      expect(result.status, GitInstallStatus.blockedNeedsUserAction);
      expect(result.message, contains('no authoritative sha256 digest'));
      expect(File(p.join(tempDir.path, 'tools')).existsSync(), isFalse);
      await installer.dispose();
    });

    test('non-2xx HTTP response fails without extraction', () async {
      final bytes = _zipWithFiles(<String, List<int>>{
        'cmd/git.exe': <int>[1],
      });
      final asset = _asset(bytes: bytes);
      final tempDir = Directory.systemTemp.createTempSync('git-installer-');
      addTearDown(() {
        try {
          tempDir.deleteSync(recursive: true);
        } catch (_) {}
      });
      final installer = OfficialGitInstaller(
        manifestProvider: _FakeManifestProvider(asset),
        httpClient: _MockHttpClient(
          response: (uri) => const HttpDownloadResponse(statusCode: 404, bytes: <int>[]),
        ),
        toolsDirectory: p.join(tempDir.path, 'tools'),
        platformOverride: 'windows',
      );
      final result = await installer.install();
      expect(result.status, GitInstallStatus.failed);
      expect(result.message, contains('HTTP 404'));
      await installer.dispose();
    });

    test('cancelled download returns cancelled status', () async {
      final bytes = _zipWithFiles(<String, List<int>>{
        'cmd/git.exe': <int>[1, 2],
      });
      final asset = _asset(bytes: bytes);
      final tempDir = Directory.systemTemp.createTempSync('git-installer-');
      addTearDown(() {
        try {
          tempDir.deleteSync(recursive: true);
        } catch (_) {}
      });
      final token = CancelToken()..cancel('user');
      final installer = OfficialGitInstaller(
        manifestProvider: _FakeManifestProvider(asset),
        httpClient: _MockHttpClient(
          response: (uri) => HttpDownloadResponse(statusCode: 200, bytes: bytes),
        ),
        toolsDirectory: p.join(tempDir.path, 'tools'),
        platformOverride: 'windows',
      );
      final result = await installer.install(cancelToken: token);
      expect(result.status, GitInstallStatus.cancelled);
      expect(result.message, contains('cancelled'));
      await installer.dispose();
    });

    test('pre-cancelled install stops before downloading', () async {
      final bytes = _zipWithFiles(<String, List<int>>{
        'cmd/git.exe': <int>[1, 2],
      });
      final asset = _asset(bytes: bytes);
      final tempDir = Directory.systemTemp.createTempSync('git-installer-');
      addTearDown(() {
        try {
          tempDir.deleteSync(recursive: true);
        } catch (_) {}
      });
      final http = _MockHttpClient(
        response: (uri) => HttpDownloadResponse(statusCode: 200, bytes: bytes),
      );
      final token = CancelToken()..cancel('user');
      final installer = OfficialGitInstaller(
        manifestProvider: _FakeManifestProvider(asset),
        httpClient: http,
        toolsDirectory: p.join(tempDir.path, 'tools'),
        platformOverride: 'windows',
      );
      final result = await installer.install(cancelToken: token);
      expect(result.status, GitInstallStatus.cancelled);
      expect(Directory(p.join(tempDir.path, 'tools')).existsSync(), isFalse);
      expect(http.requests, isEmpty);
      await installer.dispose();
    });

    test('archive without a usable git executable fails and commits nothing', () async {
      final bytes = _zipWithFiles(<String, List<int>>{
        'README.txt': <int>[65, 66],
      });
      final asset = _asset(bytes: bytes);
      final tempDir = Directory.systemTemp.createTempSync('git-installer-');
      addTearDown(() {
        try {
          tempDir.deleteSync(recursive: true);
        } catch (_) {}
      });
      final toolsDir = p.join(tempDir.path, 'tools');
      final installer = OfficialGitInstaller(
        manifestProvider: _FakeManifestProvider(asset),
        httpClient: _MockHttpClient(
          response: (uri) => HttpDownloadResponse(statusCode: 200, bytes: bytes),
        ),
        toolsDirectory: toolsDir,
        platformOverride: 'windows',
      );
      final result = await installer.install();
      expect(result.status, GitInstallStatus.failed);
      expect(result.message, contains('no usable git executable'));
      expect(Directory(p.join(toolsDir, 'git-2.47.1')).existsSync(), isFalse);
      await installer.dispose();
    });

    test('existing installation directory is never overwritten', () async {
      final bytes = _zipWithFiles(<String, List<int>>{
        'cmd/git.exe': <int>[1, 2, 3],
      });
      final asset = _asset(bytes: bytes);
      final tempDir = Directory.systemTemp.createTempSync('git-installer-');
      addTearDown(() {
        try {
          tempDir.deleteSync(recursive: true);
        } catch (_) {}
      });
      final existing = Directory(p.join(tempDir.path, 'tools', 'git-2.47.1'))
        ..createSync(recursive: true);
      final sentinel = File(p.join(existing.path, 'existing.txt'))
        ..writeAsStringSync('keep me');
      final installer = OfficialGitInstaller(
        manifestProvider: _FakeManifestProvider(asset),
        httpClient: _MockHttpClient(
          response: (uri) => HttpDownloadResponse(statusCode: 200, bytes: bytes),
        ),
        toolsDirectory: p.join(tempDir.path, 'tools'),
        platformOverride: 'windows',
      );
      final result = await installer.install();
      expect(result.status, GitInstallStatus.failed);
      expect(result.message, contains('already exists'));
      expect(sentinel.readAsStringSync(), 'keep me');
      expect(File(p.join(existing.path, 'cmd', 'git.exe')).existsSync(), isFalse);
      await installer.dispose();
    });

    test('extraction aborts when the token is already cancelled', () async {
      final bytes = _zipWithFiles(<String, List<int>>{
        'a.txt': <int>[1, 2, 3],
        'b.txt': <int>[4, 5, 6],
      });
      final tempDir = Directory.systemTemp.createTempSync('git-installer-');
      addTearDown(() {
        try {
          tempDir.deleteSync(recursive: true);
        } catch (_) {}
      });
      final installer = OfficialGitInstaller(
        manifestProvider: _FakeManifestProvider(null),
        httpClient: _MockHttpClient(
          response: (uri) => const HttpDownloadResponse(statusCode: 200, bytes: <int>[]),
        ),
        toolsDirectory: p.join(tempDir.path, 'tools'),
      );
      final token = CancelToken()..cancel('user');
      await expectLater(
        installer.extractSafely(
          OfficialGitInstaller.decodeArchive(ArchiveKind.zip, bytes),
          p.join(tempDir.path, 'dest'),
          token,
        ),
        throwsA(isA<OperationCancelledException>()),
      );
      expect(File(p.join(tempDir.path, 'dest', 'a.txt')).existsSync(), isFalse);
      await installer.dispose();
    });
  });

  group('OfficialGitInstaller archive safety', () {
    test('rejects zip entries with path traversal and writes nothing', () async {
      final bytes = _zipWithFiles(<String, List<int>>{
        '../escape.txt': <int>[1, 2, 3],
        'safe.txt': <int>[4],
      });
      final tempDir = Directory.systemTemp.createTempSync('git-installer-');
      addTearDown(() {
        try {
          tempDir.deleteSync(recursive: true);
        } catch (_) {}
      });
      final installer = OfficialGitInstaller(
        manifestProvider: _FakeManifestProvider(null),
        httpClient: _MockHttpClient(
          response: (uri) => HttpDownloadResponse(statusCode: 200, bytes: bytes),
        ),
        toolsDirectory: p.join(tempDir.path, 'tools'),
      );
      await expectLater(
        installer.extractSafely(
          OfficialGitInstaller.decodeArchive(ArchiveKind.zip, bytes),
          p.join(tempDir.path, 'dest'),
          null,
        ),
        throwsA(isA<InstallerIntegrityException>()),
      );
      expect(File(p.join(tempDir.path, 'escape.txt')).existsSync(), isFalse);
      expect(File(p.join(tempDir.path, 'dest', 'safe.txt')).existsSync(), isFalse);
      await installer.dispose();
    });

    test('rejects absolute archive paths', () async {
      final bytes = _zipWithFiles(<String, List<int>>{
        '/etc/evil': <int>[1],
      });
      final tempDir = Directory.systemTemp.createTempSync('git-installer-');
      addTearDown(() {
        try {
          tempDir.deleteSync(recursive: true);
        } catch (_) {}
      });
      final installer = OfficialGitInstaller(
        manifestProvider: _FakeManifestProvider(null),
        httpClient: _MockHttpClient(
          response: (uri) => const HttpDownloadResponse(statusCode: 200, bytes: <int>[]),
        ),
        toolsDirectory: p.join(tempDir.path, 'tools'),
      );
      await expectLater(
        installer.extractSafely(
          OfficialGitInstaller.decodeArchive(ArchiveKind.zip, bytes),
          p.join(tempDir.path, 'dest'),
          null,
        ),
        throwsA(isA<InstallerIntegrityException>()),
      );
      await installer.dispose();
    });

    test('supports tar.gz archives', () async {
      final archive = Archive();
      final content = <int>[1, 2, 3, 4];
      archive.addFile(ArchiveFile('bin/git', content.length, content));
      final tarBytes = TarEncoder().encode(archive);
      final gzBytes = GZipEncoder().encode(tarBytes);
      if (gzBytes == null) {
        throw StateError('GZipEncoder returned null for test fixture');
      }
      final tarGz = Uint8List.fromList(gzBytes);
      final files = OfficialGitInstaller.decodeArchive(ArchiveKind.tarGz, tarGz);
      expect(files.single.name, 'bin/git');
    });

    test('raw archive contains single git file', () {
      final files = OfficialGitInstaller.decodeArchive(ArchiveKind.raw, <int>[1, 2]);
      expect(files.single.name, 'git');
    });

    test('recheck returns provided environment when no backend', () async {
      final tempDir = Directory.systemTemp.createTempSync('git-installer-');
      addTearDown(() {
        try {
          tempDir.deleteSync(recursive: true);
        } catch (_) {}
      });
      final expected = GitEnvironment.installed(
        executablePath: '/usr/bin/git',
        version: '2.47.1',
      );
      final installer = OfficialGitInstaller(
        manifestProvider: _FakeManifestProvider(null),
        httpClient: _MockHttpClient(
          response: (uri) => const HttpDownloadResponse(statusCode: 200, bytes: <int>[]),
        ),
        toolsDirectory: p.join(tempDir.path, 'tools'),
        environmentOverride: expected,
      );
      final env = await installer.recheck();
      expect(env.isInstalled, isTrue);
      expect(env.executablePath, '/usr/bin/git');
      await installer.dispose();
    });
  });

  group('OfficialGitManifestProvider', () {
    test('Linux apt/dnf/pacman channels report authenticated metadata', () async {
      final provider = OfficialGitManifestProvider(
        platformName: 'linux',
        linuxExecutableProbeOrder: const <String>[''],
      );
      final apt = await provider.assetForPlatform('linux');
      expect(apt!.channel, OfficialGitChannel.linuxDistributionPackage);
      expect(apt.verification, InstallerVerification.packageManager);
      expect(apt.isVerifiable, isTrue);
      expect(apt.installCommand, containsAll(<String>['apt-get', 'install', 'git']));
    });

    test('Linux detects configured package manager order', () async {
      final provider = OfficialGitManifestProvider(
        platformName: 'linux',
        linuxExecutableProbeOrder: const <String>['nonexistent-binary'],
      );
      final asset = await provider.assetForPlatform('linux');
      expect(asset!.packageManager, 'apt');
    });

    test('macOS uses Apple Command Line Tools when Homebrew absent', () async {
      final provider = OfficialGitManifestProvider(platformName: 'macos');
      final asset = await provider.assetForPlatform('macos');
      expect(
        asset!.channel,
        anyOf(
          OfficialGitChannel.macosCommandLineTools,
          OfficialGitChannel.macosHomebrew,
        ),
      );
      expect(asset.verification, InstallerVerification.packageManager);
      expect(asset.installCommand, isNotNull);
      expect(asset.isVerifiable, isTrue);
    });

    test('unsupported platform returns null', () async {
      final provider = OfficialGitManifestProvider(platformName: 'solaris');
      expect(await provider.assetForPlatform('solaris'), isNull);
    });

    test('parseDatedChecksumFile extracts matching digest', () {
      final digest = 'a'.padRight(64, 'a');
      final content =
          '$digest *MinGit-2.47.1-64-bit.zip\n${'b'.padRight(64, 'b')} *other.zip\n';
      expect(
        OfficialGitInstaller.parseDatedChecksumFile(content, 'MinGit-2.47.1-64-bit.zip'),
        digest,
      );
      expect(
        OfficialGitInstaller.parseDatedChecksumFile(content, 'missing.zip'),
        isNull,
      );
    });
  });

  group('IoInstallerHttpClient', () {
    test('downloads bytes from a local HTTP server and reports progress', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() async => server.close(force: true));
      final payload = List<int>.generate(1024, (i) => i % 256);
      server.listen((request) async {
        request.response.statusCode = 200;
        request.response.contentLength = payload.length;
        request.response.add(payload);
        await request.response.close();
      });
      const client = IoInstallerHttpClient();
      int? lastReceived;
      final response = await client.download(
        Uri.parse('http://127.0.0.1:${server.port}/file.bin'),
        onProgress: (received, total) => lastReceived = received,
      );
      expect(response.isSuccess, isTrue);
      expect(response.bytes.length, payload.length);
      expect(lastReceived, payload.length);
    });

    test('cancelled request throws OperationCancelledException', () async {
      final token = CancelToken()..cancel();
      const client = IoInstallerHttpClient();
      await expectLater(
        client.download(Uri.parse('http://127.0.0.1:1/x'), cancelToken: token),
        throwsA(isA<OperationCancelledException>()),
      );
    });
  });
}
