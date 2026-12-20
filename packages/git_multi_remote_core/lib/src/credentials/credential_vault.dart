/// Injected credential vault contract.
library;

/// Credential pair for username/password or token authentication.
class GitCredential {
  const GitCredential({
    this.username,
    this.password,
  });

  final String? username;

  /// Password or personal access token. Never persist in `.git/config`.
  final String? password;

  @override
  String toString() => 'GitCredential(username: ${username == null ? '<none>' : '<set>'}, password: <redacted>)';
}

/// Injected credential store scoped by repository and remote host/name.
///
/// Implementations may wrap OS secure storage or an embedding host's vault.
/// Core never writes credentials into `.git/config` or logs.
abstract class CredentialVault {
  /// Reads a credential for [repositoryId] and [remoteName]/[host].
  Future<GitCredential?> read({
    required String repositoryId,
    required String remoteName,
    required String host,
  });

  /// Stores a credential for [repositoryId] and [remoteName]/[host].
  Future<void> write({
    required String repositoryId,
    required String remoteName,
    required String host,
    required GitCredential credential,
  });

  /// Deletes a stored credential.
  Future<void> delete({
    required String repositoryId,
    required String remoteName,
    required String host,
  });
}

/// Deterministic host derivation helper for credential scoping.
String credentialHostFromUrl(String url) {
  final uri = Uri.tryParse(url);
  if (uri != null && uri.host.isNotEmpty) return uri.host;
  // SCP-like `git@github.com:org/repo.git`.
  final scp = RegExp(r'^[^@/\s]+@([^:/\s]+):').firstMatch(url);
  if (scp != null) return scp.group(1)!;
  return url;
}
