import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:minexus_frontend/main.dart';
import 'package:minexus_frontend/models/ws_connection_state.dart';
import 'package:minexus_frontend/providers/auth_provider.dart';
import 'package:minexus_frontend/providers/chat_provider.dart';
import 'package:minexus_frontend/providers/health_provider.dart';
import 'package:minexus_frontend/providers/theme_provider.dart';
import 'package:minexus_frontend/services/api_service.dart';
import 'package:minexus_frontend/services/theme_storage_service.dart';
import 'package:minexus_frontend/services/websocket_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

class FakeWebSocketSink implements WebSocketSink {
  FakeWebSocketSink(this._onAdd, this._onClose);

  final void Function(dynamic data) _onAdd;
  final Future<void> Function(int? code, String? reason) _onClose;
  final Completer<void> _doneCompleter = Completer<void>();

  @override
  void add(dynamic data) => _onAdd(data);

  @override
  void addError(Object error, [StackTrace? stackTrace]) {}

  @override
  Future<void> addStream(Stream<dynamic> stream) async {
    await for (final item in stream) {
      add(item);
    }
  }

  @override
  Future<void> close([int? closeCode, String? closeReason]) async {
    await _onClose(closeCode, closeReason);
    if (!_doneCompleter.isCompleted) {
      _doneCompleter.complete();
    }
  }

  @override
  Future<void> get done => _doneCompleter.future;
}

class FakeWebSocketChannel implements WebSocketChannel {
  FakeWebSocketChannel({this.readyError}) {
    _sink = FakeWebSocketSink(
      (dynamic data) {
        sentFrames.add(data);
        if (!_sentController.isClosed) {
          _sentController.add(data);
        }
      },
      (int? code, String? reason) async {
        _closeCode = code;
        _closeReason = reason;
        if (!_incomingController.isClosed) {
          unawaited(_incomingController.close());
        }
      },
    );
  }

  final Object? readyError;
  final StreamController<dynamic> _incomingController =
      StreamController<dynamic>.broadcast();
  final StreamController<dynamic> _sentController =
      StreamController<dynamic>.broadcast();
  final List<dynamic> sentFrames = <dynamic>[];
  late final FakeWebSocketSink _sink;
  int? _closeCode;
  String? _closeReason;

  Stream<dynamic> get sentStream => _sentController.stream;

  void pushServerJson(Map<String, dynamic> event) {
    if (!_incomingController.isClosed) {
      _incomingController.add(jsonEncode(event));
    }
  }

  Future<void> simulateDrop() async {
    if (!_incomingController.isClosed) {
      await _incomingController.close();
    }
  }

  @override
  Stream<dynamic> get stream => _incomingController.stream;

  @override
  WebSocketSink get sink => _sink;

  @override
  Future<void> get ready async {
    if (readyError != null) throw readyError!;
  }

  @override
  String? get protocol => null;

  @override
  int? get closeCode => _closeCode;

  @override
  String? get closeReason => _closeReason;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Map<String, dynamic> _participantsResponseJson() {
  return <String, dynamic>{
    'room_id': 'room-1',
    'room_name': 'Alice & Bob',
    'current_participant_id': 'p-1',
    'participants': <Map<String, dynamic>>[
      <String, dynamic>{
        'id': 'p-1',
        'room_id': 'room-1',
        'display_name': 'Alice',
        'created_at': '2026-12-13T00:00:00Z',
        'is_active': true,
      },
      <String, dynamic>{
        'id': 'p-2',
        'room_id': 'room-1',
        'display_name': 'Bob',
        'created_at': '2026-12-13T00:00:01Z',
        'is_active': true,
      },
    ],
  };
}

void main() {
  group('AuthProvider & API authentication', () {
    test('authenticates via REST, keeps token only in memory, and handles 401',
        () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();

      final client = MockClient((request) async {
        expect(request.url.path, '/api/participants');
        if (request.headers['Authorization'] == 'Bearer valid-token') {
          return http.Response(jsonEncode(_participantsResponseJson()), 200);
        }
        return http.Response(
          jsonEncode(<String, dynamic>{
            'error': <String, dynamic>{
              'code': 'invalid_credentials',
              'message': 'Invalid participant credentials.',
            },
          }),
          401,
        );
      });

      final api = ApiService(client: client, baseUrl: 'http://localhost:8001');
      final auth = AuthProvider(apiService: api);

      // Invalid token rejected
      final badOk = await auth.signInWithToken('bad-token');
      expect(badOk, isFalse);
      expect(auth.isAuthenticated, isFalse);
      expect(auth.errorMessage, 'Invalid participant credentials.');

      // Valid token succeeds
      final goodOk = await auth.signInWithToken('valid-token');
      expect(goodOk, isTrue);
      expect(auth.isAuthenticated, isTrue);
      expect(auth.currentParticipant?.displayName, 'Alice');
      expect(auth.partnerParticipant?.displayName, 'Bob');

      // Token must NEVER be persisted in SharedPreferences
      expect(prefs.getKeys(), isEmpty);

      auth.signOut();
      expect(auth.isAuthenticated, isFalse);
      expect(auth.token, isNull);
    });
  });

  group('WebSocketService handshake, failure & backoff reconnection', () {
    test('sends first-message auth (not in URL) and halts on auth failure',
        () async {
      final channels = <FakeWebSocketChannel>[];
      final requestedUris = <Uri>[];

      final wsService = WebSocketService(
        baseUrl: 'ws://localhost:8001',
        pingInterval: null,
        reconnectDelayBuilder: (_) => const Duration(milliseconds: 10),
        channelFactory: (uri) {
          requestedUris.add(uri);
          final ch = FakeWebSocketChannel();
          channels.add(ch);
          return ch;
        },
      );

      await wsService.connectAndAuthenticate('secret-token-1');

      expect(requestedUris.single.toString(), 'ws://localhost:8001/ws');
      expect(requestedUris.single.queryParameters, isEmpty);
      expect(channels.single.sentFrames.length, 1);
      final firstFrame =
          jsonDecode(channels.single.sentFrames.single as String)
              as Map<String, dynamic>;
      expect(firstFrame['type'], 'authenticate');
      expect((firstFrame['payload'] as Map<String, dynamic>)['token'],
          'secret-token-1');

      // Server rejects authentication -> must stop and NOT reconnect
      channels.single.pushServerJson(<String, dynamic>{
        'type': 'authentication_failed',
        'payload': <String, dynamic>{
          'code': 'invalid_credentials',
          'message': 'Invalid credentials',
        },
      });
      await channels.single.simulateDrop();
      await Future<void>.delayed(const Duration(milliseconds: 40));

      expect(wsService.currentState, WsConnectionState.authFailed);
      expect(channels.length, 1);

      await wsService.dispose();
    });

    test('reconnects with backoff after transport drop and re-authenticates',
        () async {
      final channels = <FakeWebSocketChannel>[];

      final wsService = WebSocketService(
        baseUrl: 'ws://localhost:8001',
        pingInterval: null,
        reconnectDelayBuilder: (_) => const Duration(milliseconds: 15),
        channelFactory: (_) {
          final ch = FakeWebSocketChannel();
          channels.add(ch);
          return ch;
        },
      );

      await wsService.connectAndAuthenticate('secret-token-1');
      expect(channels.length, 1);

      channels[0].pushServerJson(<String, dynamic>{
        'type': 'authenticated',
        'payload': <String, dynamic>{
          'participant': _participantsResponseJson()['participants'][0],
          'room': <String, dynamic>{'id': 'room-1', 'name': 'Alice & Bob'},
          'participants': _participantsResponseJson()['participants'],
          'online_participant_ids': <String>['p-1'],
        },
      });
      await Future<void>.delayed(Duration.zero);
      expect(wsService.currentState, WsConnectionState.connected);

      // Simulate unexpected drop -> triggers reconnect
      await channels[0].simulateDrop();
      expect(wsService.currentState, WsConnectionState.reconnecting);

      await Future<void>.delayed(const Duration(milliseconds: 40));
      expect(channels.length, 2);

      final secondAuth =
          jsonDecode(channels[1].sentFrames.single as String)
              as Map<String, dynamic>;
      expect(secondAuth['type'], 'authenticate');

      await wsService.dispose();
    });
  });

  group('ChatProvider & ChatScreen real-time sync, dedup & deletion', () {
    testWidgets(
        'renders history, sends/deduplicates messages, updates deletion & presence, preserves themes',
        (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final channels = <FakeWebSocketChannel>[];
      var historyFetchCount = 0;

      final client = MockClient((request) async {
        if (request.url.path == '/api/health') {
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
        }
        if (request.url.path == '/api/participants') {
          return http.Response(jsonEncode(_participantsResponseJson()), 200);
        }
        if (request.url.path == '/api/messages') {
          historyFetchCount++;
          return http.Response(
            jsonEncode(<String, dynamic>{
              'items': <Map<String, dynamic>>[
                <String, dynamic>{
                  'id': 'msg-1',
                  'room_id': 'room-1',
                  'sender_id': 'p-2',
                  'content': 'Existing hello from Bob',
                  'message_type': 'text',
                  'created_at': '2026-12-13T01:00:00Z',
                  'updated_at': null,
                  'is_deleted': false,
                },
              ],
              'limit': 50,
              'has_more': false,
              'next_cursor': null,
            }),
            200,
          );
        }
        return http.Response('{}', 404);
      });

      final themeProvider = ThemeProvider(storageService: ThemeStorageService());
      final apiService = ApiService(
        client: client,
        baseUrl: 'http://localhost:8001',
      );
      final healthProvider = HealthProvider(apiService: apiService);
      final wsService = WebSocketService(
        baseUrl: 'ws://localhost:8001',
        pingInterval: null,
        reconnectDelayBuilder: (_) => const Duration(milliseconds: 10),
        channelFactory: (_) {
          final ch = FakeWebSocketChannel();
          channels.add(ch);
          return ch;
        },
      );
      final authProvider = AuthProvider(apiService: apiService);
      final chatProvider = ChatProvider(
        apiService: apiService,
        webSocketService: wsService,
        authProvider: authProvider,
      );
      await healthProvider.checkHealth();

      await tester.pumpWidget(
        MineXusApp(
          themeProvider: themeProvider,
          healthProvider: healthProvider,
          webSocketService: wsService,
          authProvider: authProvider,
          chatProvider: chatProvider,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      // Enter access token and sign in
      await tester.enterText(
        find.byKey(const Key('access_token_field')),
        'alice-secret',
      );
      await tester.ensureVisible(find.byKey(const Key('enter_room_button')));
      await tester.tap(find.byKey(const Key('enter_room_button')));
      for (var i = 0; i < 10 && channels.isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 10));
      }
      await tester.pump();
      await tester.pump();

      // Now on ChatScreen with initial REST history loaded
      expect(historyFetchCount, 1);
      expect(find.text('Existing hello from Bob'), findsOneWidget);
      expect(find.text('Bob: Offline'), findsOneWidget);
      expect(wsService.currentState, WsConnectionState.authenticating);

      // Complete WebSocket authentication (stops spinner)
      channels.single.pushServerJson(<String, dynamic>{
        'type': 'authenticated',
        'payload': <String, dynamic>{
          'participant': _participantsResponseJson()['participants'][0],
          'room': <String, dynamic>{'id': 'room-1', 'name': 'Alice & Bob'},
          'participants': _participantsResponseJson()['participants'],
          'online_participant_ids': <String>['p-1'],
        },
      });
      await tester.pump();
      await tester.pump();
      expect(find.text('Connected'), findsOneWidget);

      // Partner comes online
      channels.single.pushServerJson(<String, dynamic>{
        'type': 'presence_update',
        'payload': <String, dynamic>{
          'room_id': 'room-1',
          'participant_id': 'p-2',
          'is_online': true,
          'online_participant_ids': <String>['p-1', 'p-2'],
        },
      });
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('Bob: Online'), findsOneWidget);

      // Outgoing message -> shows Sending... until ack replaces pending item
      await tester.enterText(
        find.byKey(const Key('message_input_field')),
        'Hey Bob!',
      );
      await tester.tap(find.byKey(const Key('send_message_button')));
      await tester.pump();
      expect(find.text('Hey Bob!'), findsOneWidget);
      expect(find.text('Sending…'), findsOneWidget);

      final sendFrame = jsonDecode(channels.single.sentFrames.last as String)
          as Map<String, dynamic>;
      expect(sendFrame['type'], 'send_message');
      final clientMsgId =
          (sendFrame['payload'] as Map<String, dynamic>)['client_message_id']
              as String;

      final persistedMsg = <String, dynamic>{
        'id': 'msg-2',
        'room_id': 'room-1',
        'sender_id': 'p-1',
        'content': 'Hey Bob!',
        'message_type': 'text',
        'created_at': '2026-12-13T01:01:00Z',
        'updated_at': null,
        'is_deleted': false,
      };

      // Server ack + duplicate broadcast with same id must render ONLY ONCE
      channels.single.pushServerJson(<String, dynamic>{
        'type': 'new_message',
        'payload': <String, dynamic>{
          'message': persistedMsg,
          'client_message_id': clientMsgId,
        },
      });
      channels.single.pushServerJson(<String, dynamic>{
        'type': 'new_message',
        'payload': <String, dynamic>{'message': persistedMsg},
      });
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      expect(find.text('Hey Bob!'), findsOneWidget);
      expect(find.text('Sending…'), findsNothing);

      // Incoming message from Bob
      channels.single.pushServerJson(<String, dynamic>{
        'type': 'new_message',
        'payload': <String, dynamic>{
          'message': <String, dynamic>{
            'id': 'msg-3',
            'room_id': 'room-1',
            'sender_id': 'p-2',
            'content': 'Live reply from Bob',
            'message_type': 'text',
            'created_at': '2026-12-13T01:02:00Z',
            'updated_at': null,
            'is_deleted': false,
          },
        },
      });
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('Live reply from Bob'), findsOneWidget);

      // Tap delete on own message -> sends delete_message & handles message_deleted
      await tester.tap(find.byKey(const Key('delete_message_msg-2')));
      await tester.pump();
      final delFrame = jsonDecode(channels.single.sentFrames.last as String)
          as Map<String, dynamic>;
      expect(delFrame['type'], 'delete_message');
      expect((delFrame['payload'] as Map<String, dynamic>)['message_id'],
          'msg-2');

      channels.single.pushServerJson(<String, dynamic>{
        'type': 'message_deleted',
        'payload': <String, dynamic>{
          'message': <String, dynamic>{
            'id': 'msg-2',
            'room_id': 'room-1',
            'sender_id': 'p-1',
            'content': null,
            'message_type': 'text',
            'created_at': '2026-12-13T01:01:00Z',
            'updated_at': '2026-12-13T01:03:00Z',
            'is_deleted': true,
          },
        },
      });
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('Hey Bob!'), findsNothing);
      expect(find.text('This message was deleted'), findsOneWidget);

      // Theme switching inside ChatScreen works
      await tester.tap(find.byKey(const Key('theme_option_dark')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(themeProvider.themeMode, ThemeMode.dark);

      // Disconnect clears session and returns to LandingScreen
      await tester.tap(find.byKey(const Key('disconnect_button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(authProvider.isAuthenticated, isFalse);
      expect(find.byKey(const Key('enter_room_button')), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(() async {
        await chatProvider.stopSession();
        await wsService.dispose();
      });
    }, timeout: const Timeout(Duration(seconds: 10)));

    test('falls back to REST when reconnecting and marks failed sends honestly',
        () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      var failSend = true;

      final client = MockClient((request) async {
        if (request.url.path == '/api/participants') {
          return http.Response(jsonEncode(_participantsResponseJson()), 200);
        }
        if (request.url.path == '/api/messages' && request.method == 'GET') {
          return http.Response(
            jsonEncode(<String, dynamic>{
              'items': <Map<String, dynamic>>[],
              'limit': 50,
              'has_more': false,
              'next_cursor': null,
            }),
            200,
          );
        }
        if (request.url.path == '/api/messages' && request.method == 'POST') {
          if (failSend) {
            return http.Response('{"detail":"offline"}', 503);
          }
          return http.Response(
            jsonEncode(<String, dynamic>{
              'id': 'rest-msg-1',
              'room_id': 'room-1',
              'sender_id': 'p-1',
              'content': 'Recovered send',
              'message_type': 'text',
              'created_at': '2026-12-13T01:05:00Z',
              'updated_at': null,
              'is_deleted': false,
            }),
            201,
          );
        }
        return http.Response('{}', 404);
      });

      final api = ApiService(client: client, baseUrl: 'http://localhost:8001');
      final ws = WebSocketService(
        baseUrl: 'ws://localhost:8001',
        pingInterval: null,
        maxReconnectAttempts: 1,
        reconnectDelayBuilder: (_) => const Duration(milliseconds: 5),
        channelFactory: (_) => FakeWebSocketChannel(readyError: Exception('down')),
      );
      final auth = AuthProvider(apiService: api);
      await auth.signInWithToken('alice-secret');
      final chat = ChatProvider(
        apiService: api,
        webSocketService: ws,
        authProvider: auth,
      );
      await chat.startSession();

      // Attempt send while offline -> must mark hasFailed (never delivered)
      final ok1 = await chat.sendMessage('Recovered send');
      expect(ok1, isFalse);
      expect(chat.messages.single.hasFailed, isTrue);
      expect(chat.messages.single.isPending, isFalse);

      // Retry succeeds via REST
      failSend = false;
      await chat.retryFailedMessage(chat.messages.single);
      expect(chat.messages.single.hasFailed, isFalse);
      expect(chat.messages.single.id, 'rest-msg-1');

      await chat.stopSession();
      await ws.dispose();
    });
  });
}
