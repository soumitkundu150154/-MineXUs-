import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:minexus_frontend/core/config/app_config.dart';
import 'package:minexus_frontend/models/health_status.dart';
import 'package:minexus_frontend/models/ws_connection_state.dart';
import 'package:minexus_frontend/providers/health_provider.dart';
import 'package:minexus_frontend/providers/theme_provider.dart';
import 'package:minexus_frontend/services/api_service.dart';
import 'package:minexus_frontend/services/theme_storage_service.dart';
import 'package:minexus_frontend/services/websocket_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('AppConfig', () {
    test('builds clean API and WS URIs and validates environment flags', () {
      expect(
        AppConfig.buildApiUri('/api/health').toString(),
        '${AppConfig.apiBaseUrl}/api/health',
      );
      expect(
        AppConfig.buildWsUri('ws').toString(),
        '${AppConfig.wsBaseUrl}/ws',
      );
      expect(AppConfig.isLocalDevelopment, isTrue);
      expect(AppConfig.isProductionSecure, isFalse);
    });
  });

  group('ApiService & HealthProvider', () {
    test('parses healthy response from /api/health', () async {
      final client = MockClient((request) async {
        expect(request.url.path, '/api/health');
        return http.Response(
          jsonEncode(<String, dynamic>{
            'status': 'ok',
            'app': 'MineXus API',
            'version': '0.1.0',
            'environment': 'test',
            'database': 'connected',
            'timestamp': '2026-12-13T00:00:00Z',
          }),
          200,
        );
      });

      final apiService = ApiService(
        client: client,
        baseUrl: 'http://localhost:8000',
      );
      final provider = HealthProvider(apiService: apiService);

      await provider.checkHealth();

      expect(provider.loadState, HealthLoadState.loaded);
      expect(provider.isConnected, isTrue);
      expect(provider.status?.database, 'connected');
      expect(provider.errorMessage, isNull);
    });

    test('surfaces backend error message when 503 is returned', () async {
      final client = MockClient((_) async {
        return http.Response(
          jsonEncode(<String, dynamic>{
            'error': <String, dynamic>{
              'code': 'database_unavailable',
              'message': 'Database connectivity check failed.',
            },
          }),
          503,
        );
      });

      final apiService = ApiService(
        client: client,
        baseUrl: 'http://localhost:8000',
      );
      final provider = HealthProvider(apiService: apiService);

      await provider.checkHealth();

      expect(provider.loadState, HealthLoadState.error);
      expect(provider.isConnected, isFalse);
      expect(provider.errorMessage, 'Database connectivity check failed.');
    });

    test('HealthStatus round-trips JSON cleanly', () {
      final model = HealthStatus.fromJson(<String, dynamic>{
        'status': 'ok',
        'app': 'MineXus API',
        'version': '0.1.0',
        'environment': 'development',
        'database': 'connected',
        'timestamp': '2026-12-13T01:00:00Z',
      });

      expect(model.isHealthy, isTrue);
      expect(model.toJson()['status'], 'ok');
    });
  });

  group('WebSocketService', () {
    test('initializes in standby and builds endpoint URI', () async {
      final wsService = WebSocketService(baseUrl: 'ws://localhost:8000/');

      expect(wsService.currentState, WsConnectionState.standby);
      expect(
        wsService.buildEndpointUri(path: '/ws/chat').toString(),
        'ws://localhost:8000/ws/chat',
      );

      await wsService.dispose();
    });
  });

  group('ThemeStorageService & ThemeProvider', () {
    test('loads default system theme and persists light/dark changes',
        () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final storage = ThemeStorageService();
      final provider = ThemeProvider(storageService: storage);

      await provider.loadSavedTheme();
      expect(provider.themeMode, ThemeMode.system);

      await provider.setThemeMode(ThemeMode.dark);
      expect(provider.themeMode, ThemeMode.dark);

      final reloadedStorage = ThemeStorageService();
      final reloadedProvider = ThemeProvider(storageService: reloadedStorage);
      await reloadedProvider.loadSavedTheme();
      expect(reloadedProvider.themeMode, ThemeMode.dark);

      await reloadedProvider.setThemeMode(ThemeMode.light);
      expect(await reloadedStorage.loadThemeMode(), ThemeMode.light);
    });
  });
}
