/// Credential redaction utilities.
library;

/// Removes secret values and credential-bearing URL components from text
/// before it is logged, persisted, or displayed.
class CredentialRedactor {
  CredentialRedactor([Iterable<String> secrets = const <String>[]])
      : _secrets = <String>{
          for (final s in secrets)
            if (s.isNotEmpty) s,
        }..addAll(_fromEnvironment());

  static const String mask = '***';

  final Set<String> _secrets;

  static List<String> _fromEnvironment() {
    // Intentionally do not read arbitrary env secrets here; callers inject
    // known credential values. Kept as a hook for future allow-listed env.
    return const <String>[];
  }

  /// Adds a secret value to be masked on every subsequent call.
  void addSecret(String secret) {
    if (secret.isNotEmpty) _secrets.add(secret);
  }

  /// Adds all non-empty values from [secrets].
  void addSecrets(Iterable<String> secrets) {
    for (final s in secrets) {
      addSecret(s);
    }
  }

  static final RegExp _urlCredentials = RegExp(
    r'([a-zA-Z][a-zA-Z0-9+.\-]*://)([^/\s:@]+)(:[^/\s@]*)?@',
  );

  static final RegExp _httpAuthorization = RegExp(
    r'(?i)(authorization\s*[:=]\s*)(bearer|basic|token)?\s*[A-Za-z0-9._~+/=\-]{4,}',
  );

  static final RegExp _keyValueSecrets = RegExp(
    r"(?i)\b(password|passwd|pwd|token|secret|access[_-]?token|api[_-]?key|auth)\s*([:=])\s*(\"[^\"]*\"|'[^']*'|\S+)",
  );

  /// Returns [input] with all known secrets and credential-bearing URL
  /// components masked.
  String redact(String input) {
    if (input.isEmpty) return input;
    var output = input;
    for (final secret in _secrets) {
      if (secret.isNotEmpty) {
        output = output.replaceAll(secret, mask);
      }
    }
    output = output.replaceAllMapped(_urlCredentials, (m) {
      final scheme = m.group(1)!;
      return '$scheme${mask}@';
    });
    output = output.replaceAllMapped(_httpAuthorization, (m) {
      final prefix = m.group(1)!;
      final kind = m.group(2);
      final type = kind == null || kind.isEmpty ? '' : '$kind ';
      return '$prefix$type$mask';
    });
    output = output.replaceAllMapped(_keyValueSecrets, (m) {
      return '${m.group(1)}${m.group(2)}$mask';
    });
    return output;
  }

  /// Redacts every element of [lines].
  List<String> redactAll(Iterable<String> lines) =>
      lines.map(redact).toList(growable: false);

  /// Redacts all string values in a JSON-like structure recursively.
  Object? redactDynamic(Object? value) {
    if (value == null) return null;
    if (value is String) return redact(value);
    if (value is num || value is bool) return value;
    if (value is Map) {
      return <String, Object?>{
        for (final entry in value.entries)
          entry.key.toString():
              _isSensitiveKey(entry.key.toString()) ? mask : redactDynamic(entry.value),
      };
    }
    if (value is List) return value.map(redactDynamic).toList();
    return redact(value.toString());
  }

  static bool _isSensitiveKey(String key) {
    final lower = key.toLowerCase();
    return lower.contains('password') ||
        lower.contains('secret') ||
        lower.contains('token') ||
        lower.contains('passphrase');
  }
}
