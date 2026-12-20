/// Installer manifest describing an official Git asset.
library;

/// Verification strategy for an official asset.
enum InstallerVerification {
  /// Publisher-provided SHA-256 is available and must match exactly.
  sha256,

  /// Platform package manager with authenticated metadata; no download.
  packageManager,
}

/// Platform channel that provides official Git.
enum OfficialGitChannel {
  /// Windows: official Git for Windows / MinGit asset download.
  windowsMinGit,

  /// macOS: Apple Command Line Tools via `xcode-select --install`.
  macosCommandLineTools,

  /// macOS: Homebrew official formula.
  macosHomebrew,

  /// Linux: `apt`/`dnf`/`pacman` distribution package.
  linuxDistributionPackage,
}

/// One installable artifact entry.
class InstallerAsset {
  const InstallerAsset({
    required this.channel,
    required this.displayName,
    required this.sourceUrl,
    required this.version,
    this.sha256,
    this.verification = InstallerVerification.sha256,
    this.archiveKind = ArchiveKind.zip,
    this.packageManager,
    this.installCommand,
    this.requiresElevation = false,
    this.providerVerification,
    this.blockedReason,
    this.metadataTag,
    this.trustedMetadata,
  });

  /// Validates that no trusted digest is invented.
  ///
  /// A downloadable binary channel must supply an upstream-provided SHA-256;
  /// a package-manager channel must supply an official provider command.
  bool get isVerifiable {
    if (blockedReason != null) return false;
    if (verification == InstallerVerification.sha256) {
      return sha256 != null && RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(sha256!);
    }
    return packageManager != null && installCommand != null;
  }

  final OfficialGitChannel channel;
  final String displayName;

  /// Official upstream URL for downloads, or official documentation URL for
  /// package-manager channels.
  final String sourceUrl;
  final String version;

  /// Authoritative upstream SHA-256. Must never be locally calculated.
  final String? sha256;
  final InstallerVerification verification;
  final ArchiveKind archiveKind;

  /// Package manager identifier (`apt`, `dnf`, `pacman`, `brew`, `xcode-select`).
  final String? packageManager;

  /// Official install command shown/executed with user consent.
  final List<String>? installCommand;
  final bool requiresElevation;

  /// Human-readable description of how the provider authenticates its
  /// metadata, or the exact pending step when no package manager has run yet.
  final String? providerVerification;

  /// Non-null when official metadata was unusable; installation must stop.
  final String? blockedReason;

  /// Release tag that the metadata was read from, when known.
  final String? metadataTag;

  /// Short description of the trusted metadata source that supplied [sha256].
  final String? trustedMetadata;

  /// One-line install command for display.
  String? get installCommandLine =>
      installCommand == null ? null : installCommand!.join(' ');

  Map<String, Object?> toJson() => <String, Object?>{
        'channel': channel.name,
        'displayName': displayName,
        'sourceUrl': sourceUrl,
        'version': version,
        'sha256': sha256,
        'verification': verification.name,
        'archiveKind': archiveKind.name,
        'packageManager': packageManager,
        'installCommand': installCommand,
        'requiresElevation': requiresElevation,
        'providerVerification': providerVerification,
        'blockedReason': blockedReason,
        'metadataTag': metadataTag,
        'trustedMetadata': trustedMetadata,
      };

  factory InstallerAsset.fromJson(Map<String, Object?> json) {
    return InstallerAsset(
      channel: OfficialGitChannel.values.firstWhere(
        (c) => c.name == json['channel'],
        orElse: () => OfficialGitChannel.windowsMinGit,
      ),
      displayName: (json['displayName'] as String?) ?? '',
      sourceUrl: (json['sourceUrl'] as String?) ?? '',
      version: (json['version'] as String?) ?? '',
      sha256: json['sha256'] as String?,
      verification: InstallerVerification.values.firstWhere(
        (v) => v.name == json['verification'],
        orElse: () => InstallerVerification.sha256,
      ),
      archiveKind: ArchiveKind.values.firstWhere(
        (k) => k.name == json['archiveKind'],
        orElse: () => ArchiveKind.zip,
      ),
      packageManager: json['packageManager'] as String?,
      installCommand: (json['installCommand'] as List?)
          ?.map((e) => e.toString())
          .toList(growable: false),
      requiresElevation: (json['requiresElevation'] as bool?) ?? false,
      providerVerification: json['providerVerification'] as String?,
      blockedReason: json['blockedReason'] as String?,
      metadataTag: json['metadataTag'] as String?,
      trustedMetadata: json['trustedMetadata'] as String?,
    );
  }
}

/// Supported archive containers for verified extraction.
enum ArchiveKind {
  zip,
  tarGz,
  raw,
}

/// Manifest provider supplying platform-specific official assets.
abstract class InstallerManifestProvider {
  /// Returns the official asset for the current platform, or null when the
  /// platform has no supported official source.
  Future<InstallerAsset?> assetForCurrentPlatform();

  /// Returns assets for an explicit platform name (useful for tests).
  Future<InstallerAsset?> assetForPlatform(String platformName);
}
