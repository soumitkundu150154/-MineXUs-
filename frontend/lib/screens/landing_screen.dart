import 'package:flutter/material.dart';

import '../core/config/app_config.dart';
import '../core/theme/app_theme.dart';
import '../models/ws_connection_state.dart';
import '../providers/auth_provider.dart';
import '../providers/health_provider.dart';
import '../providers/theme_provider.dart';
import '../services/websocket_service.dart';
import '../widgets/brand_mark.dart';
import '../widgets/status_badge.dart';
import '../widgets/theme_switcher.dart';

/// Responsive entry screen featuring MineXus branding, private token access,
/// and live backend health diagnostics.
class LandingScreen extends StatelessWidget {
  const LandingScreen({
    super.key,
    required this.themeProvider,
    required this.healthProvider,
    required this.webSocketService,
    this.authProvider,
    this.onAuthenticated,
  });

  final ThemeProvider themeProvider;
  final HealthProvider healthProvider;
  final WebSocketService webSocketService;
  final AuthProvider? authProvider;
  final VoidCallback? onAuthenticated;

  static const double _wideBreakpoint = 840;
  static const double _compactHeaderBreakpoint = 520;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final isWide = constraints.maxWidth >= _wideBreakpoint;
            final isCompactHeader =
                constraints.maxWidth < _compactHeaderBreakpoint;

            return SingleChildScrollView(
              padding: EdgeInsets.symmetric(
                horizontal: isWide ? 36 : 20,
                vertical: isWide ? 28 : 18,
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1060),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _TopBar(
                        themeProvider: themeProvider,
                        compact: isCompactHeader,
                      ),
                      SizedBox(height: isWide ? 44 : 28),
                      if (isWide)
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              flex: 11,
                              child: _HeroSection(isWide: isWide),
                            ),
                            const SizedBox(width: 28),
                            Expanded(
                              flex: 9,
                              child: _RightColumn(
                                authProvider: authProvider,
                                onAuthenticated: onAuthenticated,
                                healthProvider: healthProvider,
                                webSocketService: webSocketService,
                              ),
                            ),
                          ],
                        )
                      else ...[
                        _HeroSection(isWide: isWide),
                        const SizedBox(height: 24),
                        _RightColumn(
                          authProvider: authProvider,
                          onAuthenticated: onAuthenticated,
                          healthProvider: healthProvider,
                          webSocketService: webSocketService,
                        ),
                      ],
                      const SizedBox(height: 36),
                      const _FooterNote(),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.themeProvider,
    required this.compact,
  });

  final ThemeProvider themeProvider;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Flexible(child: BrandMark(compact: compact)),
        const SizedBox(width: 12),
        ThemeSwitcher(
          themeProvider: themeProvider,
          compact: compact,
        ),
      ],
    );
  }
}

class _HeroSection extends StatelessWidget {
  const _HeroSection({required this.isWide});

  final bool isWide;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final colorScheme = Theme.of(context).colorScheme;
    final palette = context.palette;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: palette.accentSoft,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            'Private 1-on-1 Messaging',
            style: textTheme.labelMedium?.copyWith(
              color: colorScheme.onPrimaryContainer,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        const SizedBox(height: 18),
        Text(
          AppConfig.appTagline,
          style: isWide
              ? textTheme.displaySmall
              : textTheme.headlineMedium?.copyWith(fontSize: 28),
        ),
        const SizedBox(height: 14),
        Text(
          'MineXus is built exclusively for two participants—no public feeds, '
          'no group noise, just an intimate real-time sanctuary.',
          style: textTheme.bodyLarge?.copyWith(color: palette.textMuted),
        ),
        const SizedBox(height: 24),
        const _TwoParticipantPreviewCard(),
      ],
    );
  }
}

class _TwoParticipantPreviewCard extends StatelessWidget {
  const _TwoParticipantPreviewCard();

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(22),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: double.infinity,
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                runSpacing: 10,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const _ParticipantAvatar(
                        initials: 'M',
                        isPrimary: true,
                      ),
                      const SizedBox(width: 8),
                      Icon(
                        Icons.sync_alt_rounded,
                        size: 16,
                        color: palette.textMuted,
                      ),
                      const SizedBox(width: 8),
                      const _ParticipantAvatar(
                        initials: 'U',
                        isPrimary: false,
                      ),
                    ],
                  ),
                  const StatusBadge(
                    label: '2-Seat Room',
                    tone: StatusTone.neutral,
                    icon: Icons.lock_outline_rounded,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            Text(
              'Real-time private conversation',
              style: textTheme.titleMedium,
            ),
            const SizedBox(height: 6),
            Text(
              'Enter your participant access token to connect over authenticated '
              'WebSockets, sync persistent message history, and see live presence.',
              style: textTheme.bodyMedium,
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _FeatureChip(
                  icon: Icons.palette_outlined,
                  label: 'Warm & Dark Themes',
                  color: colorScheme.primary,
                ),
                _FeatureChip(
                  icon: Icons.bolt_rounded,
                  label: 'Real-Time WebSockets',
                  color: colorScheme.secondary,
                ),
                _FeatureChip(
                  icon: Icons.verified_user_outlined,
                  label: 'Session-Only Memory Auth',
                  color: colorScheme.tertiary,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ParticipantAvatar extends StatelessWidget {
  const _ParticipantAvatar({
    required this.initials,
    required this.isPrimary,
  });

  final String initials;
  final bool isPrimary;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final bg = isPrimary
        ? colorScheme.primaryContainer
        : colorScheme.secondaryContainer;
    final fg = isPrimary
        ? colorScheme.onPrimaryContainer
        : colorScheme.onSecondaryContainer;

    return CircleAvatar(
      radius: 17,
      backgroundColor: bg,
      child: Text(
        initials,
        style: Theme.of(context).textTheme.labelLarge?.copyWith(color: fg),
      ),
    );
  }
}

class _FeatureChip extends StatelessWidget {
  const _FeatureChip({
    required this.icon,
    required this.label,
    required this.color,
  });

  final IconData icon;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: palette.borderSubtle),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              label,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelMedium,
            ),
          ),
        ],
      ),
    );
  }
}

class _RightColumn extends StatelessWidget {
  const _RightColumn({
    required this.authProvider,
    required this.onAuthenticated,
    required this.healthProvider,
    required this.webSocketService,
  });

  final AuthProvider? authProvider;
  final VoidCallback? onAuthenticated;
  final HealthProvider healthProvider;
  final WebSocketService webSocketService;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (authProvider != null) ...[
          _PrivateAccessCard(
            authProvider: authProvider!,
            onAuthenticated: onAuthenticated,
          ),
          const SizedBox(height: 16),
        ],
        _BackendHealthCard(healthProvider: healthProvider),
        const SizedBox(height: 16),
        _WebSocketReadinessCard(webSocketService: webSocketService),
      ],
    );
  }
}

class _PrivateAccessCard extends StatefulWidget {
  const _PrivateAccessCard({
    required this.authProvider,
    this.onAuthenticated,
  });

  final AuthProvider authProvider;
  final VoidCallback? onAuthenticated;

  @override
  State<_PrivateAccessCard> createState() => _PrivateAccessCardState();
}

class _PrivateAccessCardState extends State<_PrivateAccessCard> {
  final TextEditingController _tokenController = TextEditingController();
  bool _obscureToken = true;

  @override
  void dispose() {
    _tokenController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final ok = await widget.authProvider.signInWithToken(_tokenController.text);
    if (ok && mounted) {
      _tokenController.clear();
      widget.onAuthenticated?.call();
    }
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final palette = context.palette;

    return ListenableBuilder(
      listenable: widget.authProvider,
      builder: (context, _) {
        final isLoading = widget.authProvider.isAuthenticating;
        final error = widget.authProvider.errorMessage;

        return Card(
          child: Padding(
            padding: const EdgeInsets.all(22),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Private Room Access',
                        style: textTheme.titleMedium,
                      ),
                    ),
                    const StatusBadge(
                      label: 'Token Auth',
                      tone: StatusTone.neutral,
                      icon: Icons.key_rounded,
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  'Your token stays only in memory for this session and is '
                  'verified directly by the backend.',
                  style: textTheme.bodyMedium,
                ),
                const SizedBox(height: 16),
                TextField(
                  key: const Key('access_token_field'),
                  controller: _tokenController,
                  obscureText: _obscureToken,
                  enabled: !isLoading,
                  autocorrect: false,
                  enableSuggestions: false,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _submit(),
                  onChanged: (_) => widget.authProvider.clearError(),
                  decoration: InputDecoration(
                    labelText: 'Participant Access Token',
                    hintText: 'Paste your secret token',
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                    suffixIcon: IconButton(
                      tooltip: _obscureToken ? 'Show token' : 'Hide token',
                      onPressed: () =>
                          setState(() => _obscureToken = !_obscureToken),
                      icon: Icon(
                        _obscureToken
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                      ),
                    ),
                  ),
                ),
                if (error != null) ...[
                  const SizedBox(height: 12),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: palette.statusErrorContainer,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      error,
                      style: textTheme.bodyMedium?.copyWith(
                        color: palette.statusError,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    key: const Key('enter_room_button'),
                    onPressed: isLoading ? null : _submit,
                    icon: isLoading
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.login_rounded, size: 18),
                    label: Text(
                      isLoading ? 'Verifying…' : 'Enter Private Room',
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _BackendHealthCard extends StatelessWidget {
  const _BackendHealthCard({required this.healthProvider});

  final HealthProvider healthProvider;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: healthProvider,
      builder: (context, _) {
        final state = healthProvider.loadState;
        final status = healthProvider.status;
        final textTheme = Theme.of(context).textTheme;
        final palette = context.palette;

        final badge = switch (state) {
          HealthLoadState.initial || HealthLoadState.loading =>
            const StatusBadge(
              label: 'Checking…',
              tone: StatusTone.warning,
              isSpinning: true,
            ),
          HealthLoadState.loaded when status?.isHealthy ?? false =>
            const StatusBadge(
              label: 'Connected',
              tone: StatusTone.success,
              icon: Icons.check_circle_outline_rounded,
            ),
          HealthLoadState.loaded => const StatusBadge(
              label: 'Degraded',
              tone: StatusTone.warning,
              icon: Icons.warning_amber_rounded,
            ),
          HealthLoadState.error => const StatusBadge(
              label: 'Offline',
              tone: StatusTone.error,
              icon: Icons.error_outline_rounded,
            ),
        };

        return Card(
          child: Padding(
            padding: const EdgeInsets.all(22),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Backend Health',
                        style: textTheme.titleMedium,
                      ),
                    ),
                    const SizedBox(width: 8),
                    badge,
                  ],
                ),
                const SizedBox(height: 14),
                if (state == HealthLoadState.loading ||
                    state == HealthLoadState.initial)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Row(
                      children: [
                        const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2.2),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            'Verifying FastAPI and SQLite connectivity…',
                            style: textTheme.bodyMedium,
                          ),
                        ),
                      ],
                    ),
                  )
                else if (state == HealthLoadState.error)
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: palette.statusErrorContainer,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          healthProvider.errorMessage ??
                              'Could not connect to backend.',
                          style: textTheme.bodyMedium?.copyWith(
                            color: palette.statusError,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Endpoint: ${AppConfig.buildApiUri('/api/health')}',
                          style: textTheme.labelMedium?.copyWith(
                            color: palette.statusError,
                          ),
                        ),
                      ],
                    ),
                  )
                else if (status != null)
                  Column(
                    children: [
                      _MetricRow(label: 'Service', value: status.app),
                      const SizedBox(height: 8),
                      _MetricRow(label: 'Database', value: status.database),
                      const SizedBox(height: 8),
                      _MetricRow(
                        label: 'Environment',
                        value: '${status.environment} · v${status.version}',
                      ),
                      const SizedBox(height: 8),
                      _MetricRow(
                        label: 'API Base',
                        value: AppConfig.apiBaseUrl,
                      ),
                    ],
                  ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        key: const Key('refresh_health_button'),
                        onPressed: healthProvider.isLoading
                            ? null
                            : healthProvider.checkHealth,
                        icon: Icon(
                          state == HealthLoadState.error
                              ? Icons.refresh_rounded
                              : Icons.sync_rounded,
                          size: 18,
                        ),
                        label: Text(
                          state == HealthLoadState.error
                              ? 'Retry Check'
                              : 'Re-check Health',
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _WebSocketReadinessCard extends StatelessWidget {
  const _WebSocketReadinessCard({required this.webSocketService});

  final WebSocketService webSocketService;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return StreamBuilder<WsConnectionState>(
      stream: webSocketService.stateStream,
      initialData: webSocketService.currentState,
      builder: (context, snapshot) {
        final wsState = snapshot.data ?? WsConnectionState.standby;
        final (String label, StatusTone tone) = switch (wsState) {
          WsConnectionState.standby => ('Standby', StatusTone.neutral),
          WsConnectionState.connecting ||
          WsConnectionState.authenticating =>
            ('Connecting', StatusTone.warning),
          WsConnectionState.connected => ('Connected', StatusTone.success),
          WsConnectionState.reconnecting => ('Reconnecting', StatusTone.warning),
          WsConnectionState.disconnected => ('Disconnected', StatusTone.neutral),
          WsConnectionState.authFailed => ('Auth Failed', StatusTone.error),
          WsConnectionState.error => ('Error', StatusTone.error),
        };

        return Card(
          child: Padding(
            padding: const EdgeInsets.all(22),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Real-Time Channel',
                        style: textTheme.titleMedium,
                      ),
                    ),
                    const SizedBox(width: 8),
                    StatusBadge(label: label, tone: tone),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  'Authenticated WebSocket engine ready for two-participant '
                  'real-time messaging.',
                  style: textTheme.bodyMedium,
                ),
                const SizedBox(height: 12),
                _MetricRow(
                  label: 'WS Target',
                  value: webSocketService.buildEndpointUri().toString(),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _MetricRow extends StatelessWidget {
  const _MetricRow({
    required this.label,
    required this.value,
  });

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final palette = context.palette;

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label, style: textTheme.bodyMedium),
        const SizedBox(width: 12),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.right,
            overflow: TextOverflow.ellipsis,
            style: textTheme.bodyLarge?.copyWith(
              fontSize: 14,
              fontWeight: FontWeight.w500,
              color: Theme.of(context).colorScheme.onSurface,
              decorationColor: palette.borderSubtle,
            ),
          ),
        ),
      ],
    );
  }
}

class _FooterNote extends StatelessWidget {
  const _FooterNote();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Text(
        'MineXus · Private Two-Participant Messaging · Switch themes anytime in the header',
        textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.labelMedium,
      ),
    );
  }
}
