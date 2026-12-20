/// Remote group manager: create groups, choose members, delete a group.
library;

import 'package:flutter/material.dart';
import 'package:git_multi_remote_core/git_multi_remote_core.dart';

/// Dialog for creating a group or editing an existing group's membership.
///
/// Returns the chosen group when the user saves, or null on cancel. Deleting
/// is reported separately through [onDelete] so the host can confirm.
class GroupEditorDialog extends StatefulWidget {
  const GroupEditorDialog({
    super.key,
    this.initial,
    required this.remoteNames,
    this.onDelete,
  });

  final RemoteGroup? initial;

  /// Every remote that can be a member of the group.
  final List<String> remoteNames;

  /// When supplied, an existing group shows a delete affordance.
  final Future<String?> Function(String groupId)? onDelete;

  static Future<RemoteGroup?> show(
    BuildContext context, {
    RemoteGroup? initial,
    required List<String> remoteNames,
    Future<String?> Function(String groupId)? onDelete,
  }) {
    return showDialog<RemoteGroup>(
      context: context,
      barrierDismissible: false,
      builder: (context) => GroupEditorDialog(
        initial: initial,
        remoteNames: remoteNames,
        onDelete: onDelete,
      ),
    );
  }

  @override
  State<GroupEditorDialog> createState() => _GroupEditorDialogState();
}

class _GroupEditorDialogState extends State<GroupEditorDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _id;
  late final TextEditingController _label;
  late Set<String> _members;
  String? _error;
  bool _deleting = false;

  bool get _isEditing =>
      widget.initial != null && widget.initial!.id.isNotEmpty;

  @override
  void initState() {
    super.initState();
    final initial = widget.initial;
    _id = TextEditingController(text: initial?.id ?? '');
    _label = TextEditingController(text: initial?.label ?? '');
    _members = <String>{...?initial?.remoteNames};
  }

  @override
  void dispose() {
    _id.dispose();
    _label.dispose();
    super.dispose();
  }

  void _toggle(String name, bool selected) {
    setState(() {
      if (selected) {
        _members = <String>{..._members, name};
      } else {
        _members = <String>{..._members}..remove(name);
      }
    });
  }

  void _save() {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final id = _id.text.trim();
    final label = _label.text.trim();
    Navigator.of(context).pop(
      RemoteGroup(
        id: id,
        label: label.isEmpty ? null : label,
        remoteNames: _members.toList(growable: false),
      ),
    );
  }

  Future<void> _delete() async {
    final initial = widget.initial;
    if (initial == null) return;
    setState(() {
      _deleting = true;
      _error = null;
    });
    final error = await widget.onDelete!(initial.id);
    if (!mounted) return;
    if (error != null) {
      setState(() {
        _deleting = false;
        _error = error;
      });
      return;
    }
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final canDelete = _isEditing && widget.onDelete != null;
    return AlertDialog(
      key: const ValueKey<String>('group-editor-dialog'),
      title: Text(_isEditing ? 'Edit group' : 'New group'),
      content: SizedBox(
        width: 460,
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                TextFormField(
                  key: const ValueKey<String>('group-id-field'),
                  controller: _id,
                  enabled: !_isEditing,
                  decoration: const InputDecoration(
                    labelText: 'Group id',
                    hintText: 'backup, release, mirror',
                  ),
                  validator: (value) {
                    final id = value?.trim() ?? '';
                    if (id.isEmpty) return 'Group id is required.';
                    if (RegExp(r'\s').hasMatch(id)) {
                      return 'Group id must not contain spaces.';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 12),
                TextFormField(
                  key: const ValueKey<String>('group-label-field'),
                  controller: _label,
                  decoration: const InputDecoration(
                    labelText: 'Display label (optional)',
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 16),
                Text('Members', style: theme.textTheme.labelLarge),
                const SizedBox(height: 6),
                if (widget.remoteNames.isEmpty)
                  Text(
                    'Add a remote first, then choose group members here.',
                    style: theme.textTheme.bodySmall,
                  )
                else
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: <Widget>[
                      for (final name in widget.remoteNames)
                        FilterChip(
                          key: ValueKey<String>('group-member-chip-$name'),
                          label: Text(name),
                          selected: _members.contains(name),
                          onSelected: (value) => _toggle(name, value),
                        ),
                    ],
                  ),
                if (_error != null) ...<Widget>[
                  const SizedBox(height: 10),
                  Text(
                    _error!,
                    key: const ValueKey<String>('group-editor-error'),
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: theme.colorScheme.error),
                  ),
                ],
                if (canDelete) ...<Widget>[
                  const SizedBox(height: 16),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: OutlinedButton.icon(
                      key: const ValueKey<String>('group-delete-button'),
                      onPressed: _deleting ? null : _delete,
                      icon: const Icon(Icons.delete_outline, size: 18),
                      label: const Text('Delete group'),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
      actions: <Widget>[
        TextButton(
          key: const ValueKey<String>('group-cancel-button'),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const ValueKey<String>('group-save-button'),
          onPressed: _deleting ? null : _save,
          child: const Text('Save group'),
        ),
      ],
    );
  }
}
