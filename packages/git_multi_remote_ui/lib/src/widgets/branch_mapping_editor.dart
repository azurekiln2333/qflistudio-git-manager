/// Remote configuration editor: URL, branch mappings, groups, and policies.
library;

import 'package:flutter/material.dart';
import 'package:git_multi_remote_core/git_multi_remote_core.dart';

/// Dialog rendering for creating or editing one remote.
///
/// Returns the edited [RemoteConfig] when the user saves, or null on cancel.
class RemoteEditorDialog extends StatefulWidget {
  const RemoteEditorDialog({
    super.key,
    this.initial,
    this.availableGroups = const <String>[],
    this.knownRemotes = const <String>[],
  });

  final RemoteConfig? initial;
  final List<String> availableGroups;

  /// Existing remote names, used to reject duplicate names.
  final List<String> knownRemotes;

  static Future<RemoteConfig?> show(
    BuildContext context, {
    RemoteConfig? initial,
    List<String> availableGroups = const <String>[],
    List<String> knownRemotes = const <String>[],
  }) {
    return showDialog<RemoteConfig>(
      context: context,
      barrierDismissible: false,
      builder: (context) => RemoteEditorDialog(
        initial: initial,
        availableGroups: availableGroups,
        knownRemotes: knownRemotes,
      ),
    );
  }

  @override
  State<RemoteEditorDialog> createState() => _RemoteEditorDialogState();
}

class _RemoteEditorDialogState extends State<RemoteEditorDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _url;
  late final TextEditingController _newGroup;
  late final TextEditingController _localBranch;
  late final TextEditingController _remoteBranch;

  late FetchPolicy _fetchPolicy;
  late PushPolicy _pushPolicy;
  late List<BranchMapping> _mappings;
  late Set<String> _groups;

  @override
  void initState() {
    super.initState();
    final initial = widget.initial;
    _name = TextEditingController(text: initial?.name ?? '');
    _url = TextEditingController(text: initial?.url ?? '');
    _newGroup = TextEditingController();
    _localBranch = TextEditingController();
    _remoteBranch = TextEditingController();
    _fetchPolicy = initial?.fetchPolicy ?? FetchPolicy.allHeads;
    _pushPolicy = initial?.pushPolicy ?? PushPolicy.currentBranchOnly;
    _mappings = List<BranchMapping>.of(
      initial?.branchMappings ?? const <BranchMapping>[],
    );
    _groups = <String>{...?initial?.groups};
  }

  @override
  void dispose() {
    _name.dispose();
    _url.dispose();
    _newGroup.dispose();
    _localBranch.dispose();
    _remoteBranch.dispose();
    super.dispose();
  }

  bool get _isEditing => widget.initial != null && widget.initial!.name.isNotEmpty;

  String? _validateName(String? value) {
    final name = value?.trim() ?? '';
    if (name.isEmpty) return 'Remote name is required.';
    if (RegExp(r'\s').hasMatch(name)) return 'Remote name must not contain spaces.';
    final duplicate = widget.knownRemotes.where(
      (existing) => existing == name && existing != widget.initial?.name,
    );
    if (duplicate.isNotEmpty) return 'A remote named "$name" already exists.';
    return null;
  }

  String? _validateUrl(String? value) {
    final url = value?.trim() ?? '';
    if (url.isEmpty) return 'Remote URL is required.';
    if (MultiRemoteConfigStore.urlContainsCredentials(url)) {
      return 'URLs must not embed credentials. Store them in the credential vault.';
    }
    return null;
  }

  void _addMapping() {
    final local = _localBranch.text.trim();
    final remote = _remoteBranch.text.trim();
    if (local.isEmpty || remote.isEmpty) return;
    if (_mappings.any((m) => m.localBranch == local)) {
      _mappings = <BranchMapping>[
        for (final m in _mappings)
          if (m.localBranch == local)
            BranchMapping(localBranch: local, remoteBranch: remote)
          else
            m,
      ];
    } else {
      _mappings = <BranchMapping>[
        ..._mappings,
        BranchMapping(localBranch: local, remoteBranch: remote),
      ];
    }
    _localBranch.clear();
    _remoteBranch.clear();
    setState(() {});
  }

  void _addGroup() {
    final group = _newGroup.text.trim();
    if (group.isEmpty) return;
    _groups = <String>{..._groups, group};
    _newGroup.clear();
    setState(() {});
  }

  void _toggleGroup(String group, bool selected) {
    setState(() {
      if (selected) {
        _groups = <String>{..._groups, group};
      } else {
        _groups = <String>{..._groups}..remove(group);
      }
    });
  }

  void _save() {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final edited = RemoteConfig(
      name: _name.text.trim(),
      url: _url.text.trim(),
      groups: _groups.toList(growable: false),
      fetchPolicy: _fetchPolicy,
      pushPolicy: _pushPolicy,
      branchMappings: List<BranchMapping>.unmodifiable(_mappings),
      flags: widget.initial?.flags ?? const <String, Object?>{},
    );
    Navigator.of(context).pop(edited);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      key: const ValueKey<String>('remote-editor-dialog'),
      title: Text(_isEditing ? 'Edit remote' : 'Add remote'),
      content: SizedBox(
        width: 560,
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                TextFormField(                  key: const ValueKey<String>('remote-name-field'),
                  controller: _name,
                  enabled: !_isEditing,
                  decoration: const InputDecoration(
                    labelText: 'Remote name',
                    hintText: 'origin, gitee, backup',
                  ),
                  validator: _validateName,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  key: const ValueKey<String>('remote-url-field'),
                  controller: _url,
                  decoration: const InputDecoration(
                    labelText: 'Remote URL',
                    hintText: 'https://github.com/org/repo.git',
                  ),
                  validator: _validateUrl,
                ),
                const SizedBox(height: 16),
                Text('Fetch policy', style: theme.textTheme.labelLarge),
                const SizedBox(height: 6),
                DropdownButtonFormField<FetchPolicy>(
                  key: const ValueKey<String>('fetch-policy-field'),
                  value: _fetchPolicy,
                  isExpanded: true,
                  items: const <DropdownMenuItem<FetchPolicy>>[
                    DropdownMenuItem(
                      value: FetchPolicy.allHeads,
                      child: Text('allHeads — fetch every head'),
                    ),
                    DropdownMenuItem(
                      value: FetchPolicy.mappedBranchesOnly,
                      child: Text('mappedBranchesOnly — mapped branches'),
                    ),
                  ],
                  onChanged: (value) => setState(
                    () => _fetchPolicy = value ?? FetchPolicy.allHeads,
                  ),
                ),
                const SizedBox(height: 16),
                Text('Push policy', style: theme.textTheme.labelLarge),
                const SizedBox(height: 6),
                DropdownButtonFormField<PushPolicy>(
                  key: const ValueKey<String>('push-policy-field'),
                  value: _pushPolicy,
                  isExpanded: true,
                  items: const <DropdownMenuItem<PushPolicy>>[
                    DropdownMenuItem(
                      value: PushPolicy.disabled,
                      child: Text('disabled — never push'),
                    ),
                    DropdownMenuItem(
                      value: PushPolicy.currentBranchOnly,
                      child: Text('currentBranchOnly — current branch map'),
                    ),
                    DropdownMenuItem(
                      value: PushPolicy.mappedBranchesOnly,
                      child: Text('mappedBranchesOnly — existing mapped heads'),
                    ),
                    DropdownMenuItem(
                      value: PushPolicy.allMappedBranches,
                      child: Text('allMappedBranches — all mapped branches'),
                    ),
                  ],
                  onChanged: (value) => setState(
                    () => _pushPolicy = value ?? PushPolicy.currentBranchOnly,
                  ),
                ),
                const SizedBox(height: 16),
                Text('Branch mappings', style: theme.textTheme.labelLarge),
                const SizedBox(height: 6),
                if (_mappings.isEmpty)
                  Text(
                    'No mappings yet. Add local → remote pairs below.',
                    style: theme.textTheme.bodySmall,
                  )
                else
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: <Widget>[
                      for (final mapping in _mappings)
                        InputChip(
                          key: ValueKey<String>(
                            'mapping-chip-${mapping.localBranch}-${mapping.remoteBranch}',
                          ),
                          label: Text(
                            '${mapping.localBranch} → ${mapping.remoteBranch}',
                          ),
                          onDeleted: () => setState(() {
                            _mappings = List<BranchMapping>.of(_mappings)
                              ..remove(mapping);
                          }),
                        ),
                    ],
                  ),
                const SizedBox(height: 8),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: TextField(
                        key: const ValueKey<String>('mapping-local-field'),
                        controller: _localBranch,
                        decoration: const InputDecoration(
                          isDense: true,
                          labelText: 'Local branch',
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        key: const ValueKey<String>('mapping-remote-field'),
                        controller: _remoteBranch,
                        decoration: const InputDecoration(
                          isDense: true,
                          labelText: 'Remote branch',
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton(
                      key: const ValueKey<String>('mapping-add-button'),
                      onPressed: _addMapping,
                      child: const Text('Add'),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Text('Groups', style: theme.textTheme.labelLarge),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: <Widget>[
                    for (final group in <String>{
                      ...widget.availableGroups,
                      ..._groups,
                    })
                      FilterChip(
                        key: ValueKey<String>('group-chip-$group'),
                        label: Text(group),
                        selected: _groups.contains(group),
                        onSelected: (value) => _toggleGroup(group, value),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: TextField(
                        key: const ValueKey<String>('group-new-field'),
                        controller: _newGroup,
                        decoration: const InputDecoration(
                          isDense: true,
                          labelText: 'New group',
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton(
                      key: const ValueKey<String>('group-add-button'),
                      onPressed: _addGroup,
                      child: const Text('Add'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
      actions: <Widget>[
        TextButton(
          key: const ValueKey<String>('remote-cancel-button'),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const ValueKey<String>('remote-save-button'),
          onPressed: _save,
          child: const Text('Save remote'),
        ),
      ],
    );
  }
}

/// Reusable list editor for branch mappings, used outside the dialog.
class BranchMappingEditor extends StatefulWidget {
  const BranchMappingEditor({
    super.key,
    required this.mappings,
    required this.onChanged,
  });

  final List<BranchMapping> mappings;
  final ValueChanged<List<BranchMapping>> onChanged;

  @override
  State<BranchMappingEditor> createState() => _BranchMappingEditorState();
}

class _BranchMappingEditorState extends State<BranchMappingEditor> {
  final TextEditingController _local = TextEditingController();
  final TextEditingController _remote = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _local.dispose();
    _remote.dispose();
    super.dispose();
  }

  void _add() {
    final local = _local.text.trim();
    final remote = _remote.text.trim();
    if (local.isEmpty || remote.isEmpty) {
      setState(() => _error = 'Both local and remote branch are required.');
      return;
    }
    if (local.contains(' ') || remote.contains(' ') || local.contains('..')) {
      setState(() => _error = 'Branch names must not contain spaces or "..".');
      return;
    }
    final duplicate = widget.mappings.any((m) => m.localBranch == local);
    if (duplicate) {
      setState(() => _error = 'Local branch "$local" is already mapped.');
      return;
    }
    setState(() {
      _error = null;
      _local.clear();
      _remote.clear();
    });
    widget.onChanged(<BranchMapping>[
      ...widget.mappings,
      BranchMapping(localBranch: local, remoteBranch: remote),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        if (widget.mappings.isEmpty)
          Text('No mappings', style: theme.textTheme.bodySmall)
        else
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              for (final mapping in widget.mappings)
                InputChip(
                  key: ValueKey<String>(
                    'branch-mapping-${mapping.localBranch}-${mapping.remoteBranch}',
                  ),
                  label: Text('${mapping.localBranch} → ${mapping.remoteBranch}'),
                  onDeleted: () => widget.onChanged(
                    widget.mappings
                        .where((m) => m != mapping)
                        .toList(growable: false),
                  ),
                ),
            ],
          ),
        const SizedBox(height: 8),
        Row(
          children: <Widget>[
            Expanded(
              child: TextField(
                key: const ValueKey<String>('branch-mapping-local'),
                controller: _local,
                decoration: const InputDecoration(
                  isDense: true,
                  labelText: 'Local branch',
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                key: const ValueKey<String>('branch-mapping-remote'),
                controller: _remote,
                decoration: const InputDecoration(
                  isDense: true,
                  labelText: 'Remote branch',
                ),
              ),
            ),
            const SizedBox(width: 8),
            OutlinedButton(
              key: const ValueKey<String>('branch-mapping-add'),
              onPressed: _add,
              child: const Text('Add mapping'),
            ),
          ],
        ),
        if (_error != null) ...<Widget>[
          const SizedBox(height: 6),
          Text(
            _error!,
            key: const ValueKey<String>('branch-mapping-error'),
            style: theme.textTheme.bodySmall
                ?.copyWith(color: theme.colorScheme.error),
          ),
        ],
      ],
    );
  }
}
