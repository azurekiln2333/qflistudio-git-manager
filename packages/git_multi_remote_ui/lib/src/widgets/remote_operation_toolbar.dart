/// Operation toolbar: selection, batch fetch/push, and group sync.
library;

import 'package:flutter/material.dart';
import 'package:git_multi_remote_core/git_multi_remote_core.dart';

import '../state/repository_manager_controller.dart';

/// Row of controls driving fetch/push for the selected remotes, all remotes,
/// and the selected remote group.
class RemoteOperationToolbar extends StatelessWidget {
  const RemoteOperationToolbar({
    super.key,
    required this.controller,
    this.selectedCount,
    this.totalCount,
    this.canSyncGroup = false,
  });

  final RepositoryManagerController controller;

  /// Remotes selected by the user; defaults to the controller's selection.
  final int? selectedCount;
  final int? totalCount;

  /// Whether a group is selected so group sync is available.
  final bool canSyncGroup;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final busy = controller.isBusy;
    final selected = selectedCount ?? controller.selectedRemoteNames.length;
    final total = totalCount ?? controller.visibleRemotes.length;
    final enabled = !busy && total > 0;

    return Material(
      color: theme.colorScheme.surfaceContainerLowest,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: theme.dividerColor)),
        ),
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: <Widget>[
            Text(
              '$selected of $total selected',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(width: 4),
            TextButton(
              key: const ValueKey<String>('select-all-remotes'),
              onPressed: busy ? null : controller.selectAllVisibleRemotes,
              child: const Text('Select all'),
            ),
            TextButton(
              key: const ValueKey<String>('clear-remote-selection'),
              onPressed: busy ? null : controller.clearRemoteSelection,
              child: const Text('Clear'),
            ),
            const VerticalDivider(width: 16),
            FilledButton.tonalIcon(
              key: const ValueKey<String>('fetch-selected'),
              onPressed:
                  enabled && selected > 0 ? controller.fetchSelected : null,
              icon: const Icon(Icons.download_outlined, size: 18),
              label: const Text('Fetch selected'),
            ),
            FilledButton.tonalIcon(
              key: const ValueKey<String>('push-selected'),
              onPressed:
                  enabled && selected > 0 ? controller.pushSelected : null,
              icon: const Icon(Icons.upload_outlined, size: 18),
              label: const Text('Push selected'),
            ),
            FilledButton.icon(
              key: const ValueKey<String>('fetch-all'),
              onPressed: enabled ? controller.fetchAll : null,
              icon: const Icon(Icons.cloud_download_outlined, size: 18),
              label: const Text('Fetch all'),
            ),
            FilledButton.icon(
              key: const ValueKey<String>('push-all'),
              onPressed: enabled ? controller.pushAll : null,
              icon: const Icon(Icons.cloud_upload_outlined, size: 18),
              label: const Text('Push all'),
            ),
            OutlinedButton.icon(
              key: const ValueKey<String>('sync-group'),
              onPressed: enabled && canSyncGroup
                  ? controller.syncSelectedGroup
                  : null,
              icon: const Icon(Icons.sync, size: 18),
              label: const Text('Sync group'),
            ),
            IconButton(
              key: const ValueKey<String>('refresh-status'),
              tooltip: 'Recompute ahead/behind',
              onPressed: busy ? null : controller.refreshStatus,
              icon: const Icon(Icons.refresh, size: 18),
            ),
          ],
        ),
      ),
    );
  }
}

/// Compact selector for the active remote group filter.
class RemoteGroupSelector extends StatelessWidget {
  const RemoteGroupSelector({
    super.key,
    required this.groups,
    required this.selectedGroupId,
    required this.onSelected,
  });

  final List<RemoteGroup> groups;
  final String? selectedGroupId;
  final ValueChanged<String?> onSelected;

  @override
  Widget build(BuildContext context) {
    return DropdownButtonHideUnderline(
      child: DropdownButton<String?>(
        key: const ValueKey<String>('remote-group-selector'),
        value: selectedGroupId,
        isDense: true,
        hint: const Text('No group filter'),
        items: <DropdownMenuItem<String?>>[
          const DropdownMenuItem<String?>(
            value: null,
            child: Text('No group filter'),
          ),
          for (final group in groups)
            DropdownMenuItem<String?>(
              value: group.id,
              child: Text(group.label ?? group.id),
            ),
        ],
        onChanged: onSelected,
      ),
    );
  }
}
