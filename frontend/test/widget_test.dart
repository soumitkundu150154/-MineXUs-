import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:minexus_frontend/main.dart';
import 'package:minexus_frontend/providers/health_provider.dart';
import 'package:minexus_frontend/providers/theme_provider.dart';
import 'package:minexus_frontend/services/api_service.dart';
import 'package:minexus_frontend/services/theme_storage_service.dart';
import 'package:minexus_frontend/services/websocket_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  Future<MineXusApp> buildTestApp({
    required http.Client client,
    ThemeMode initialThemeMode = ThemeMode.light,
  }) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final themeProvider = ThemeProvider(
      storageService: ThemeStorageService(),
      initialThemeMode: initialThemeMode,
    );
    final apiService = ApiService(
      client: client,
      baseUrl: 'http://localhost:8000',
    );
    final healthProvider = HealthProvider(apiService: apiService);
    final webSocketService = WebSocketService(baseUrl: 'ws://localhost:8000');

    return MineXusApp(
      themeProvider: themeProvider,
      healthProvider: healthProvider,
      webSocketService: webSocketService,
    );
  }

  testWidgets('displays loading, connected health state, and switches themes',
      (WidgetTester tester) async {
    final completer = Completer<http.Response>();
    final client = MockClient((_) => completer.future);
    final app = await buildTestApp(client: client);

    await tester.pumpWidget(app);
    unawaited(app.healthProvider.checkHealth());
    await tester.pump();

    expect(find.text('Checking…'), findsOneWidget);

    completer.complete(
      http.Response(
        jsonEncode(<String, dynamic>{
          'status': 'ok',
          'app': 'MineXus API',
          'version': '0.1.0',
          'environment': 'test',
          'database': 'connected',
          'timestamp': '2026-12-13T01:00:00Z',
        }),
        200,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('MineXus'), findsOneWidget);
    expect(find.text('Connected'), findsOneWidget);
    expect(find.text('connected'), findsOneWidget);
    expect(find.text('Standby'), findsOneWidget);

    // Switch to Dark Theme
    await tester.tap(find.byKey(const Key('theme_option_dark')));
    await tester.pumpAndSettle();
    expect(app.themeProvider.themeMode, ThemeMode.dark);

    // Switch back to Light Theme
    await tester.tap(find.byKey(const Key('theme_option_light')));
    await tester.pumpAndSettle();
    expect(app.themeProvider.themeMode, ThemeMode.light);

    await app.webSocketService.dispose();
  });

  testWidgets('shows error state and retries health check successfully',
      (WidgetTester tester) async {
    var callCount = 0;
    final client = MockClient((_) async {
      callCount++;
      if (callCount == 1) {
        return http.Response('Service unavailable', 503);
      }
      return http.Response(
        jsonEncode(<String, dynamic>{
          'status': 'ok',
          'app': 'MineXus API',
          'version': '0.1.0',
          'environment': 'test',
          'database': 'connected',
          'timestamp': '2026-12-13T01:00:00Z',
        }),
        200,
      );
    });

    final app = await buildTestApp(client: client);
    await tester.pumpWidget(app);
    await app.healthProvider.checkHealth();
    await tester.pumpAndSettle();

    expect(find.text('Offline'), findsOneWidget);
    expect(find.text('Retry Check'), findsOneWidget);

    await tester.ensureVisible(find.byKey(const Key('refresh_health_button')));
    await tester.tap(find.byKey(const Key('refresh_health_button')));
    await tester.pumpAndSettle();

    expect(find.text('Connected'), findsOneWidget);
    expect(callCount, 2);

    await app.webSocketService.dispose();
  });

  testWidgets('renders cleanly on narrow mobile and wide desktop viewports',
      (WidgetTester tester) async {
    final client = MockClient((_) async {
      return http.Response(
        jsonEncode(<String, dynamic>{
          'status': 'ok',
          'app': 'MineXus API',
          'version': '0.1.0',
          'environment': 'test',
          'database': 'connected',
          'timestamp': '2026-12-13T01:00:00Z',
        }),
        200,
      );
    });

    final app = await buildTestApp(client: client);

    // Narrow mobile viewport
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(app);
    await app.healthProvider.checkHealth();
    await tester.pumpAndSettle();
    expect(find.text('Connected'), findsOneWidget);

    // Wide desktop viewport
    tester.view.physicalSize = const Size(1280, 800);
    await tester.pumpAndSettle();
    expect(find.text('Connected'), findsOneWidget);

    await app.webSocketService.dispose();
  });
}
