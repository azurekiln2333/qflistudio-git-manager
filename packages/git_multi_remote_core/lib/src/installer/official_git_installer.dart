/// Verified official Git acquisition for desktop platforms.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import '../environment/git_environment.dart';
import '../orchestration/cancel_token.dart';
import 'installer_manifest.dart';

/// Installer state machine exposed to UI layers.
enum GitInstallStatus {
  idle,
  resolving,
  downloading,
  verifying,
  extracting,
  completed,
  failed,
  cancelled,
  blockedNeedsUserAction,
}

/// Progress update emitted during resolution, download, verification, and
/// extraction.
class InstallerProgress {
  const InstallerProgress({
    required this.status,
    required this.message,
    this.receivedBytes = 0,
    this.totalBytes,
    this.fraction,
  });

  final GitInstallStatus status;
  final String message;
  final int receivedBytes;
  final int? totalBytes;

  /// 0..1 when the total size is known.
  final double? fraction;

  Map<String, Object?> toJson() => <String, Object?>{
        'status': status.name,
        'message': message,
        'receivedBytes': receivedBytes,
        'totalBytes': totalBytes,
        'fraction': fraction,
      };
}

/// Final installer outcome.
class GitInstallResult {
  const GitInstallResult({
    required this.status,
    required this.message,
    this.environment,
    this.installDirectory,
    this.executablePath,
    this.channel,
    this.providerVerification,
    this.pendingCommand,
    this.url,
  });

  final GitInstallStatus status;
  final String message;
  final GitEnvironment? environment;
  final String? installDirectory;
  final String? executablePath;
  final OfficialGitChannel? channel;

  /// Truthful provider metadata state; never claims verification that has not
  /// happened yet.
  final String? providerVerification;

  /// Exact command the user must run for package-manager channels.
  final String? pendingCommand;

  /// Official source the user can open for guidance.
  final String? url;

  bool get isSuccess => status == GitInstallStatus.completed;

  bool get needsUserAction => status == GitInstallStatus.blockedNeedsUserAction;
}

/// Thrown when archive contents fail integrity checks.
class InstallerIntegrityException implements Exception {
  InstallerIntegrityException(this.message);

  final String message;

  @override
  String toString() => 'InstallerIntegrityException: $message';
}

/// Injected HTTP response for testability.
class HttpDownloadResponse {
  const HttpDownloadResponse({
    required this.statusCode,
    required this.bytes,
    this.contentLength,
  });

  final int statusCode;
  final List<int> bytes;
  final int? contentLength;

  bool get isSuccess => statusCode >= 200 && statusCode < 300;
}

/// HTTP abstraction so installers and tests share one contract.
abstract class InstallerHttpClient {
  Future<HttpDownloadResponse> download(
    Uri uri, {
    CancelToken? cancelToken,
    void Function(int receivedBytes, int? totalBytes)? onProgress,
  });
}

/// `dart:io` HTTP client implementation.
class IoInstallerHttpClient implements InstallerHttpClient {
  const IoInstallerHttpClient();

  @override
  Future<HttpDownloadResponse> download(
    Uri uri, {
    CancelToken? cancelToken,
    void Function(int receivedBytes, int? totalBytes)? onProgress,
  }) async {
    final client = HttpClient();
    try {
      cancelToken?.throwIfCancelled();
      final request = await client.getUrl(uri);
      request.headers.set(HttpHeaders.userAgentHeader, 'qflistudio-git-manager');
      final response = await request.close();
      final total = response.contentLength >= 0 ? response.contentLength : null;
      final builder = BytesBuilder(copy: false);
      var received = 0;
      await for (final chunk in response) {
        if (cancelToken?.isCancelled ?? false) {
          throw OperationCancelledException('Download cancelled: $uri');
        }
        builder.add(chunk);
        received += chunk.length;
        onProgress?.call(received, total);
      }
      return HttpDownloadResponse(
        statusCode: response.statusCode,
        bytes: builder.takeBytes(),
        contentLength: total,
      );
    } finally {
      client.close(force: true);
    }
  }
}

/// Verified official Git installer.
///
/// Never invents a trusted digest. Downloadable channels require the
/// publisher's own SHA-256; package-manager channels report the exact pending
/// command and which metadata signer will authenticate it.
class OfficialGitInstaller {
  OfficialGitInstaller({
    required this.manifestProvider,
    required this.httpClient,
    required this.toolsDirectory,
    this.environmentDetector,
    this.platformOverride,
    this.environmentOverride,
    this.metadataClient,
  });

  final InstallerManifestProvider manifestProvider;
  final InstallerHttpClient httpClient;

  /// App-managed user tools directory.
  final String toolsDirectory;

  /// Optional detector used for the post-install re-check.
  final Future<GitEnvironment> Function()? environmentDetector;

  /// Platform name override for tests (`windows`, `linux`, `macos`).
  final String? platformOverride;

  /// Environment used when no detector is injected.
  final GitEnvironment? environmentOverride;

  /// Optional metadata client used for separate trusted-metadata lookups.
  final InstallerHttpClient? metadataClient;

  final StreamController<InstallerProgress> _progressController =
      StreamController<InstallerProgress>.broadcast();

  /// Broadcast progress stream.
  Stream<InstallerProgress> get progress => _progressController.stream;

  void _emit(InstallerProgress progress) {
    if (!_progressController.isClosed) _progressController.add(progress);
  }

  String get _platform {
    final override = platformOverride;
    if (override != null && override.isNotEmpty) return override;
    if (Platform.isWindows) return 'windows';
    if (Platform.isMacOS) return 'macos';
    if (Platform.isLinux) return 'linux';
    return Platform.operatingSystem;
  }

  /// Resolves the official asset for the current platform.
  Future<InstallerAsset?> resolveAsset() async {
    _emit(const InstallerProgress(
      status: GitInstallStatus.resolving,
      message: 'Resolving the official Git source',
    ));
    return manifestProvider.assetForPlatform(_platform);
  }

  /// Runs the install flow: resolve, download, verify, extract, re-check.
  Future<GitInstallResult> install({CancelToken? cancelToken}) async {
    final asset = await resolveAsset();
    if (asset == null) {
      return GitInstallResult(
        status: GitInstallStatus.failed,
        message: 'No official Git source is published for $_platform.',
      );
    }

    final blocked = asset.blockedReason;
    if (blocked != null) {
      _emit(InstallerProgress(
        status: GitInstallStatus.blockedNeedsUserAction,
        message: blocked,
      ));
      return GitInstallResult(
        status: GitInstallStatus.blockedNeedsUserAction,
        channel: asset.channel,
        url: asset.sourceUrl,
        message: 'Official metadata is unusable: $blocked',
      );
    }

    if (asset.verification == InstallerVerification.packageManager) {
      return _packageManagerResult(asset, cancelToken);
    }

    if (!asset.isVerifiable) {
      _emit(InstallerProgress(
        status: GitInstallStatus.blockedNeedsUserAction,
        message: '${asset.displayName} has no trusted upstream digest.',
      ));
      return GitInstallResult(
        status: GitInstallStatus.blockedNeedsUserAction,
        channel: asset.channel,
        url: asset.sourceUrl,
        message:
            '${asset.displayName} publishes no authoritative SHA-256, so it '
            'cannot be installed automatically. Follow the official provider '
            'flow instead.',
      );
    }

    return _downloadAndInstall(asset, cancelToken);
  }

  /// Package-manager channels never claim verification that has not run.
  Future<GitInstallResult> _packageManagerResult(
    InstallerAsset asset,
    CancelToken? cancelToken,
  ) async {
    cancelToken?.throwIfCancelled();
    final command = asset.installCommandLine;
    _emit(InstallerProgress(
      status: GitInstallStatus.blockedNeedsUserAction,
      message: command == null
          ? '${asset.displayName} must be installed through the platform.'
          : 'Run: $command',
    ));
    return GitInstallResult(
      status: GitInstallStatus.blockedNeedsUserAction,
      channel: asset.channel,
      url: asset.sourceUrl,
      pendingCommand: command,
      providerVerification: asset.providerVerification,
      message: command == null
          ? '${asset.displayName} is not installed yet. Use official ${asset.sourceUrl} '
              'and re-check the environment.'
          : '${asset.displayName} is not installed yet. Run "$command" '
              '(${asset.providerVerification ?? 'provider-verified metadata'}), '
              'then re-check the environment.',
    );
  }

  Future<GitInstallResult> _downloadAndInstall(
    InstallerAsset asset,
    CancelToken? cancelToken,
  ) async {
    final expected = asset.sha256!.toLowerCase();
    final uri = Uri.tryParse(asset.sourceUrl);
    if (uri == null || !uri.hasScheme) {
      return GitInstallResult(
        status: GitInstallStatus.failed,
        channel: asset.channel,
        message: 'Official source URL is invalid: ${asset.sourceUrl}',
      );
    }
    if (uri.scheme != 'https') {
      return GitInstallResult(
        status: GitInstallStatus.failed,
        channel: asset.channel,
        message: 'Official source must use HTTPS: ${asset.sourceUrl}',
      );
    }

    _emit(InstallerProgress(
      status: GitInstallStatus.downloading,
      message: 'Downloading ${asset.displayName} ${asset.version}',
    ));

    final HttpDownloadResponse response;
    try {
      response = await httpClient.download(
        uri,
        cancelToken: cancelToken,
        onProgress: (received, total) {
          _emit(InstallerProgress(
            status: GitInstallStatus.downloading,
            message: 'Downloading ${asset.displayName}',
            receivedBytes: received,
            totalBytes: total,
            fraction: total == null || total == 0 ? null : received / total,
          ));
        },
      );
    } on OperationCancelledException {
      return GitInstallResult(
        status: GitInstallStatus.cancelled,
        channel: asset.channel,
        message: 'Download cancelled; nothing was installed.',
      );
    }

    if (!response.isSuccess) {
      return GitInstallResult(
        status: GitInstallStatus.failed,
        channel: asset.channel,
        message: 'Download failed with HTTP ${response.statusCode}.',
      );
    }

    _emit(const InstallerProgress(
      status: GitInstallStatus.verifying,
      message: 'Verifying SHA-256 against official metadata',
    ));

    final actual = sha256.convert(response.bytes).toString();
    if (actual != expected) {
      _emit(const InstallerProgress(
        status: GitInstallStatus.failed,
        message: 'SHA-256 mismatch; installation aborted.',
      ));
      return GitInstallResult(
        status: GitInstallStatus.failed,
        channel: asset.channel,
        message: 'SHA-256 mismatch (expected $expected, received $actual). '
            'Nothing was installed.',
      );
    }

    if (cancelToken?.isCancelled ?? false) {
      return GitInstallResult(
        status: GitInstallStatus.cancelled,
        channel: asset.channel,
        message: 'Cancelled before extraction; nothing was installed.',
      );
    }

    final List<ArchiveFile> files;
    try {
      files = decodeArchive(asset.archiveKind, response.bytes);
    } catch (error) {
      return GitInstallResult(
        status: GitInstallStatus.failed,
        channel: asset.channel,
        message: 'Archive could not be read: $error',
      );
    }

    // Validate every entry before writing anything to disk.
    final stagingDirectory = _stagingDirectoryFor(asset);
    final Map<String, ArchiveFile> planned;
    try {
      planned = planExtraction(files, stagingDirectory);
    } on InstallerIntegrityException catch (error) {
      return GitInstallResult(
        status: GitInstallStatus.failed,
        channel: asset.channel,
        message: error.message,
      );
    }

    final destination = p.join(toolsDirectory, 'git-${asset.version}');
    try {
      if (cancelToken?.isCancelled ?? false) {
        throw OperationCancelledException();
      }
      _emit(InstallerProgress(
        status: GitInstallStatus.extracting,
        message: 'Extracting into an isolated staging directory',
      ));
      // Extract into staging first so an existing install is never overwritten
      // by a partially extracted tree.
      await _extractPlanned(planned, stagingDirectory, cancelToken);
    } on InstallerIntegrityException catch (error) {
      return GitInstallResult(
        status: GitInstallStatus.failed,
        channel: asset.channel,
        message: error.message,
      );
    } on OperationCancelledException {
      return GitInstallResult(
        status: GitInstallStatus.cancelled,
        channel: asset.channel,
        message: 'Extraction cancelled; the existing installation was left '
            'untouched and nothing was committed.',
      );
    }

    if (cancelToken?.isCancelled ?? false) {
      return GitInstallResult(
        status: GitInstallStatus.cancelled,
        channel: asset.channel,
        message: 'Cancelled before commit; the existing installation was left '
            'untouched.',
      );
    }

    final stagingExecutable = await locateGitExecutable(stagingDirectory);
    if (stagingExecutable == null) {
      return GitInstallResult(
        status: GitInstallStatus.failed,
        channel: asset.channel,
        message: 'The verified archive contains no usable git executable; '
            'nothing was installed.',
      );
    }

    final String committedDirectory;
    try {
      committedDirectory =
          await commitStaging(stagingDirectory, destination);
    } on InstallerIntegrityException catch (error) {
      return GitInstallResult(
        status: GitInstallStatus.failed,
        channel: asset.channel,
        message: error.message,
      );
    }

    final executable = await locateGitExecutable(committedDirectory);

    _emit(InstallerProgress(
      status: executable == null
          ? GitInstallStatus.failed
          : GitInstallStatus.completed,
      message: executable == null
          ? 'Installed tree contains no usable git executable.'
          : 'Installed ${asset.displayName} ${asset.version}',
    ));

    if (executable == null) {
      return GitInstallResult(
        status: GitInstallStatus.failed,
        channel: asset.channel,
        message: 'The installed tree at $committedDirectory contains no usable '
            'git executable.',
        installDirectory: committedDirectory,
      );
    }

    return GitInstallResult(
      status: GitInstallStatus.completed,
      channel: asset.channel,
      message: 'Installed ${asset.displayName} ${asset.version} into '
          '$committedDirectory',
      installDirectory: committedDirectory,
      executablePath: executable,
      providerVerification:
          'official SHA-256 matched ${asset.sha256} (${asset.trustedMetadata ?? 'published digest'})',
      environment: GitEnvironment.installed(
        executablePath: executable,
        version: asset.version,
      ),
    );
  }

  String _stagingDirectoryFor(InstallerAsset asset) {
    final suffix = DateTime.now().microsecondsSinceEpoch;
    return p.join(toolsDirectory, '.staging-${asset.version}-$suffix');
  }

  /// Resolves and validates [files] against [destination] without writing.
  ///
  /// Throws [InstallerIntegrityException] for absolute paths, `..` traversal,
  /// or entries that resolve outside the destination.
  Map<String, ArchiveFile> planExtraction(
    List<ArchiveFile> files,
    String destination,
  ) {
    final root = p.normalize(p.absolute(destination));
    final planned = <String, ArchiveFile>{};
    for (final file in files) {
      final name = file.name.replaceAll('\\', '/');
      if (name.isEmpty) continue;
      if (name.startsWith('/') || RegExp(r'^[a-zA-Z]:').hasMatch(name)) {
        throw InstallerIntegrityException(
          'Archive entry uses an absolute path: ${file.name}',
        );
      }
      if (name.split('/').contains('..')) {
        throw InstallerIntegrityException(
          'Archive entry escapes the destination: ${file.name}',
        );
      }
      final target = p.normalize(p.join(root, name));
      if (!p.isWithin(root, target) && target != root) {
        throw InstallerIntegrityException(
          'Archive entry escapes the destination: ${file.name}',
        );
      }
      if (planned.containsKey(target)) {
        throw InstallerIntegrityException(
          'Archive contains duplicate entries for ${file.name}',
        );
      }
      planned[target] = file;
    }
    return planned;
  }

  Future<void> _extractPlanned(
    Map<String, ArchiveFile> planned,
    String destination,
    CancelToken? cancelToken,
  ) async {
    await Directory(destination).create(recursive: true);
    for (final entry in planned.entries) {
      cancelToken?.throwIfCancelled();
      final target = entry.key;
      final file = entry.value;
      if (file.isFile) {
        final entity = File(target);
        await entity.parent.create(recursive: true);
        await entity.writeAsBytes(file.content as List<int>, flush: true);
        if (!Platform.isWindows && p.basename(target) == 'git') {
          await _makeExecutable(target);
        }
      } else {
        await Directory(target).create(recursive: true);
      }
    }
  }

  /// Moves a fully staged tree into [destination] without overwriting an
  /// existing installation.
  Future<String> commitStaging(String stagingDirectory, String destination) async {
    final destinationDir = Directory(destination);
    if (await destinationDir.exists()) {
      throw InstallerIntegrityException(
        'Destination $destination already exists; refusing to overwrite an '
        'existing installation.',
      );
    }
    final staging = Directory(stagingDirectory);
    if (!await staging.exists()) {
      throw InstallerIntegrityException(
        'Staging directory $stagingDirectory is missing; nothing was installed.',
      );
    }
    await Directory(p.dirname(destination)).create(recursive: true);
    await staging.rename(destination);
    return destination;
  }

  Future<void> _makeExecutable(String path) async {
    try {
      await Process.run('chmod', <String>['+x', path]);
    } catch (_) {
      // Best effort; extraction still succeeded.
    }
  }

  /// Finds a usable git executable inside [directory], checking links too.
  static Future<String?> locateGitExecutable(String directory) async {
    final candidates = <String>[
      'git',
      'git.exe',
      'bin/git',
      'bin/git.exe',
      'cmd/git.exe',
      'mingw64/bin/git.exe',
      'usr/bin/git',
      'mingw64/bin/git',
      'usr/bin/git.exe',
    ];
    for (final candidate in candidates) {
      final path = p.joinAll(<String>[directory, ...candidate.split('/')]);
      final resolved = await _usableFile(path);
      if (resolved != null) return resolved;
    }
    return null;
  }

  static Future<String?> _usableFile(String path) async {
    try {
      final type = await FileSystemEntity.type(path);
      if (type == FileSystemEntityType.file) return path;
      if (type == FileSystemEntityType.link) {
        final target = await Link(path).target();
        final resolved = p.isAbsolute(target)
            ? target
            : p.join(p.dirname(path), target);
        if ((await FileSystemEntity.type(resolved)) ==
            FileSystemEntityType.file) {
          return path;
        }
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  /// Decodes archive bytes according to [kind].
  static List<ArchiveFile> decodeArchive(ArchiveKind kind, List<int> bytes) {
    switch (kind) {
      case ArchiveKind.zip:
        return ZipDecoder().decodeBytes(bytes).files;
      case ArchiveKind.tarGz:
        final tar = GZipDecoder().decodeBytes(bytes);
        return TarDecoder().decodeBytes(tar).files;
      case ArchiveKind.raw:
        return <ArchiveFile>[
          ArchiveFile('git', bytes.length, bytes),
        ];
    }
  }

  /// Legacy single-step extraction used by callers that already validated the
  /// archive; still rejects traversal and absolute paths.
  Future<void> extractSafely(
    List<ArchiveFile> files,
    String destination,
    CancelToken? cancelToken,
  ) async {
    final planned = planExtraction(files, destination);
    await _extractPlanned(planned, destination, cancelToken);
  }

  /// Re-runs environment detection after an install.
  Future<GitEnvironment> recheck({CancelToken? cancelToken}) async {
    cancelToken?.throwIfCancelled();
    final detector = environmentDetector;
    if (detector != null) {
      return detector();
    }
    return environmentOverride ??
        GitEnvironment.missing(reason: 'No Git detected after installation.');
  }

  /// Closes the progress stream.
  Future<void> dispose() async {
    await _progressController.close();
  }

  /// Lowercase hex SHA-256 of [bytes] (test helper; never used as trust root).
  static String sha256OfBytes(List<int> bytes) =>
      sha256.convert(bytes).toString();

  /// Parses an authoritative checksum line such as
  /// `<sha256> *MinGit-2.56.1.2-64-bit.zip`.
  static String? parseDatedChecksumFile(String content, String assetFileName) {
    for (final line in const LineSplitter().convert(content)) {
      final trimmed = line.trim();
      if (trimmed.isEmpty) continue;
      final match =
          RegExp(r'^([0-9a-fA-F]{64})\s+[* ]?(.+)$').firstMatch(trimmed);
      if (match == null) continue;
      final name = match.group(2)!.trim();
      if (p.basename(name) == assetFileName) {
        return match.group(1)!.toLowerCase();
      }
    }
    return null;
  }
}
