import 'package:flutter/material.dart';

import '../core/config/app_config.dart';
import '../core/theme/app_theme.dart';

/// Tasteful brand mark representing two participants in a private space.
class BrandMark extends StatelessWidget {
  const BrandMark({
    super.key,
    this.compact = false,
  });

  final bool compact;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final palette = context.palette;
    final textTheme = Theme.of(context).textTheme;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: compact ? 36 : 42,
          height: compact ? 36 : 42,
          decoration: BoxDecoration(
            color: palette.accentSoft,
            borderRadius: BorderRadius.circular(13),
            border: Border.all(color: palette.borderSubtle),
          ),
          child: Center(
            child: Icon(
              Icons.favorite_rounded,
              size: compact ? 18 : 21,
              color: colorScheme.primary,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              AppConfig.appName,
              style: textTheme.titleLarge?.copyWith(
                fontSize: compact ? 18 : 20,
                letterSpacing: -0.3,
              ),
            ),
            if (!compact)
              Text(
                AppConfig.milestoneLabel,
                style: textTheme.labelMedium,
              ),
          ],
        ),
      ],
    );
  }
}
