/// Credential editor backed by the injected [CredentialVault].
library;

import 'package:flutter/material.dart';
import 'package:git_multi_remote_core/git_multi_remote_core.dart';

/// Lets the user store or remove credentials for one remote.
///
/// Secrets are written only through the injected [CredentialVault]; the UI
/// never persists them, logs them, or copies them into `.git/config`.
class RemoteCredentialDialog extends StatefulWidget {
  const RemoteCredentialDialog({
    super.key,
    required this.vault,
    required this.repositoryId,
    required this.remoteName,
    required this.host,
  });

  final CredentialVault vault;
  final String repositoryId;
  final String remoteName;
  final String host;

  /// Returns true when a credential was written or deleted.
  static Future<bool?> show(
    BuildContext context, {
    required CredentialVault vault,
    required String repositoryId,
    required String remoteName,
    required String host,
  }) {
    return showDialog<bool>(
      context: context,
      builder: (context) => RemoteCredentialDialog(
        vault: vault,
        repositoryId: repositoryId,
        remoteName: remoteName,
        host: host,
      ),
    );
  }

  @override
  State<RemoteCredentialDialog> createState() => _RemoteCredentialDialogState();
}

class _RemoteCredentialDialogState extends State<RemoteCredentialDialog> {
  final _formKey = GlobalKey<FormState>();
  final _username = TextEditingController();
  final _password = TextEditingController();

  bool _loading = true;
  bool _hasStored = false;
  bool _obscure = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final stored = await widget.vault.read(
        repositoryId: widget.repositoryId,
        remoteName: widget.remoteName,
        host: widget.host,
      );
      if (!mounted) return;
      setState(() {
        _hasStored = stored != null;
        _username.text = stored?.username ?? '';
        _loading = false;
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Could not read stored credential: $error';
      });
    }
  }

  @override
  void dispose() {
    _username.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() => _error = null);
    try {
      await widget.vault.write(
        repositoryId: widget.repositoryId,
        remoteName: widget.remoteName,
        host: widget.host,
        credential: GitCredential(
          username: _username.text.trim().isEmpty ? null : _username.text.trim(),
          password: _password.text.isEmpty ? null : _password.text,
        ),
      );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } on Object catch (error) {
      if (!mounted) return;
      setState(() => _error = 'Could not store credential: $error');
    }
  }

  Future<void> _remove() async {
    setState(() => _error = null);
    try {
      await widget.vault.delete(
        repositoryId: widget.repositoryId,
        remoteName: widget.remoteName,
        host: widget.host,
      );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } on Object catch (error) {
      if (!mounted) return;
      setState(() => _error = 'Could not delete credential: $error');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      key: const ValueKey<String>('remote-credential-dialog'),
      title: Text('Credentials for ${widget.remoteName}'),
      content: SizedBox(
        width: 440,
        child: _loading
            ? const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()),
              )
            : Form(
                key: _formKey,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      'Stored in the platform secure credential store, scoped to '
                      'this repository and host.',
                      style: theme.textTheme.bodySmall,
                    ),
                    const SizedBox(height: 12),
                    _Detail(label: 'Host', value: widget.host),
                    _Detail(label: 'Remote', value: widget.remoteName),
                    _Detail(
                      label: 'State',
                      value: _hasStored
                          ? 'A credential is stored'
                          : 'No credential stored',
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      key: const ValueKey<String>('credential-username-field'),
                      controller: _username,
                      decoration: const InputDecoration(
                        labelText: 'Username',
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      key: const ValueKey<String>('credential-password-field'),
                      controller: _password,
                      obscureText: _obscure,
                      decoration: InputDecoration(
                        labelText: 'Password or personal access token',
                        isDense: true,
                        suffixIcon: IconButton(
                          tooltip: _obscure ? 'Show' : 'Hide',
                          icon: Icon(
                            _obscure
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                            size: 18,
                          ),
                          onPressed: () =>
                              setState(() => _obscure = !_obscure),
                        ),
                      ),
                      validator: (value) {
                        if ((value == null || value.isEmpty) && !_hasStored) {
                          return 'Enter a password or access token.';
                        }
                        return null;
                      },
                    ),
                    if (_error != null) ...<Widget>[
                      const SizedBox(height: 10),
                      Text(
                        _error!,
                        key: const ValueKey<String>('credential-error'),
                        style: theme.textTheme.bodySmall
                            ?.copyWith(color: theme.colorScheme.error),
                      ),
                    ],
                  ],
                ),
              ),
      ),
      actions: <Widget>[
        TextButton(
          key: const ValueKey<String>('credential-cancel'),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        if (_hasStored)
          TextButton(
            key: const ValueKey<String>('credential-delete'),
            onPressed: _loading ? null : _remove,
            child: const Text('Remove stored credential'),
          ),
        FilledButton(
          key: const ValueKey<String>('credential-save'),
          onPressed: _loading ? null : _save,
          child: const Text('Save credential'),
        ),
      ],
    );
  }
}

class _Detail extends StatelessWidget {
  const _Detail({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: <Widget>[
          SizedBox(
            width: 90,
            child: Text(
              label,
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ),
          Expanded(child: Text(value, style: theme.textTheme.bodySmall)),
        ],
      ),
    );
  }
}
