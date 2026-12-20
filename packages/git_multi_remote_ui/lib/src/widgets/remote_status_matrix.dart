/// Ahead/behind and per-remote result matrix.
library;

import 'package:flutter/material.dart';
import 'package:git_multi_remote_core/git_multi_remote_core.dart';

/// One row of the multi-remote status matrix.
///
/// Each row shows the remote name, its selection checkbox, the ahead/behind
/// counts of every configured branch mapping, and the outcome of the most
/// recent operation on that remote.
class RemoteStatusMatrix extends StatelessWidget {
  const RemoteStatusMatrix({
    super.key,
    required this.remotes,
    required this.selectedRemoteNames,
    required this.onSelectionChanged,
    this.statusFor,
    this.resultFor,
    this.onEditRemote,
    this.onEditCredential,
    this.emptyHint = 'No remotes configured for this repository.',
  });

  final List<RemoteConfig> remotes;
  final Set<String> selectedRemoteNames;
  final void Function(String remoteName, bool selected) onSelectionChanged;
  final RemoteStatus? Function(String remoteName)? statusFor;
  final RemoteOperationResult? Function(String remoteName)? resultFor;
  final void Function(RemoteConfig remote)? onEditRemote;

  /// Shown as a key affordance when a credential vault is injected.
  final void Function(RemoteConfig remote)? onEditCredential;
  final String emptyHint;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (remotes.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(32),
        child: Center(
          child: Text(
            emptyHint,
            style: theme.textTheme.bodyMedium,
            textAlign: TextAlign.center,
          ),
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.symmetric(vertical: 4),
      itemCount: remotes.length,
      itemBuilder: (context, index) {
        final remote = remotes[index];
        final status = statusFor?.call(remote.name);
        final result = resultFor?.call(remote.name);
        return _RemoteRow(
          key: ValueKey<String>('remote-row-${remote.name}'),
          remote: remote,
          selected: selectedRemoteNames.contains(remote.name),
          status: status,
          result: result,
          onSelectionChanged: onSelectionChanged,
          onEditRemote: onEditRemote,
          onEditCredential: onEditCredential,
        );      },
    );
  }
}

class _RemoteRow extends StatelessWidget {
  const _RemoteRow({
    super.key,
    required this.remote,
    required this.selected,
    required this.status,
    required this.result,
    required this.onSelectionChanged,
    required this.onEditRemote,
    this.onEditCredential,
  });

  final RemoteConfig remote;
  final bool selected;
  final RemoteStatus? status;
  final RemoteOperationResult? result;
  final void Function(String remoteName, bool selected) onSelectionChanged;
  final void Function(RemoteConfig remote)? onEditRemote;
  final void Function(RemoteConfig remote)? onEditCredential;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 12, 16, 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Checkbox(
              key: ValueKey<String>('remote-checkbox-${remote.name}'),
              value: selected,
              onChanged: (value) =>
                  onSelectionChanged(remote.name, value ?? false),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              remote.name,
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              remote.url,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                      if (onEditCredential != null)
                        IconButton(
                          key: ValueKey<String>(
                            'remote-credential-${remote.name}',
                          ),
                          tooltip: 'Manage credentials',
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(Icons.key_outlined, size: 18),
                          onPressed: () => onEditCredential!(remote),
                        ),
                      if (onEditRemote != null)
                        IconButton(
                          key: ValueKey<String>('remote-edit-${remote.name}'),
                          tooltip: 'Edit remote',
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(Icons.edit_outlined, size: 18),
                          onPressed: () => onEditRemote!(remote),
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: <Widget>[
                      _PolicyChip(label: 'fetch:${remote.fetchPolicy.name}'),
                      _PolicyChip(label: 'push:${remote.pushPolicy.name}'),
                      for (final group in remote.groups)
                        _PolicyChip(label: 'group:$group'),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (remote.branchMappings.isEmpty)
                    Text(
                      'No branch mappings yet.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    )
                  else
                    ...remote.branchMappings.map(
                      (mapping) => _MappingRow(
                        key: ValueKey<String>(
                          'ahead-behind-${remote.name}-${mapping.localBranch}',
                        ),
                        remoteName: remote.name,
                        mapping: mapping,
                        aheadBehind: _find(status, mapping.localBranch),
                      ),
                    ),
                  if (result != null) ...<Widget>[
                    const SizedBox(height: 8),
                    _ResultLine(result: result!),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  static BranchAheadBehind? _find(RemoteStatus? status, String localBranch) {
    if (status == null) return null;
    for (final entry in status.branches) {
      if (entry.localBranch == localBranch) return entry;
    }
    return null;
  }
}

class _MappingRow extends StatelessWidget {
  const _MappingRow({
    super.key,
    required this.remoteName,
    required this.mapping,
    required this.aheadBehind,
  });

  final String remoteName;
  final BranchMapping mapping;
  final BranchAheadBehind? aheadBehind;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final entry = aheadBehind;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: <Widget>[
          Icon(Icons.call_split, size: 14, color: theme.colorScheme.outline),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              '${mapping.localBranch} → ${mapping.remoteBranch}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall,
            ),
          ),
          const SizedBox(width: 12),
          if (entry == null)
            Text(
              'not computed',
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.outline),
            )
          else if (!entry.localHasBranch || !entry.remoteHasBranch)
            Text(
              !entry.localHasBranch ? 'local missing' : 'remote missing',
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.error),
            )
          else ...<Widget>[
            _CountBadge(
              key: ValueKey<String>(
                'ahead-badge-$remoteName-${mapping.localBranch}-${mapping.remoteBranch}',
              ),
              icon: Icons.arrow_upward,
              value: entry.ahead,
              tooltip: 'Commits ahead of ${mapping.remoteBranch}',
            ),
            const SizedBox(width: 6),
            _CountBadge(
              key: ValueKey<String>(
                'behind-badge-$remoteName-${mapping.localBranch}-${mapping.remoteBranch}',
              ),
              icon: Icons.arrow_downward,
              value: entry.behind,
              tooltip: 'Commits behind ${mapping.remoteBranch}',
            ),
          ],
        ],
      ),
    );
  }
}

class _CountBadge extends StatelessWidget {
  const _CountBadge({
    super.key,
    required this.icon,
    required this.value,
    required this.tooltip,
  });

  final IconData icon;
  final int value;
  final String tooltip;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final active = value > 0;
    return Tooltip(
      message: tooltip,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: active
              ? theme.colorScheme.primaryContainer
              : theme.colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(icon, size: 12, color: theme.colorScheme.onSurfaceVariant),
            const SizedBox(width: 3),
            Text(
              '$value',
              style: theme.textTheme.labelSmall?.copyWith(
                fontWeight: active ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PolicyChip extends StatelessWidget {
  const _PolicyChip({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(label, style: theme.textTheme.labelSmall),
    );
  }
}

class _ResultLine extends StatelessWidget {
  const _ResultLine({required this.result});

  final RemoteOperationResult result;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final (IconData icon, Color color, String label) = switch (result.status) {
      RemoteOperationStatus.success => (
          Icons.check_circle_outline,
          theme.colorScheme.primary,
          'succeeded'
        ),
      RemoteOperationStatus.failed => (
          Icons.error_outline,
          theme.colorScheme.error,
          'failed'
        ),
      RemoteOperationStatus.cancelled => (
          Icons.cancel_outlined,
          theme.colorScheme.outline,
          'cancelled'
        ),
      RemoteOperationStatus.skipped => (
          Icons.remove_circle_outline,
          theme.colorScheme.outline,
          'skipped'
        ),
    };
    final seconds = (result.elapsed.inMilliseconds / 1000).toStringAsFixed(1);
    final detail = result.errorMessage;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Icon(icon, size: 16, color: color),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            detail == null || detail.isEmpty
                ? '${result.operation.name} $label in ${seconds}s'
                : '${result.operation.name} $label in ${seconds}s — $detail',
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(color: color),
          ),
        ),
      ],
    );
  }
}
