import 'dart:convert';

import 'package:git_multi_remote_core/git_multi_remote_core.dart';

import 'secure_key_value_store.dart';

/// [CredentialVault] backed by the OS secure credential store.
///
/// Every entry is scoped by repository, remote name, and remote host, so the
/// same token for two different repositories never collides. Values are JSON
/// blobs and are never written to `.git/config`, logs, or plain files.
class SecureStorageCredentialVault implements CredentialVault {
  SecureStorageCredentialVault(this._store);

  static const String keyPrefix = 'credentials';

  final SecureKeyValueStore _store;

  /// Builds the storage key for one scoped credential.
  static String storageKey({
    required String repositoryId,
    required String remoteName,
    required String host,
  }) {
    return <String>[
      keyPrefix,
      _segment(host),
      _segment(repositoryId),
      _segment(remoteName),
    ].join('/');
  }

  @override
  Future<GitCredential?> read({
    required String repositoryId,
    required String remoteName,
    required String host,
  }) async {
    final raw = await _store.read(
      storageKey(
        repositoryId: repositoryId,
        remoteName: remoteName,
        host: host,
      ),
    );
    if (raw == null || raw.isEmpty) {
      return null;
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) {
        return null;
      }
      final username = decoded['username'];
      final password = decoded['password'];
      if (password is! String) {
        return null;
      }
      return GitCredential(
        username: username is String && username.isNotEmpty ? username : null,
        password: password,
      );
    } on FormatException {
      return null;
    }
  }

  @override
  Future<void> write({
    required String repositoryId,
    required String remoteName,
    required String host,
    required GitCredential credential,
  }) async {
    final password = credential.password;
    if (password == null || password.isEmpty) {
      throw ArgumentError(
        'Refusing to store a credential without a password or token.',
      );
    }
    await _store.write(
      storageKey(
        repositoryId: repositoryId,
        remoteName: remoteName,
        host: host,
      ),
      jsonEncode(<String, Object?>{
        if (credential.username != null && credential.username!.isNotEmpty)
          'username': credential.username,
        'password': password,
      }),
    );
  }

  @override
  Future<void> delete({
    required String repositoryId,
    required String remoteName,
    required String host,
  }) {
    return _store.delete(
      storageKey(
        repositoryId: repositoryId,
        remoteName: remoteName,
        host: host,
      ),
    );
  }

  /// Removes every credential belonging to one repository.
  Future<void> deleteRepository(String repositoryId) async {
    // The store has no key enumeration on every platform, so callers delete
    // per remote through [delete]. Kept explicit to avoid silent data loss.
    throw UnsupportedError(
      'Repository-wide credential deletion requires the per-remote keys. '
      'Call delete() for each remote of $repositoryId.',
    );
  }

  static String _segment(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) {
      return '_';
    }
    return trimmed
        .replaceAll(RegExp(r'[\\/:*?"<>|\s]+'), '_')
        .replaceAll(RegExp(r'_+'), '_');
  }
}
