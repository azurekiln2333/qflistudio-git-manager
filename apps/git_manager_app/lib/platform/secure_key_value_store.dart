import 'dart:collection';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Minimal secret storage contract used by the desktop shell.
///
/// The app never persists credentials in plain text and never writes them into
/// `.git/config`. Implementations either talk to the OS keychain or, in tests,
/// to memory.
abstract class SecureKeyValueStore {
  Future<String?> read(String key);

  Future<void> write(String key, String value);

  Future<void> delete(String key);

  Future<void> deleteAll();
}

/// Keychain-backed store used by the standalone desktop app.
///
/// On macOS this resolves to the login keychain, on Windows to the credential
/// manager, and on Linux to the Secret Service via `libsecret`. When the
/// desktop keychain is unavailable the write fails loudly instead of silently
/// falling back to a plain file.
class FlutterSecureKeyValueStore implements SecureKeyValueStore {
  FlutterSecureKeyValueStore([FlutterSecureStorage? storage])
      : _storage = storage ?? const FlutterSecureStorage();

  static const String keyPrefix = 'qflistudio.git_manager.';

  final FlutterSecureStorage _storage;

  @override
  Future<String?> read(String key) => _storage.read(key: '$keyPrefix$key');

  @override
  Future<void> write(String key, String value) {
    return _storage.write(key: '$keyPrefix$key', value: value);
  }

  @override
  Future<void> delete(String key) => _storage.delete(key: '$keyPrefix$key');

  @override
  Future<void> deleteAll() async {
    final existing = await _storage.readAll();
    for (final key in existing.keys) {
      if (key.startsWith(keyPrefix)) {
        await _storage.delete(key: key);
      }
    }
  }
}

/// Deterministic in-memory store for widget tests and smoke tests.
class InMemorySecureKeyValueStore implements SecureKeyValueStore {
  final Map<String, String> _values = <String, String>{};

  Map<String, String> get snapshot => UnmodifiableMapView(_values);

  @override
  Future<String?> read(String key) async => _values[key];

  @override
  Future<void> write(String key, String value) async {
    _values[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    _values.remove(key);
  }

  @override
  Future<void> deleteAll() async {
    _values.clear();
  }
}
