import 'dart:convert';
import 'dart:io';

import 'package:git_multi_remote_core/git_multi_remote_core.dart';

/// Record of one completed official Git installation.
///
/// The record lives in the app support directory and lets a restart reuse the
/// exact executable that was verified and installed, instead of re-detecting a
/// PATH entry that may not exist for an app-managed tool directory.
class GitInstallationRecord {
  const GitInstallationRecord({
    required this.executablePath,
    required this.installDirectory,
    required this.version,
    required this.installedAt,
  });

  static const int schemaVersion = 1;
  static const String fileName = 'installed_git.json';

  final String executablePath;
  final String installDirectory;
  final String version;
  final DateTime installedAt;

  /// Builds a record from a successful installer result.
  static GitInstallationRecord? fromInstallResult(GitInstallResult result) {
    final executable = result.executablePath;
    final directory = result.installDirectory;
    if (!result.isSuccess || executable == null || directory == null) {
      return null;
    }
    return GitInstallationRecord(
      executablePath: executable,
      installDirectory: directory,
      version: result.environment?.version ?? 'unknown',
      installedAt: DateTime.now(),
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'schemaVersion': schemaVersion,
        'executablePath': executablePath,
        'installDirectory': installDirectory,
        'version': version,
        'installedAt': installedAt.toIso8601String(),
      };

  static GitInstallationRecord? fromJson(Map<String, Object?> json) {
    final version = json['schemaVersion'];
    if (version is int && version > schemaVersion) {
      return null;
    }
    final executable = json['executablePath'];
    final directory = json['installDirectory'];
    if (executable is! String || executable.isEmpty) {
      return null;
    }
    if (directory is! String || directory.isEmpty) {
      return null;
    }
    final installedAtRaw = json['installedAt'];
    final installedAt = installedAtRaw is String
        ? DateTime.tryParse(installedAtRaw) ?? DateTime.fromMillisecondsSinceEpoch(0)
        : DateTime.fromMillisecondsSinceEpoch(0);
    return GitInstallationRecord(
      executablePath: executable,
      installDirectory: directory,
      version: json['version'] is String ? json['version']! as String : 'unknown',
      installedAt: installedAt,
    );
  }
}

/// Finds the Git executable installed by the app, including after a restart.
///
/// Search order:
/// 1. the executable recorded at install time, when the file still exists;
/// 2. every `git-*` directory under the app tools directory, newest first,
///    resolved with the same candidate list the installer used to verify the
///    extracted tree.
///
/// The locator never invents a path and never falls back to an unverified
/// binary.
class InstalledGitLocator {
  InstalledGitLocator({
    required this.supportDirectory,
    required this.toolsDirectory,
  });

  final Directory supportDirectory;
  final Directory toolsDirectory;

  File get recordFile =>
      File('${supportDirectory.path}${Platform.pathSeparator}'
          '${GitInstallationRecord.fileName}');

  /// Persists a successful installation so the next start reuses it.
  Future<void> remember(GitInstallResult result) async {
    final record = GitInstallationRecord.fromInstallResult(result);
    if (record == null) {
      return;
    }
    await supportDirectory.create(recursive: true);
    final temporary = File('${recordFile.path}.tmp');
    await temporary.writeAsString(
      const JsonEncoder.withIndent('  ').convert(record.toJson()),
      flush: true,
    );
    await temporary.rename(recordFile.path);
  }

  /// Reads the persisted record, if any.
  Future<GitInstallationRecord?> readRecord() async {
    try {
      if (!await recordFile.exists()) {
        return null;
      }
      final decoded = jsonDecode(await recordFile.readAsString());
      if (decoded is! Map) {
        return null;
      }
      return GitInstallationRecord.fromJson(
        decoded.map<String, Object?>((key, value) => MapEntry('$key', value)),
      );
    } on FormatException {
      return null;
    } on FileSystemException {
      return null;
    }
  }

  /// Resolves the app-managed Git executable, or null when none is installed.
  Future<String?> locate() async {
    final recorded = await readRecord();
    if (recorded != null && await _isExecutable(recorded.executablePath)) {
      return recorded.executablePath;
    }
    final scanned = await scanToolDirectories();
    return scanned.isEmpty ? null : scanned.first;
  }

  /// Resolves every app-managed Git executable, newest installation first.
  Future<List<String>> scanToolDirectories() async {
    final directories = await _candidateDirectories();
    final found = <String>[];
    for (final directory in directories) {
      final executable = await OfficialGitInstaller.locateGitExecutable(directory);
      if (executable != null && !found.contains(executable)) {
        found.add(executable);
      }
    }
    return found;
  }

  Future<List<String>> _candidateDirectories() async {
    try {
      if (!await toolsDirectory.exists()) {
        return const <String>[];
      }
      final entries = await toolsDirectory
          .list(followLinks: false)
          .where((entity) => entity is Directory)
          .cast<Directory>()
          .toList();
      final managed = entries.where(
        (directory) => _baseName(directory.path).startsWith('git-'),
      );
      final sorted = managed.toList()
        ..sort((a, b) => _baseName(b.path).compareTo(_baseName(a.path)));
      final others = entries.where(
        (directory) => !_baseName(directory.path).startsWith('git-'),
      );
      return <String>[
        for (final directory in sorted) directory.path,
        for (final directory in others) directory.path,
      ];
    } on FileSystemException {
      return const <String>[];
    }
  }

  static String _baseName(String path) {
    final normalized = path.replaceAll('\\', '/');
    final index = normalized.lastIndexOf('/');
    return index >= 0 ? normalized.substring(index + 1) : normalized;
  }

  static Future<bool> _isExecutable(String path) async {
    try {
      return await FileSystemEntity.type(path) == FileSystemEntityType.file;
    } on FileSystemException {
      return false;
    }
  }
}

/// Decides whether a folder is a Git working tree the app may manage.
///
/// A plain folder is rejected so nothing is written into a directory that is
/// not a repository, and no entry is persisted to the user's repository list.
Future<bool> isGitWorkingTree(String path) async {
  if (path.trim().isEmpty) {
    return false;
  }
  try {
    final type = await FileSystemEntity.type(path);
    if (type != FileSystemEntityType.directory &&
        type != FileSystemEntityType.link) {
      return false;
    }
    final separator = Platform.pathSeparator;
    final marker = '$path$separator.git';
    final markerType = await FileSystemEntity.type(marker);
    return markerType == FileSystemEntityType.directory ||
        markerType == FileSystemEntityType.file ||
        markerType == FileSystemEntityType.link;
  } on FileSystemException {
    return false;
  }
}
