/// Repository manager page: sidebar + single-repository multi-remote view.
library;

import 'package:flutter/material.dart';
import 'package:git_multi_remote_core/git_multi_remote_core.dart';

import '../models/managed_repository.dart';
import '../state/repository_manager_controller.dart';
import '../widgets/cancel_progress_bar.dart';
import '../widgets/remote_operation_toolbar.dart';
import '../widgets/remote_status_matrix.dart';
import '../widgets/repository_sidebar.dart';
import '../widgets/structured_command_log.dart';
import '../widgets/branch_mapping_editor.dart';
import '../widgets/group_editor_dialog.dart';

/// Embeddable multi-remote repository manager.
///
/// The host injects services and navigation callbacks through the constructor.
/// A [RepositoryManagerController] may be supplied so the host can observe or
/// trigger the same state; otherwise the page creates and owns one.
class RepositoryManagerPage extends StatefulWidget {
  const RepositoryManagerPage({
    super.key,
    required this.orchestrator,
    required this.configStore,
    required this.repositories,
    this.controller,
    this.initialRepositoryPath,
    this.onSelectRepository,
    this.onOpenEnvironmentCheck,
    this.onAddRepository,
    this.credentialVault,
    this.emptyStateBuilder,
  });

  final MultiRemoteOrchestrator orchestrator;
  final MultiRemoteConfigStore configStore;
  final List<ManagedRepository> repositories;
  final RepositoryManagerController? controller;
  final String? initialRepositoryPath;

  /// Injected credential vault. When null, credential management is hidden.
  final CredentialVault? credentialVault;

  /// Invoked after the user selects a repository in the sidebar.
  final ValueChanged<ManagedRepository>? onSelectRepository;

  /// Invoked when the user asks to open the environment check page.
  final VoidCallback? onOpenEnvironmentCheck;

  /// Invoked when the user asks to add another local repository.
  final VoidCallback? onAddRepository;

  final WidgetBuilder? emptyStateBuilder;

  @override
  State<RepositoryManagerPage> createState() => _RepositoryManagerPageState();
}

class _RepositoryManagerPageState extends State<RepositoryManagerPage> {
  late RepositoryManagerController _controller;
  bool _ownsController = false;

  @override
  void initState() {
    super.initState();
    _attachController();
  }

  void _attachController() {
    final injected = widget.controller;
    if (injected != null) {
      _controller = injected;
      _ownsController = false;
    } else {
      _controller = RepositoryManagerController(
        orchestrator: widget.orchestrator,
        configStore: widget.configStore,
        repositories: widget.repositories,
        initialRepositoryPath: widget.initialRepositoryPath,
      );
      _ownsController = true;
    }
    _controller.addListener(_onControllerChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _controller.initialize();
    });
  }

  @override
  void didUpdateWidget(covariant RepositoryManagerPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller &&
        oldWidget.controller != null) {
      oldWidget.controller!.removeListener(_onControllerChanged);
      if (_ownsController) {
        oldWidget.controller!.dispose();
      }
      _attachController();
    } else if (oldWidget.repositories != widget.repositories) {
      _controller.updateRepositories(widget.repositories);
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_onControllerChanged);
    if (_ownsController) {
      _controller.dispose();
    }
    super.dispose();
  }

  void _onControllerChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _editRemote(RemoteConfig? remote) async {
    final groups = _controller.groups.map((g) => g.id).toList(growable: false);
    final existing = _controller.remotes
        .map((r) => r.name)
        .toList(growable: false);
    final edited = await RemoteEditorDialog.show(
      context,
      initial: remote,
      availableGroups: groups,
      knownRemotes: existing,
    );
    if (edited == null) return;
    final error = await _controller.saveRemote(
      edited,
      previousName: remote?.name,
    );
    if (!mounted) return;
    if (error != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error)),
      );
    }
  }

  /// Opens the credential editor for [remote] when a vault is injected.
  Future<void> _editCredential(RemoteConfig remote) async {
    final vault = widget.credentialVault;
    final repository = _controller.selectedRepository;
    if (vault == null || repository == null) return;
    final changed = await RemoteCredentialDialog.show(
      context,
      vault: vault,
      repositoryId: repository.path,
      remoteName: remote.name,
      host: credentialHostFromUrl(remote.url),
    );
    if (!mounted || changed != true) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Credential updated for ${remote.name}')),
    );
  }

  /// Creates a group or edits one group's membership.
  Future<void> _editGroup([RemoteGroup? group]) async {
    final remoteNames = _controller.remotes
        .map((remote) => remote.name)
        .toList(growable: false);
    final edited = await GroupEditorDialog.show(
      context,
      initial: group,
      remoteNames: remoteNames,
      onDelete: group == null ? null : _controller.deleteGroup,
    );
    if (!mounted || edited == null) return;
    final error = group == null
        ? await _controller.saveGroup(edited)
        : await _controller.saveGroupMembership(
            edited.id,
            edited.remoteNames,
          );
    if (!mounted) return;
    if (error != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error)),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final controller = _controller;
    final repo = controller.selectedRepository;

    return Scaffold(
      backgroundColor: theme.colorScheme.surface,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            _Header(
              onOpenEnvironmentCheck: widget.onOpenEnvironmentCheck,
              onReload: controller.isBusy ? null : controller.reload,
              onAddRepository: widget.onAddRepository,
            ),
            CancelProgressBar(
              visible: controller.isBusy,
              label: controller.phaseLabel.isEmpty
                  ? controller.phase.name
                  : controller.phaseLabel,
              onCancel: controller.phase == ManagerPhase.fetching ||
                      controller.phase == ManagerPhase.pushing ||
                      controller.phase == ManagerPhase.syncing
                  ? controller.cancelCurrent
                  : null,
            ),
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  RepositorySidebar(
                    repositories: widget.repositories,
                    selectedPath: controller.selectedRepository?.path,
                    onSelected: (entry) async {
                      await controller.selectRepository(entry);
                      widget.onSelectRepository?.call(entry);
                    },
                  ),
                  Expanded(
                    child: repo == null
                        ? (widget.emptyStateBuilder?.call(context) ??
                            _EmptyRepositoryState(
                              onAddRepository: widget.onAddRepository,
                            ))
                        : _RepositoryDetail(
                            controller: controller,
                            onEditRemote: _editRemote,
                            onEditGroup: _editGroup,
                            onEditCredential: widget.credentialVault == null
                                ? null
                                : _editCredential,
                          ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.onOpenEnvironmentCheck,
    required this.onReload,
    required this.onAddRepository,
  });

  final VoidCallback? onOpenEnvironmentCheck;
  final VoidCallback? onReload;
  final VoidCallback? onAddRepository;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLowest,
        border: Border(bottom: BorderSide(color: theme.dividerColor)),
      ),
      child: Row(
        children: <Widget>[
          Icon(Icons.source_outlined, color: theme.colorScheme.primary),
          const SizedBox(width: 10),
          Text('QFLIStudio Git Manager', style: theme.textTheme.titleMedium),
          const Spacer(),
          if (onAddRepository != null)
            TextButton.icon(
              key: const ValueKey<String>('add-repository-button'),
              onPressed: onAddRepository,
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Add repository'),
            ),
          TextButton.icon(
            key: const ValueKey<String>('open-environment-check'),
            onPressed: onOpenEnvironmentCheck,
            icon: const Icon(Icons.fact_check_outlined, size: 18),
            label: const Text('Environment check'),
          ),
          IconButton(
            key: const ValueKey<String>('reload-repository'),
            tooltip: 'Reload configuration',
            onPressed: onReload,
            icon: const Icon(Icons.refresh, size: 18),
          ),
        ],
      ),
    );
  }
}

class _EmptyRepositoryState extends StatelessWidget {
  const _EmptyRepositoryState({this.onAddRepository});

  final VoidCallback? onAddRepository;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(
            Icons.folder_open_outlined,
            size: 48,
            color: theme.colorScheme.outline,
          ),
          const SizedBox(height: 12),
          Text(
            'No repository selected',
            style: theme.textTheme.titleMedium,
          ),
          const SizedBox(height: 6),
          Text(
            'Choose a local repository on the left, or add a new one.',
            style: theme.textTheme.bodySmall,
          ),
          if (onAddRepository != null) ...<Widget>[
            const SizedBox(height: 16),
            FilledButton.icon(
              key: const ValueKey<String>('empty-add-repository'),
              onPressed: onAddRepository,
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Add repository'),
            ),
          ],
        ],
      ),
    );
  }
}

class _RepositoryDetail extends StatelessWidget {
  const _RepositoryDetail({
    required this.controller,
    required this.onEditRemote,
    required this.onEditGroup,
    this.onEditCredential,
  });

  final RepositoryManagerController controller;
  final Future<void> Function(RemoteConfig? remote) onEditRemote;
  final Future<void> Function([RemoteGroup? group]) onEditGroup;
  final Future<void> Function(RemoteConfig remote)? onEditCredential;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final repo = controller.selectedRepository;
    final visible = controller.visibleRemotes;
    final selectedVisible = controller.selectedRemoteNames;
    final group = controller.selectedGroupId;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      repo?.label ?? '',
                      style: theme.textTheme.titleLarge,
                    ),
                    Text(
                      repo?.path ?? '',
                      style: theme.textTheme.bodySmall,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              RemoteGroupSelector(
                groups: controller.groups,
                selectedGroupId: group,
                onSelected: controller.selectGroup,
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                key: const ValueKey<String>('add-group-button'),
                onPressed: () => onEditGroup(),
                icon: const Icon(Icons.group_add_outlined, size: 18),
                label: const Text('New group'),
              ),
              if (group != null)
                IconButton(
                  key: const ValueKey<String>('edit-group-button'),
                  tooltip: 'Edit group',
                  onPressed: () => onEditGroup(controller.config.groupById(group)),
                  icon: const Icon(Icons.edit_outlined, size: 18),
                ),
              const SizedBox(width: 12),
              FilledButton.icon(
                key: const ValueKey<String>('add-remote-button'),
                onPressed: () => onEditRemote(null),
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Add remote'),
              ),
            ],
          ),
        ),
        RemoteOperationToolbar(
          controller: controller,
          selectedCount: visible
              .where((r) => selectedVisible.contains(r.name))
              .length,
          totalCount: visible.length,
          canSyncGroup: group != null,
        ),
        if (controller.warnings.isNotEmpty)
          _WarningsBanner(
            warnings: controller.warnings,
            migrationRemotes: controller.migrationRequiredRemotes,
          ),
        if (controller.lastError != null)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            color: theme.colorScheme.errorContainer,
            child: Row(
              children: <Widget>[
                Icon(
                  Icons.error_outline,
                  size: 16,
                  color: theme.colorScheme.onErrorContainer,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    controller.lastError!,
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: theme.colorScheme.onErrorContainer),
                  ),
                ),
              ],
            ),
          ),
        Expanded(
          child: RemoteStatusMatrix(
            remotes: visible,
            selectedRemoteNames: selectedVisible,
            onSelectionChanged: controller.toggleRemoteSelection,
            statusFor: controller.statusFor,
            resultFor: controller.resultFor,
            onEditRemote: (remote) => onEditRemote(remote),
            onEditCredential: onEditCredential,
          ),
        ),
        StructuredCommandLog(
          entries: controller.logEntries,
          onClear: controller.clearLog,
        ),
      ],
    );
  }
}

class _WarningsBanner extends StatelessWidget {
  const _WarningsBanner({
    required this.warnings,
    required this.migrationRemotes,
  });

  final List<String> warnings;
  final List<String> migrationRemotes;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      color: theme.colorScheme.tertiaryContainer,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(
            Icons.warning_amber_outlined,
            size: 18,
            color: theme.colorScheme.onTertiaryContainer,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                for (final warning in warnings)
                  Text(
                    warning,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onTertiaryContainer,
                    ),
                  ),
                if (migrationRemotes.isNotEmpty)
                  Text(
                    'Migrate credentials out of .git/config: '
                    '${migrationRemotes.join(', ')}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onTertiaryContainer,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
