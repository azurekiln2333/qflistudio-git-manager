/// Multi-repository sidebar.
library;

import 'package:flutter/material.dart';

import '../models/managed_repository.dart';

/// Searchable list of managed local repositories.
///
/// The widget keeps only view state (the search query) and reports selection
/// through [onSelected]. The embedding host owns the repository list.
class RepositorySidebar extends StatefulWidget {
  const RepositorySidebar({
    super.key,
    required this.repositories,
    required this.selectedPath,
    required this.onSelected,
    this.width = 268,
    this.emptyHint = 'Add a local repository to begin.',
  });

  final List<ManagedRepository> repositories;
  final String? selectedPath;
  final ValueChanged<ManagedRepository> onSelected;
  final double width;
  final String emptyHint;

  @override
  State<RepositorySidebar> createState() => _RepositorySidebarState();
}

class _RepositorySidebarState extends State<RepositorySidebar> {
  final TextEditingController _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  List<ManagedRepository> get _filtered {
    final query = _search.text.trim().toLowerCase();
    if (query.isEmpty) return widget.repositories;
    return widget.repositories
        .where((repo) =>
            repo.label.toLowerCase().contains(query) ||
            repo.path.toLowerCase().contains(query))
        .toList(growable: false);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final selectedKey = widget.selectedPath == null
        ? null
        : repositorySelectionKey(widget.selectedPath!);
    final entries = _filtered;

    return Container(
      width: widget.width,
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        border: Border(right: BorderSide(color: theme.dividerColor)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Text(
              'Repositories',
              style: theme.textTheme.titleSmall
                  ?.copyWith(fontWeight: FontWeight.w600),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: TextField(
              key: const ValueKey<String>('repository-search-field'),
              controller: _search,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                isDense: true,
                prefixIcon: Icon(Icons.search, size: 18),
                hintText: 'Filter repositories',
                border: OutlineInputBorder(),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: entries.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        widget.repositories.isEmpty
                            ? widget.emptyHint
                            : 'No repository matches the filter.',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    itemCount: entries.length,
                    itemBuilder: (context, index) {
                      final repo = entries[index];
                      final selected = repo.key == selectedKey;
                      return ListTile(
                        key: ValueKey<String>('repository-tile-${repo.key}'),
                        dense: true,
                        selected: selected,
                        selectedTileColor:
                            theme.colorScheme.primary.withValues(alpha: 0.12),
                        leading: Icon(
                          Icons.folder_outlined,
                          size: 20,
                          color: selected
                              ? theme.colorScheme.primary
                              : theme.colorScheme.onSurfaceVariant,
                        ),
                        title: Text(
                          repo.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          repo.path,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall,
                        ),
                        onTap: () => widget.onSelected(repo),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
