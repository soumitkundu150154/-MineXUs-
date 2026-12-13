import 'dart:async';

import 'package:flutter/material.dart';

import 'core/config/app_config.dart';
import 'core/theme/app_theme.dart';
import 'providers/auth_provider.dart';
import 'providers/chat_provider.dart';
import 'providers/health_provider.dart';
import 'providers/theme_provider.dart';
import 'screens/chat_screen.dart';
import 'screens/landing_screen.dart';
import 'services/api_service.dart';
import 'services/theme_storage_service.dart';
import 'services/websocket_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final themeStorageService = ThemeStorageService();
  final themeProvider = ThemeProvider(storageService: themeStorageService);
  await themeProvider.loadSavedTheme();

  final apiService = ApiService();
  final healthProvider = HealthProvider(apiService: apiService);
  final webSocketService = WebSocketService();
  final authProvider = AuthProvider(apiService: apiService);
  final chatProvider = ChatProvider(
    apiService: apiService,
    webSocketService: webSocketService,
    authProvider: authProvider,
  );

  // Trigger initial backend health check without blocking first frame.
  healthProvider.checkHealth();

  runApp(
    MineXusApp(
      themeProvider: themeProvider,
      healthProvider: healthProvider,
      webSocketService: webSocketService,
      authProvider: authProvider,
      chatProvider: chatProvider,
    ),
  );
}

/// Root Material 3 application widget for MineXus.
class MineXusApp extends StatelessWidget {
  const MineXusApp({
    super.key,
    required this.themeProvider,
    required this.healthProvider,
    required this.webSocketService,
    this.authProvider,
    this.chatProvider,
  });

  final ThemeProvider themeProvider;
  final HealthProvider healthProvider;
  final WebSocketService webSocketService;
  final AuthProvider? authProvider;
  final ChatProvider? chatProvider;

  @override
  Widget build(BuildContext context) {
    final listenables = <Listenable>[
      themeProvider,
      ?authProvider,
    ];

    return ListenableBuilder(
      listenable: Listenable.merge(listenables),
      builder: (context, _) {
        final isAuthenticated = authProvider?.isAuthenticated ?? false;

        return MaterialApp(
          title: AppConfig.appName,
          debugShowCheckedModeBanner: false,
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: themeProvider.themeMode,
          home: isAuthenticated && authProvider != null && chatProvider != null
              ? ChatScreen(
                  themeProvider: themeProvider,
                  authProvider: authProvider!,
                  chatProvider: chatProvider!,
                  onDisconnect: () {
                    unawaited(chatProvider!.stopSession());
                    authProvider!.signOut();
                  },
                )
              : LandingScreen(
                  themeProvider: themeProvider,
                  healthProvider: healthProvider,
                  webSocketService: webSocketService,
                  authProvider: authProvider,
                  onAuthenticated: chatProvider != null
                      ? () => unawaited(chatProvider!.startSession())
                      : null,
                ),
        );
      },
    );
  }
}
