/// Progress and cancellation strip shared by every long-running operation.
library;

import 'package:flutter/material.dart';

/// Shows a phase label, an optional determinate progress bar, and a cancel
/// button. Renders nothing when [visible] is false.
class CancelProgressBar extends StatelessWidget {
  const CancelProgressBar({
    super.key,
    required this.visible,
    required this.label,
    this.fraction,
    this.onCancel,
    this.cancelLabel = 'Cancel',
  });

  final bool visible;
  final String label;

  /// 0..1 when the total work is known; null shows an indeterminate bar.
  final double? fraction;

  final VoidCallback? onCancel;
  final String cancelLabel;

  @override
  Widget build(BuildContext context) {
    if (!visible) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final value = fraction;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        border: Border(
          bottom: BorderSide(color: theme.dividerColor),
        ),
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(label, style: theme.textTheme.bodySmall),
                const SizedBox(height: 6),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    minHeight: 6,
                    value: value == null ? null : value.clamp(0.0, 1.0),
                  ),
                ),
              ],
            ),
          ),
          if (onCancel != null) ...<Widget>[
            const SizedBox(width: 16),
            OutlinedButton.icon(
              key: const ValueKey<String>('cancel-progress-button'),
              onPressed: onCancel,
              icon: const Icon(Icons.stop_circle_outlined, size: 18),
              label: Text(cancelLabel),
            ),
          ],
        ],
      ),
    );
  }
}
