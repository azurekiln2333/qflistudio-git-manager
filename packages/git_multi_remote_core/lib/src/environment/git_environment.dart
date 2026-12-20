/// Git environment detection model.
library;

/// Availability state of the official system Git toolchain.
enum GitEnvironmentStatus {
  /// Git was found and reported a usable version.
  installed,

  /// No Git executable was found.
  missing,

  /// Git was found but cannot be used (version parse failure, too old, ...).
  unsupported,
}

/// Detected Git environment details.
class GitEnvironment {
  const GitEnvironment({
    required this.status,
    this.executablePath,
    this.version,
    this.reason,
    this.minimumVersion = '2.20.0',
  });

  factory GitEnvironment.installed({
    required String executablePath,
    required String version,
    String minimumVersion = '2.20.0',
  }) {
    final supported = compareVersionStrings(version, minimumVersion) >= 0;
    if (!supported) {
      return GitEnvironment(
        status: GitEnvironmentStatus.unsupported,
        executablePath: executablePath,
        version: version,
        reason: 'Git $version is older than required $minimumVersion.',
        minimumVersion: minimumVersion,
      );
    }
    return GitEnvironment(
      status: GitEnvironmentStatus.installed,
      executablePath: executablePath,
      version: version,
      minimumVersion: minimumVersion,
    );
  }

  factory GitEnvironment.missing({
    required String reason,
    String minimumVersion = '2.20.0',
  }) {
    return GitEnvironment(
      status: GitEnvironmentStatus.missing,
      reason: reason,
      minimumVersion: minimumVersion,
    );
  }

  factory GitEnvironment.unsupported({
    required String reason,
    String? executablePath,
    String? version,
    String minimumVersion = '2.20.0',
  }) {
    return GitEnvironment(
      status: GitEnvironmentStatus.unsupported,
      executablePath: executablePath,
      version: version,
      reason: reason,
      minimumVersion: minimumVersion,
    );
  }

  final GitEnvironmentStatus status;
  final String? executablePath;
  final String? version;
  final String? reason;
  final String minimumVersion;

  bool get isInstalled => status == GitEnvironmentStatus.installed;

  bool get isMissing => status == GitEnvironmentStatus.missing;

  bool get isUnsupported => status == GitEnvironmentStatus.unsupported;

  /// Whether the detected version satisfies [minimumVersion].
  bool get meetsMinimumVersion {
    final current = version;
    if (current == null) return false;
    return compareVersionStrings(current, minimumVersion) >= 0;
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'status': status.name,
        'executablePath': executablePath,
        'version': version,
        'reason': reason,
        'minimumVersion': minimumVersion,
        'meetsMinimumVersion': meetsMinimumVersion,
      };

  @override
  String toString() =>
      'GitEnvironment(${status.name}, path: $executablePath, version: $version)';
}

/// Numeric comparison of dotted version strings, e.g. `2.47.1` vs `2.20.0`.
int compareVersionStrings(String a, String b) {
  List<int> parse(String v) => v
      .split(RegExp(r'[.+-]'))
      .map((part) => int.tryParse(part.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0)
      .toList();
  final left = parse(a);
  final right = parse(b);
  final length = left.length > right.length ? left.length : right.length;
  for (var i = 0; i < length; i++) {
    final l = i < left.length ? left[i] : 0;
    final r = i < right.length ? right[i] : 0;
    if (l != r) return l.compareTo(r);
  }
  return 0;
}
