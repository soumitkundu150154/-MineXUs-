import 'package:flutter/material.dart';

import '../core/theme/app_theme.dart';

enum StatusTone {
  neutral,
  success,
  warning,
  error,
}

/// Compact pill badge communicating connection or readiness state.
class StatusBadge extends StatelessWidget {
  const StatusBadge({
    super.key,
    required this.label,
    required this.tone,
    this.icon,
    this.isSpinning = false,
  });

  final String label;
  final StatusTone tone;
  final IconData? icon;
  final bool isSpinning;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final colorScheme = Theme.of(context).colorScheme;

    final (Color bg, Color fg) = switch (tone) {
      StatusTone.success => (
          palette.statusSuccessContainer,
          palette.statusSuccess,
        ),
      StatusTone.warning => (
          palette.statusWarningContainer,
          palette.statusWarning,
        ),
      StatusTone.error => (
          palette.statusErrorContainer,
          palette.statusError,
        ),
      StatusTone.neutral => (
          colorScheme.surfaceContainerHighest,
          palette.textMuted,
        ),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (isSpinning)
            SizedBox(
              width: 12,
              height: 12,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: fg,
              ),
            )
          else if (icon != null)
            Icon(icon, size: 14, color: fg)
          else
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(color: fg, shape: BoxShape.circle),
            ),
          const SizedBox(width: 7),
          Flexible(
            child: Text(
              label,
              overflow: TextOverflow.ellipsis,
              maxLines: 1,
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: fg,
                    fontWeight: FontWeight.w600,
                  ),
            ),
          ),
        ],
      ),
    );
  }
}
