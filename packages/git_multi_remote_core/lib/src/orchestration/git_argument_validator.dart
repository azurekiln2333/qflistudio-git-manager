/// Validation helpers for remote names, URLs, and refspecs.
library;

/// Thrown when a remote or refspec value would be unsafe to pass to Git.
class GitArgumentException implements Exception {
  GitArgumentException(this.message);

  final String message;

  @override
  String toString() => 'GitArgumentException: $message';
}

/// Validation rules that keep Git invocations unambiguous and credential-free.
class GitArgumentValidator {
  const GitArgumentValidator._();

  /// Git remote names must not look like options or contain separators.
  static final RegExp remoteNamePattern = RegExp(r'^[A-Za-z0-9][A-Za-z0-9._-]*$');

  /// A branch name usable in a refspec (no `..`, no leading `-`, no spaces).
  static final RegExp branchNamePattern = RegExp(
    r'^[A-Za-z0-9][A-Za-z0-9._/-]*(?<!\.lock)(?<!\.)$',
  );

  /// Rejects remote names that would be parsed as Git options.
  static void validateRemoteName(String name) {
    if (name.isEmpty) {
      throw GitArgumentException('Remote name must not be empty.');
    }
    if (name.startsWith('-')) {
      throw GitArgumentException(
        'Remote name "$name" must not start with "-" because Git would treat '
        'it as an option.',
      );
    }
    if (!remoteNamePattern.hasMatch(name)) {
      throw GitArgumentException(
        'Remote name "$name" may only contain letters, digits, dot, '
        'underscore, and hyphen.',
      );
    }
    if (name.contains('..')) {
      throw GitArgumentException('Remote name "$name" must not contain "..".');
    }
  }

  /// Rejects remote names that cannot be mapped to a safe Git remote path.
  static void validateBranchName(String branch) {
    if (branch.isEmpty) {
      throw GitArgumentException('Branch name must not be empty.');
    }
    if (branch.startsWith('-')) {
      throw GitArgumentException(
        'Branch name "$branch" must not start with "-" because Git would treat '
        'it as an option.',
      );
    }
    if (branch.startsWith('/') || branch.endsWith('/')) {
      throw GitArgumentException(
        'Branch name "$branch" must not start or end with "/".',
      );
    }
    if (branch.contains('..') || branch.contains('//')) {
      throw GitArgumentException(
        'Branch name "$branch" must not contain ".." or "//".',
      );
    }
    if (!branchNamePattern.hasMatch(branch)) {
      throw GitArgumentException('Branch name "$branch" contains invalid characters.');
    }
    if (branch.endsWith('.lock')) {
      throw GitArgumentException('Branch name "$branch" must not end with ".lock".');
    }
  }

  /// Rejects URLs carrying embedded credentials.
  ///
  /// Credentials belong in the injected [CredentialVault], never in
  /// `.git/config`, the command line, or a log.
  static void validateRemoteUrl(String url) {
    if (url.trim().isEmpty) {
      throw GitArgumentException('Remote URL must not be empty.');
    }
    if (url.startsWith('-')) {
      throw GitArgumentException(
        'Remote URL must not start with "-"; Git would treat it as an option.',
      );
    }
    final uri = Uri.tryParse(url);
    if (uri != null && uri.hasAuthority && uri.userInfo.isNotEmpty) {
      throw GitArgumentException(
        'Remote URL must not embed credentials; store them in the credential '
        'vault instead.',
      );
    }
    if (RegExp(r'^[a-zA-Z][a-zA-Z0-9+.\-]*://[^/\s@]+@').hasMatch(url)) {
      throw GitArgumentException(
        'Remote URL must not embed credentials; store them in the credential '
        'vault instead.',
      );
    }
  }

  /// Builds `local:remote` refspec pieces after validating both sides.
  static String buildPushRefspec(String localBranch, String remoteBranch) {
    validateBranchName(localBranch);
    validateBranchName(remoteBranch);
    return '$localBranch:refs/heads/$remoteBranch';
  }

  /// Builds a fetch refspec for `refs/remotes/<remote>/<branch>`.
  static String buildFetchRefspec(String remoteName, String remoteBranch) {
    validateRemoteName(remoteName);
    validateBranchName(remoteBranch);
    return '+refs/heads/$remoteBranch:refs/remotes/$remoteName/$remoteBranch';
  }
}
