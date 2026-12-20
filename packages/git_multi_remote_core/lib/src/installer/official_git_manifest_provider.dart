/// Official Git manifest provider for desktop platforms.
///
/// Windows resolves the published MinGit asset from the official GitHub
/// releases API (`repositories/git-for-windows/git/releases/latest`) and uses
/// the release's own `digest` field (`sha256:<hex>`). Nothing is guessed and
/// nothing is calculated locally.
///
/// macOS reports Apple Command Line Tools (`xcode-select --install`) or the
/// official Homebrew formula. Linux reports the distribution package manager
/// (`apt`, `dnf`, `pacman`) whose metadata is authenticated by the vendor.
library;

import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'installer_manifest.dart';

/// Thrown when official release metadata is missing required trusted fields.
class OfficialMetadataException implements Exception {
  OfficialMetadataException(this.message);

  final String message;

  @override
  String toString() => 'OfficialMetadataException: $message';
}

/// One release asset as published by the official GitHub API.
class OfficialReleaseAsset {
  const OfficialReleaseAsset({
    required this.name,
    required this.downloadUrl,
    required this.digest,
  });

  final String name;
  final String downloadUrl;

  /// Raw digest field, e.g. `sha256:e9a9...`.
  final String digest;

  /// Parsed 64-char lowercase hex digest, or null when absent/malformed.
  String? get sha256Hex {
    final match = RegExp(r'^sha256:([0-9a-fA-F]{64})$').firstMatch(digest.trim());
    return match == null ? null : match.group(1)!.toLowerCase();
  }
}

/// Official Git release metadata source.
class OfficialGitManifestProvider implements InstallerManifestProvider {
  OfficialGitManifestProvider({
    http.Client? httpClient,
    this.platformName,
    this.releasesApiUrl =
        'https://api.github.com/repos/git-for-windows/git/releases/latest',
    List<String>? linuxExecutableProbeOrder,
    this.requireOfficialRepository = true,
  })  : _http = httpClient ?? http.Client(),
        _linuxProbeOrder = linuxExecutableProbeOrder;

  final http.Client _http;

  /// Platform override (`windows`, `macos`, `linux`) used by tests.
  final String? platformName;

  final String releasesApiUrl;
  final List<String>? _linuxProbeOrder;

  /// Rejects download URLs outside the official Git for Windows repository.
  final bool requireOfficialRepository;

  static const String officialRepository = 'git-for-windows/git';
  static const String officialOwner = 'git-for-windows';
  static const String officialRepoName = 'git';

  /// Standard 64-bit MinGit archive, excluding `busybox` and `arm64` variants.
  static final RegExp standardMinGitAsset = RegExp(
    r'^MinGit-(\d+(?:\.\d+)+)-64-bit\.zip$',
  );

  @override
  Future<InstallerAsset?> assetForCurrentPlatform() {
    return assetForPlatform(currentPlatformName());
  }

  /// Resolves the platform name, honouring [platformName] overrides.
  String currentPlatformName() {
    final override = platformName;
    if (override != null && override.isNotEmpty) return override;
    if (Platform.isWindows) return 'windows';
    if (Platform.isMacOS) return 'macos';
    if (Platform.isLinux) return 'linux';
    return Platform.operatingSystem;
  }

  @override
  Future<InstallerAsset?> assetForPlatform(String platform) async {
    switch (platform) {
      case 'windows':
        return windowsAssetFromOfficialRelease();
      case 'macos':
        return macosAsset();
      case 'linux':
        return linuxAsset();
      default:
        return null;
    }
  }

  /// Reads the official `releases/latest` document and builds the MinGit asset.
  ///
  /// Fails closed: a missing asset, a non-official download URL, or a missing
  /// or malformed `digest` produces an asset without `sha256`, which the
  /// installer reports as blocked instead of installing anything.
  Future<InstallerAsset> windowsAssetFromOfficialRelease() async {
    final http.Response response;
    try {
      response = await _http.get(
        Uri.parse(releasesApiUrl),
        headers: const <String, String>{'Accept': 'application/vnd.github+json'},
      );
    } catch (error) {
      return _blockedWindowsAsset(
        reason: 'Official release metadata could not be fetched: $error',
      );
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      return _blockedWindowsAsset(
        reason: 'Official release metadata returned HTTP ${response.statusCode}.',
      );
    }

    final Object? decoded;
    try {
      decoded = jsonDecode(response.body);
    } catch (error) {
      return _blockedWindowsAsset(
        reason: 'Official release metadata is not valid JSON: $error',
      );
    }
    if (decoded is! Map<String, Object?>) {
      return _blockedWindowsAsset(
        reason: 'Official release metadata is not a JSON object.',
      );
    }

    return windowsAssetFromReleaseJson(decoded);
  }

  /// Pure mapping from an already-decoded release document to an asset.
  InstallerAsset windowsAssetFromReleaseJson(Map<String, Object?> release) {
    final tag = release['tag_name'];
    final rawAssets = release['assets'];
    if (tag is! String || rawAssets is! List) {
      return _blockedWindowsAsset(
        reason: 'Official release metadata is missing tag_name or assets.',
      );
    }

    final candidates = <OfficialReleaseAsset>[];
    final parsed = <String, Object?>{};
    for (final raw in rawAssets) {
      if (raw is! Map) continue;
      final map = raw.map((k, v) => MapEntry(k.toString(), v));
      final name = map['name'];
      final url = map['browser_download_url'];
      final digest = map['digest'];
      if (name is! String || url is! String || digest is! String) continue;
      final match = standardMinGitAsset.firstMatch(name);
      if (match == null) continue;
      parsed[name] = map;
      candidates.add(
        OfficialReleaseAsset(name: name, downloadUrl: url, digest: digest),
      );
    }

    if (candidates.isEmpty) {
      return _blockedWindowsAsset(
        reason: 'Official release "$tag" publishes no standard 64-bit MinGit '
            'archive.',
      );
    }

    // Exactly one standard asset is expected; ambiguity is rejected.
    if (candidates.length > 1) {
      return _blockedWindowsAsset(
        reason: 'Official release "$tag" publishes ${candidates.length} '
            'standard MinGit archives; refusing to guess.',
      );
    }

    final asset = candidates.single;
    final versionMatch = standardMinGitAsset.firstMatch(asset.name)!;
    final version = versionMatch.group(1)!;

    if (!_isOfficialDownloadUrl(asset.downloadUrl, tag)) {
      return _blockedWindowsAsset(
        reason: 'Asset "${asset.name}" is not served from the official '
            '$officialOwner/$officialRepoName release path.',
        version: version,
        tag: tag,
      );
    }

    final sha = asset.sha256Hex;
    if (sha == null) {
      return _blockedWindowsAsset(
        reason: 'Asset "${asset.name}" has no authoritative sha256 digest.',
        version: version,
        tag: tag,
        sourceUrl: asset.downloadUrl,
      );
    }

    return InstallerAsset(
      channel: OfficialGitChannel.windowsMinGit,
      displayName: 'MinGit $version (64-bit)',
      sourceUrl: asset.downloadUrl,
      version: version,
      sha256: sha,
      archiveKind: ArchiveKind.zip,
      trustedMetadata: 'GitHub release $tag asset digest sha256:$sha',
    );
  }

  bool _isOfficialDownloadUrl(String url, String tag) {
    final uri = Uri.tryParse(url);
    if (uri == null) return false;
    if (uri.scheme != 'https') return false;
    if (uri.host != 'github.com') return false;
    final expectedPrefix =
        '/$officialOwner/$officialRepoName/releases/download/$tag/';
    if (requireOfficialRepository) {
      return uri.path.startsWith(expectedPrefix);
    }
    return uri.path.contains('/$officialOwner/$officialRepoName/releases/download/');
  }

  /// Fallback asset for macOS when Homebrew is not installed.
  InstallerAsset macosAsset() {
    final brew = _executableExists('/opt/homebrew/bin/brew') ||
        _executableExists('/usr/local/bin/brew');
    if (brew) {
      return const InstallerAsset(
        channel: OfficialGitChannel.macosHomebrew,
        displayName: 'Git (official Homebrew formula)',
        sourceUrl: 'https://formulae.brew.sh/formula/git',
        version: 'formula',
        verification: InstallerVerification.packageManager,
        archiveKind: ArchiveKind.raw,
        packageManager: 'brew',
        installCommand: <String>['brew', 'install', 'git'],
        providerVerification:
            'Homebrew verifies formula bottle checksums published by the '
            'official git formula; Homebrew itself is not installed here yet',
      );
    }
    return const InstallerAsset(
      channel: OfficialGitChannel.macosCommandLineTools,
      displayName: 'Apple Command Line Tools (git)',
      sourceUrl: 'https://developer.apple.com/xcode/resources/',
      version: 'latest',
      verification: InstallerVerification.packageManager,
      archiveKind: ArchiveKind.raw,
      packageManager: 'xcode-select',
      installCommand: <String>['xcode-select', '--install'],
      providerVerification:
          'Apple delivers Command Line Tools as a signed system package; '
          'verification is performed by macOS, not by this app',
    );
  }

  /// Distribution package manager asset for Linux.
  InstallerAsset linuxAsset() {
    final manager = detectLinuxPackageManager(_linuxProbeOrder);
    switch (manager) {
      case 'dnf':
        return const InstallerAsset(
          channel: OfficialGitChannel.linuxDistributionPackage,
          displayName: 'Git (dnf)',
          sourceUrl: 'https://git-scm.com/download/linux',
          version: 'distribution',
          verification: InstallerVerification.packageManager,
          archiveKind: ArchiveKind.raw,
          packageManager: 'dnf',
          installCommand: <String>['sudo', 'dnf', 'install', '-y', 'git'],
          requiresElevation: true,
          providerVerification:
              'dnf verifies repository metadata with GPG-signed repomd.xml',
        );
      case 'pacman':
        return const InstallerAsset(
          channel: OfficialGitChannel.linuxDistributionPackage,
          displayName: 'Git (pacman)',
          sourceUrl: 'https://git-scm.com/download/linux',
          version: 'distribution',
          verification: InstallerVerification.packageManager,
          archiveKind: ArchiveKind.raw,
          packageManager: 'pacman',
          installCommand: <String>['sudo', 'pacman', '-S', '--needed', 'git'],
          requiresElevation: true,
          providerVerification:
              'pacman verifies packages against the signed keyring',
        );
      case 'apt':
      default:
        return const InstallerAsset(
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
    }
  }

  /// Detects the distribution package manager from known binary locations.
  static String detectLinuxPackageManager([List<String>? probeOrder]) {
    final order = probeOrder ?? const <String>['apt-get', 'dnf', 'pacman'];
    for (final name in order) {
      if (_executableExists('/usr/bin/$name') ||
          _executableExists('/bin/$name') ||
          _executableExists('/usr/local/bin/$name')) {
        return switch (name) {
          'apt-get' => 'apt',
          'yum' => 'dnf',
          _ => name,
        };
      }
    }
    return 'apt';
  }

  static bool _executableExists(String path) {
    try {
      return File(path).existsSync() || Link(path).existsSync();
    } catch (_) {
      return false;
    }
  }

  InstallerAsset _blockedWindowsAsset({
    required String reason,
    String version = 'unknown',
    String? tag,
    String? sourceUrl,
  }) {
    return InstallerAsset(
      channel: OfficialGitChannel.windowsMinGit,
      displayName: 'MinGit $version (64-bit)',
      sourceUrl: sourceUrl ?? 'https://github.com/$officialRepository/releases',
      version: version,
      archiveKind: ArchiveKind.zip,
      blockedReason: reason,
      metadataTag: tag,
    );
  }

  /// Closes the underlying HTTP client.
  void dispose() => _http.close();
}
