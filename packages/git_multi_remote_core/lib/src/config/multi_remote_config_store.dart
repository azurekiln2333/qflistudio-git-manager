/// Multi-remote configuration persistence under `.git/`.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../models/repository_config.dart';
import '../models/remote_config.dart';

/// Thrown when saved configuration violates security requirements.
class ConfigSecurityException implements Exception {
  ConfigSecurityException(this.message);

  final String message;

  @override
  String toString() => 'ConfigSecurityException: $message';
}

/// Result of loading repository configuration, including legacy URL warnings.
class RepositoryConfigLoadResult {
  const RepositoryConfigLoadResult({
    required this.config,
    this.warnings = const <String>[],
    this.migrationRequiredRemotes = const <String>[],
  });

  final RepositoryConfig config;
  final List<String> warnings;

  /// Remote names whose stored `.git/config` URL contained credentials and
  /// must be migrated to credential-free URLs.
  final List<String> migrationRequiredRemotes;
}

/// Persists multi-remote configuration atomically inside `.git/`.
///
/// Native remote names and URLs remain Git remotes. Branch mappings, groups,
/// and policies are stored in the namespaced file `.git/qfli-git-manager.json`.
class MultiRemoteConfigStore {
  MultiRemoteConfigStore({this.fileName = 'qfli-git-manager.json'});

  static const String defaultFileName = 'qfli-git-manager.json';

  final String fileName;

  /// Resolves the `.git` directory for [repositoryPath].
  Future<Directory> gitDirectoryFor(String repositoryPath) async {
    final direct = Directory(p.join(repositoryPath, '.git'));
    if (await direct.exists()) return direct;
    // Support repositories where `.git` is a file containing `gitdir: ...`.
    final gitFile = File(p.join(repositoryPath, '.git'));
    if (await gitFile.exists()) {
      final content = (await gitFile.readAsString()).trim();
      if (content.startsWith('gitdir:')) {
        final target = content.substring('gitdir:'.length).trim();
        return Directory(p.isAbsolute(target) ? target : p.join(repositoryPath, target));
      }
    }
    return direct;
  }

  /// Path to the namespaced config file for [repositoryPath].
  Future<String> configPathFor(String repositoryPath) async {
    final gitDir = await gitDirectoryFor(repositoryPath);
    return p.join(gitDir.path, fileName);
  }

  /// Lists native remote names configured in `.git/config`, if readable.
  Future<List<String>> listNativeRemotes(String repositoryPath) async {
    final configFile = File(p.join((await gitDirectoryFor(repositoryPath)).path, 'config'));
    if (!await configFile.exists()) return const <String>[];
    final text = await configFile.readAsString();
    final names = <String>[];
    for (final line in const LineSplitter().convert(text)) {
      final match = RegExp(r'^\s*\[remote "([^"]+)"\]\s*$').firstMatch(line);
      if (match != null) names.add(match.group(1)!);
    }
    return names;
  }

  /// Loads persisted config. Missing files yield an empty configuration.
  Future<RepositoryConfigLoadResult> load(String repositoryPath) async {
    final configFilePath = await configPathFor(repositoryPath);
    final file = File(configFilePath);
    final warnings = <String>[];
    final migration = <String>[];
    RepositoryConfig config;
    if (!await file.exists()) {
      config = RepositoryConfig();
    } else {
      try {
        final decoded = jsonDecode(await file.readAsString());
        if (decoded is Map) {
          config = RepositoryConfig.fromJson(
            decoded.map((k, v) => MapEntry(k.toString(), v)),
          );
        } else {
          warnings.add('Config file is not a JSON object; using defaults.');
          config = RepositoryConfig();
        }
      } catch (error) {
        warnings.add('Failed to parse config file: $error; using defaults.');
        config = RepositoryConfig();
      }
    }

    // Merge native remote URLs from `.git/config` and redact credentials.
    final nativeUrls = await _readNativeRemoteUrls(repositoryPath);
    final merged = <RemoteConfig>[];
    final seen = <String>{};
    for (final remote in config.remotes) {
      seen.add(remote.name);
      final nativeUrl = nativeUrls[remote.name];
      var url = remote.url;
      if (url.isEmpty && nativeUrl != null) url = nativeUrl;
      final redacted = redactUrl(url);
      if (redacted != url) {
        migration.add(remote.name);
        warnings.add(
          'Remote "${remote.name}" has credentials embedded in its URL; '
          'they were redacted and must be removed from .git/config.',
        );
        url = redacted;
      }
      merged.add(remote.copyWith(url: url));
    }
    for (final entry in nativeUrls.entries) {
      if (seen.contains(entry.key)) continue;
      final redacted = redactUrl(entry.value);
      if (redacted != entry.value) {
        migration.add(entry.key);
        warnings.add(
          'Remote "${entry.key}" has credentials embedded in its URL; '
          'they were redacted and must be removed from .git/config.',
        );
      }
      merged.add(
        RemoteConfig(
          name: entry.key,
          url: redacted,
          fetchPolicy: FetchPolicy.allHeads,
          pushPolicy: PushPolicy.currentBranchOnly,
        ),
      );
    }
    final resultConfig = config.copyWith(remotes: merged);
    return RepositoryConfigLoadResult(
      config: resultConfig,
      warnings: warnings,
      migrationRequiredRemotes: migration,
    );
  }

  /// Loads only the configuration model.
  Future<RepositoryConfig> loadConfig(String repositoryPath) async {
    final result = await load(repositoryPath);
    return result.config;
  }

  /// Validates and saves [config] atomically.
  ///
  /// Rejects duplicate remote names, empty names, and URLs containing
  /// user/password/token material.
  Future<void> save(String repositoryPath, RepositoryConfig config) async {
    final names = <String>{};
    for (final remote in config.remotes) {
      if (remote.name.trim().isEmpty) {
        throw ConfigSecurityException('Remote name must not be empty.');
      }
      if (!names.add(remote.name)) {
        throw ConfigSecurityException('Duplicate remote name "${remote.name}".');
      }
      if (urlContainsCredentials(remote.url)) {
        throw ConfigSecurityException(
          'Remote "${remote.name}" URL must not contain credentials.',
        );
      }
    }

    final targetPath = await configPathFor(repositoryPath);
    final dir = Directory(p.dirname(targetPath));
    await dir.create(recursive: true);
    final tempPath = '$targetPath.${DateTime.now().microsecondsSinceEpoch}.tmp';
    final file = File(tempPath);
    await file.writeAsString(
      const JsonEncoder.withIndent('  ').convert(config.toJson()),
      flush: true,
    );
    await file.rename(targetPath);
  }

  /// Returns true when [url] embeds a username/password/token component.
  static bool urlContainsCredentials(String url) {
    final uri = Uri.tryParse(url);
    if (uri != null && uri.hasAuthority) {
      if (uri.userInfo.isNotEmpty) return true;
    }
    // Detect `scheme://user:pass@host` when Uri parsing is lenient.
    return RegExp(r'^[a-zA-Z][a-zA-Z0-9+.\-]*://[^/\s@]+@').hasMatch(url);
  }

  /// Replaces embedded URL credentials with `***` for safe display.
  static String redactUrl(String url) {
    return url.replaceAllMapped(
      RegExp(r'([a-zA-Z][a-zA-Z0-9+.\-]*://)([^/\s@]+)@'),
      (m) => '${m.group(1)}***@',
    );
  }

  Future<Map<String, String>> _readNativeRemoteUrls(String repositoryPath) async {
    final configFile = File(p.join((await gitDirectoryFor(repositoryPath)).path, 'config'));
    if (!await configFile.exists()) return const <String, String>{};
    final lines = const LineSplitter().convert(await configFile.readAsString());
    final urls = <String, String>{};
    String? currentRemote;
    for (final raw in lines) {
      final trimmed = raw.trim();
      final section = RegExp(r'^\[remote "([^"]+)"\]$').firstMatch(trimmed);
      if (section != null) {
        currentRemote = section.group(1);
        continue;
      }
      if (trimmed.startsWith('[')) {
        currentRemote = null;
        continue;
      }
      if (currentRemote != null) {
        final urlMatch = RegExp(r'^url\s*=\s*(.*)$').firstMatch(trimmed);
        if (urlMatch != null) {
          urls[currentRemote] = urlMatch.group(1)!.trim();
        }
      }
    }
    return urls;
  }
}
