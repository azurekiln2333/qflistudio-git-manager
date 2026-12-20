/// Structured, redacted command log.
library;

import 'package:flutter/material.dart';

import '../models/command_log_entry.dart';

/// Read-only log list. Text is already redacted by the controller, so it can
/// be rendered verbatim.
class StructuredCommandLog extends StatefulWidget {
  const StructuredCommandLog({
    super.key,
    required this.entries,
    this.height = 220,
    this.emptyHint = 'No commands yet.',
    this.onClear,
  });

  final List<CommandLogEntry> entries;
  final double height;
  final String emptyHint;
  final VoidCallback? onClear;

  @override
  State<StructuredCommandLog> createState() => _StructuredCommandLogState();
}

class _StructuredCommandLogState extends State<StructuredCommandLog> {
  final ScrollController _scroll = ScrollController();
  bool _follow = true;

  @override
  void didUpdateWidget(covariant StructuredCommandLog oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.entries.length != oldWidget.entries.length && _follow) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (!_scroll.hasClients) return;
        _scroll.jumpTo(_scroll.position.maxScrollExtent);
      });
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      height: widget.height,
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLowest,
        border: Border(top: BorderSide(color: theme.dividerColor)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 8, 0),
            child: Row(
              children: <Widget>[
                Icon(Icons.terminal, size: 16, color: theme.colorScheme.outline),
                const SizedBox(width: 8),
                Text('Command log', style: theme.textTheme.titleSmall),
                const SizedBox(width: 12),
                Text(
                  '${widget.entries.length} entries',
                  style: theme.textTheme.bodySmall,
                ),
                const Spacer(),
                Row(
                  children: <Widget>[
                    Checkbox(
                      key: const ValueKey<String>('log-follow-toggle'),
                      value: _follow,
                      onChanged: (value) =>
                          setState(() => _follow = value ?? true),
                      visualDensity: VisualDensity.compact,
                    ),
                    Text('Follow', style: theme.textTheme.bodySmall),
                  ],
                ),
                IconButton(
                  key: const ValueKey<String>('log-clear'),
                  tooltip: 'Clear log view',
                  visualDensity: VisualDensity.compact,
                  onPressed: widget.onClear,
                  icon: const Icon(Icons.delete_sweep_outlined, size: 18),
                ),
              ],
            ),
          ),
          Expanded(
            child: widget.entries.isEmpty
                ? Center(
                    child: Text(
                      widget.emptyHint,
                      style: theme.textTheme.bodySmall,
                    ),
                  )
                : ListView.builder(
                    key: const ValueKey<String>('command-log-list'),
                    controller: _scroll,
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
                    itemCount: widget.entries.length,
                    itemBuilder: (context, index) {
                      final entry = widget.entries[index];
                      return _LogLine(
                        key: ValueKey<String>('log-entry-$index'),
                        entry: entry,
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _LogLine extends StatelessWidget {
  const _LogLine({super.key, required this.entry});

  final CommandLogEntry entry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = switch (entry.level) {
      CommandLogLevel.success => theme.colorScheme.primary,
      CommandLogLevel.warning => theme.colorScheme.tertiary,
      CommandLogLevel.error => theme.colorScheme.error,
      CommandLogLevel.info => theme.colorScheme.onSurface,
    };
    final prefix = <String>[
      entry.clockLabel,
      if (entry.remoteName != null) entry.remoteName!,
      if (entry.operation != null) entry.operation!.name,
    ].join('  ');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            prefix,
            style: theme.textTheme.bodySmall?.copyWith(
              fontFamily: 'monospace',
              color: theme.colorScheme.outline,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: SelectableText(
              entry.message,
              style: theme.textTheme.bodySmall?.copyWith(
                fontFamily: 'monospace',
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
