import 'dart:convert';

import 'package:git_multi_remote_core/git_multi_remote_core.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

/// Builds a release JSON body mirroring the real GitHub `releases/latest`
/// response shape (subset of fields the provider reads).
String _releaseJson({
  required String tag,
  required List<Map<String, Object?>> assets,
}) {
  return jsonEncode(<String, Object?>{
    'tag_name': tag,
    'name': tag,
    'draft': false,
    'prerelease': false,
    'assets': assets,
  });
}

Map<String, Object?> _asset({
  required String name,
  required String digest,
  String? downloadUrl,
  String tag = 'v2.56.1.2.windows.1',
}) {
  return <String, Object?>{
    'name': name,
    'size': 1234,
    'content_type': 'application/zip',
    'state': 'uploaded',
    'browser_download_url': downloadUrl ??
        'https://github.com/git-for-windows/git/releases/download/$tag/$name',
    'digest': digest,
  };
}

/// Real published digest of the standard MinGit asset.
const String realDigest =
    'e9a9cad9be796c049d2bf709aadb728d85615011675b8e0c67548bda66f30d28';

void main() {
  group('OfficialGitManifestProvider windows release metadata', () {
    test('reads the official digest from releases/latest', () async {
      final client = MockClient((request) async {
        expect(request.url.host, 'api.github.com');
        expect(
          request.url.path,
          '/repos/git-for-windows/git/releases/latest',
        );
        return http.Response(
          _releaseJson(
            tag: 'v2.56.1.2.windows.1',
            assets: <Map<String, Object?>>[
              _asset(name: 'MinGit-2.56.1.2-64-bit.zip', digest: 'sha256:$realDigest'),
            ],
          ),
          200,
          headers: const <String, String>{'content-type': 'application/json'},
        );
      });
      final provider = OfficialGitManifestProvider(
        httpClient: client,
        platformName: 'windows',
      );
      final asset = await provider.assetForPlatform('windows');

      expect(asset, isNotNull);
      expect(asset!.channel, OfficialGitChannel.windowsMinGit);
      expect(asset.version, '2.56.1.2');
      expect(asset.sha256, realDigest);
      expect(asset.blockedReason, isNull);
      expect(asset.isVerifiable, isTrue);
      expect(asset.archiveKind, ArchiveKind.zip);
      expect(
        asset.sourceUrl,
        'https://github.com/git-for-windows/git/releases/download/'
        'v2.56.1.2.windows.1/MinGit-2.56.1.2-64-bit.zip',
      );
      expect(asset.trustedMetadata, contains('sha256:$realDigest'));
      provider.dispose();
    });

    test('excludes busybox and arm64 variants', () async {
      final client = MockClient((request) async {
        return http.Response(
          _releaseJson(
            tag: 'v2.56.1.2.windows.1',
            assets: <Map<String, Object?>>[
              _asset(
                name: 'MinGit-2.56.1.2-busybox-64-bit.zip',
                digest: 'sha256:${'1'.padRight(64, '1')}',
              ),
              _asset(
                name: 'MinGit-2.56.1.2-arm64.zip',
                digest: 'sha256:${'2'.padRight(64, '2')}',
              ),
              _asset(name: 'MinGit-2.56.1.2-64-bit.zip', digest: 'sha256:$realDigest'),
            ],
          ),
          200,
        );
      });
      final provider = OfficialGitManifestProvider(
        httpClient: client,
        platformName: 'windows',
      );
      final asset = await provider.assetForPlatform('windows');
      expect(asset!.sha256, realDigest);
      expect(asset.sourceUrl, endsWith('MinGit-2.56.1.2-64-bit.zip'));
      provider.dispose();
    });

    test('rejects assets without a sha256 digest', () async {
      final client = MockClient((request) async {
        return http.Response(
          _releaseJson(
            tag: 'v2.56.1.2.windows.1',
            assets: <Map<String, Object?>>[
              _asset(name: 'MinGit-2.56.1.2-64-bit.zip', digest: ''),
            ],
          ),
          200,
        );
      });
      final provider = OfficialGitManifestProvider(
        httpClient: client,
        platformName: 'windows',
      );
      final asset = await provider.assetForPlatform('windows');
      expect(asset!.sha256, isNull);
      expect(asset.blockedReason, contains('no authoritative sha256 digest'));
      expect(asset.isVerifiable, isFalse);
      provider.dispose();
    });

    test('rejects non-sha256 digest formats', () async {
      final client = MockClient((request) async {
        return http.Response(
          _releaseJson(
            tag: 'v2.56.1.2.windows.1',
            assets: <Map<String, Object?>>[
              _asset(name: 'MinGit-2.56.1.2-64-bit.zip', digest: 'sha512:abc'),
            ],
          ),
          200,
        );
      });
      final provider = OfficialGitManifestProvider(
        httpClient: client,
        platformName: 'windows',
      );
      final asset = await provider.assetForPlatform('windows');
      expect(asset!.sha256, isNull);
      expect(asset.blockedReason, contains('no authoritative sha256 digest'));
      provider.dispose();
    });

    test('rejects download URLs outside the official release path', () async {
      final client = MockClient((request) async {
        return http.Response(
          _releaseJson(
            tag: 'v2.56.1.2.windows.1',
            assets: <Map<String, Object?>>[
              _asset(
                name: 'MinGit-2.56.1.2-64-bit.zip',
                digest: 'sha256:$realDigest',
                downloadUrl: 'https://evil.example.com/MinGit-2.56.1.2-64-bit.zip',
              ),
            ],
          ),
          200,
        );
      });
      final provider = OfficialGitManifestProvider(
        httpClient: client,
        platformName: 'windows',
      );
      final asset = await provider.assetForPlatform('windows');
      expect(asset!.sha256, isNull);
      expect(asset.blockedReason, contains('not served from the official'));
      provider.dispose();
    });

    test('rejects release tag mismatch in the download path', () async {
      final client = MockClient((request) async {
        return http.Response(
          _releaseJson(
            tag: 'v2.56.1.2.windows.1',
            assets: <Map<String, Object?>>[
              _asset(
                name: 'MinGit-2.56.1.2-64-bit.zip',
                digest: 'sha256:$realDigest',
                downloadUrl:
                    'https://github.com/git-for-windows/git/releases/download/'
                    'v9.9.9/MinGit-2.56.1.2-64-bit.zip',
              ),
            ],
          ),
          200,
        );
      });
      final provider = OfficialGitManifestProvider(
        httpClient: client,
        platformName: 'windows',
      );
      final asset = await provider.assetForPlatform('windows');
      expect(asset!.blockedReason, contains('not served from the official'));
      provider.dispose();
    });

    test('rejects ambiguous standard assets instead of guessing', () async {
      final client = MockClient((request) async {
        return http.Response(
          _releaseJson(
            tag: 'v2.56.1.2.windows.1',
            assets: <Map<String, Object?>>[
              _asset(name: 'MinGit-2.56.1.2-64-bit.zip', digest: 'sha256:$realDigest'),
              _asset(
                name: 'MinGit-2.56.2.1-64-bit.zip',
                digest: 'sha256:${'3'.padRight(64, '3')}',
              ),
            ],
          ),
          200,
        );
      });
      final provider = OfficialGitManifestProvider(
        httpClient: client,
        platformName: 'windows',
      );
      final asset = await provider.assetForPlatform('windows');
      expect(asset!.blockedReason, contains('refusing to guess'));
      provider.dispose();
    });

    test('rejects releases without a standard MinGit asset', () async {
      final client = MockClient((request) async {
        return http.Response(
          _releaseJson(
            tag: 'v2.56.1.2.windows.1',
            assets: <Map<String, Object?>>[
              _asset(name: 'Git-2.56.1.2-64-bit.exe', digest: 'sha256:$realDigest'),
            ],
          ),
          200,
        );
      });
      final provider = OfficialGitManifestProvider(
        httpClient: client,
        platformName: 'windows',
      );
      final asset = await provider.assetForPlatform('windows');
      expect(asset!.blockedReason, contains('no standard 64-bit MinGit'));
      provider.dispose();
    });

    test('HTTP failure yields a blocked asset instead of a guess', () async {
      final client = MockClient((request) async => http.Response('rate limited', 403));
      final provider = OfficialGitManifestProvider(
        httpClient: client,
        platformName: 'windows',
      );
      final asset = await provider.assetForPlatform('windows');
      expect(asset!.blockedReason, contains('HTTP 403'));
      expect(asset.sha256, isNull);
      provider.dispose();
    });

    test('malformed JSON yields a blocked asset', () async {
      final client = MockClient((request) async => http.Response('<html>oops', 200));
      final provider = OfficialGitManifestProvider(
        httpClient: client,
        platformName: 'windows',
      );
      final asset = await provider.assetForPlatform('windows');
      expect(asset!.blockedReason, contains('not valid JSON'));
      provider.dispose();
    });

    test('network exception yields a blocked asset', () async {
      final client = MockClient((request) async => throw Exception('socket closed'));
      final provider = OfficialGitManifestProvider(
        httpClient: client,
        platformName: 'windows',
      );
      final asset = await provider.assetForPlatform('windows');
      expect(asset!.blockedReason, contains('could not be fetched'));
      provider.dispose();
    });
  });

  group('OfficialGitManifestProvider platform channels', () {
    test('linux apt channel names the exact pending command', () async {
      final provider = OfficialGitManifestProvider(
        platformName: 'linux',
        linuxExecutableProbeOrder: const <String>['nonexistent-binary'],
      );
      final asset = await provider.assetForPlatform('linux');
      expect(asset!.isVerifiable, isTrue);
      expect(asset.installCommandLine, 'sudo apt-get install -y git');
      expect(asset.providerVerification, contains('signed Release file'));
      provider.dispose();
    });

    test('macOS names the official xcode-select or brew command', () async {
      final provider = OfficialGitManifestProvider(platformName: 'macos');
      final asset = await provider.assetForPlatform('macos');
      expect(asset!.installCommandLine, isNotNull);
      expect(
        asset.installCommandLine,
        anyOf('xcode-select --install', 'brew install git'),
      );
      expect(asset.providerVerification, isNotNull);
      provider.dispose();
    });

    test('unsupported platform returns null', () async {
      final provider = OfficialGitManifestProvider(platformName: 'solaris');
      expect(await provider.assetForPlatform('solaris'), isNull);
      provider.dispose();
    });
  });

  group('package manager install flow', () {
    test('reports the pending command without claiming verification', () async {
      final asset = const InstallerAsset(
        channel: OfficialGitChannel.linuxDistributionPackage,
        displayName: 'Git (apt)',
        sourceUrl: 'https://git-scm.com/download/linux',
        version: 'distribution',
        verification: InstallerVerification.packageManager,
        archiveKind: ArchiveKind.raw,
        packageManager: 'apt',
        installCommand: <String>['sudo', 'apt-get', 'install', '-y', 'git'],
        requiresElevation: true,
        providerVerification:
            'apt verifies the signed Release file and package signatures',
      );
      final installer = OfficialGitInstaller(
        manifestProvider: _StaticManifest(asset),
        httpClient: _NeverUsedHttpClient(),
        toolsDirectory: '/tmp/never-used-tools',
        platformOverride: 'linux',
      );
      final result = await installer.install();
      expect(result.status, GitInstallStatus.blockedNeedsUserAction);
      expect(result.pendingCommand, 'sudo apt-get install -y git');
      expect(result.providerVerification, contains('signed Release file'));
      expect(result.message, contains('not installed yet'));
      expect(result.isSuccess, isFalse);
      await installer.dispose();
    });
  });
}

class _StaticManifest implements InstallerManifestProvider {
  _StaticManifest(this.asset);

  final InstallerAsset? asset;

  @override
  Future<InstallerAsset?> assetForCurrentPlatform() async => asset;

  @override
  Future<InstallerAsset?> assetForPlatform(String platformName) async => asset;
}

class _NeverUsedHttpClient implements InstallerHttpClient {
  @override
  Future<HttpDownloadResponse> download(
    Uri uri, {
    CancelToken? cancelToken,
    void Function(int receivedBytes, int? totalBytes)? onProgress,
  }) async {
    throw StateError('The package-manager flow must not download anything.');
  }
}
