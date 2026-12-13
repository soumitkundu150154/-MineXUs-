import 'package:flutter/material.dart';

import '../core/theme/app_theme.dart';
import '../providers/theme_provider.dart';

/// Persistent Light / Dark / System theme switcher using Flutter's [ThemeMode].
class ThemeSwitcher extends StatelessWidget {
  const ThemeSwitcher({
    super.key,
    required this.themeProvider,
    this.compact = false,
  });

  final ThemeProvider themeProvider;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final colorScheme = Theme.of(context).colorScheme;

    return ListenableBuilder(
      listenable: themeProvider,
      builder: (context, _) {
        final current = themeProvider.themeMode;

        return Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: palette.surfaceElevated,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: palette.borderSubtle),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _ThemeOptionButton(
                key: const Key('theme_option_light'),
                icon: Icons.light_mode_rounded,
                label: 'Light',
                tooltip: 'Light theme',
                selected: current == ThemeMode.light,
                compact: compact,
                selectedColor: colorScheme.primaryContainer,
                selectedForeground: colorScheme.onPrimaryContainer,
                unselectedForeground: palette.textMuted,
                onTap: () => themeProvider.setThemeMode(ThemeMode.light),
              ),
              const SizedBox(width: 2),
              _ThemeOptionButton(
                key: const Key('theme_option_dark'),
                icon: Icons.dark_mode_rounded,
                label: 'Dark',
                tooltip: 'Dark theme',
                selected: current == ThemeMode.dark,
                compact: compact,
                selectedColor: colorScheme.primaryContainer,
                selectedForeground: colorScheme.onPrimaryContainer,
                unselectedForeground: palette.textMuted,
                onTap: () => themeProvider.setThemeMode(ThemeMode.dark),
              ),
              const SizedBox(width: 2),
              _ThemeOptionButton(
                key: const Key('theme_option_system'),
                icon: Icons.brightness_auto_rounded,
                label: 'Auto',
                tooltip: 'Follow system theme',
                selected: current == ThemeMode.system,
                compact: compact,
                selectedColor: colorScheme.primaryContainer,
                selectedForeground: colorScheme.onPrimaryContainer,
                unselectedForeground: palette.textMuted,
                onTap: () => themeProvider.setThemeMode(ThemeMode.system),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _ThemeOptionButton extends StatelessWidget {
  const _ThemeOptionButton({
    super.key,
    required this.icon,
    required this.label,
    required this.tooltip,
    required this.selected,
    required this.compact,
    required this.selectedColor,
    required this.selectedForeground,
    required this.unselectedForeground,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final String tooltip;
  final bool selected;
  final bool compact;
  final Color selectedColor;
  final Color selectedForeground;
  final Color unselectedForeground;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final foreground = selected ? selectedForeground : unselectedForeground;

    return Tooltip(
      message: tooltip,
      child: Material(
        color: selected ? selectedColor : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(10),
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: compact ? 10 : 12,
              vertical: 8,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 16, color: foreground),
                if (!compact) ...[
                  const SizedBox(width: 6),
                  Text(
                    label,
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                          color: foreground,
                          fontWeight:
                              selected ? FontWeight.w600 : FontWeight.w500,
                        ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
