import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:web_socket_channel/web_socket_channel.dart';

import '../core/config/app_config.dart';
import '../models/ws_connection_state.dart';
import '../models/ws_event.dart';

typedef WebSocketChannelFactory = WebSocketChannel Function(Uri uri);
typedef ReconnectDelayBuilder = Duration Function(int attempt);

/// Centralized authenticated WebSocket client with exponential backoff reconnect.
class WebSocketService {
  WebSocketService({
    String? baseUrl,
    WebSocketChannelFactory? channelFactory,
    ReconnectDelayBuilder? reconnectDelayBuilder,
    this._pingInterval = const Duration(seconds: 25),
    this._maxReconnectAttempts = 8,
  })  : _baseUrl = baseUrl ?? AppConfig.wsBaseUrl,
        _channelFactory = channelFactory ?? WebSocketChannel.connect,
        _reconnectDelayBuilder =
            reconnectDelayBuilder ?? _defaultReconnectDelay;

  final String _baseUrl;
  final WebSocketChannelFactory _channelFactory;
  final ReconnectDelayBuilder _reconnectDelayBuilder;
  final Duration? _pingInterval;
  final int _maxReconnectAttempts;

  final StreamController<WsConnectionState> _stateController =
      StreamController<WsConnectionState>.broadcast();
  final StreamController<WsEvent> _eventController =
      StreamController<WsEvent>.broadcast();

  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _subscription;
  Timer? _reconnectTimer;
  Timer? _pingTimer;

  // Kept strictly in memory for the active session; never persisted.
  String? _authToken;
  String _activePath = '/ws';
  bool _shouldReconnect = false;
  int _reconnectAttempts = 0;
  WsConnectionState _currentState = WsConnectionState.standby;
  bool _isDisposed = false;

  WsConnectionState get currentState => _currentState;
  Stream<WsConnectionState> get stateStream => _stateController.stream;
  Stream<WsEvent> get events => _eventController.stream;
  String get baseUrl => _baseUrl;
  bool get isConnected => _currentState == WsConnectionState.connected;

  static Duration _defaultReconnectDelay(int attempt) {
    final seconds = math.min(30, math.pow(2, attempt).toInt());
    return Duration(seconds: seconds);
  }

  /// Builds the WebSocket endpoint URI from compile-time configuration.
  Uri buildEndpointUri({String path = '/ws'}) {
    final normalizedBase = _baseUrl.endsWith('/')
        ? _baseUrl.substring(0, _baseUrl.length - 1)
        : _baseUrl;
    final normalizedPath = path.startsWith('/') ? path : '/$path';
    return Uri.parse('$normalizedBase$normalizedPath');
  }

  /// Opens `/ws` and sends the first-message `authenticate` handshake.
  Future<void> connectAndAuthenticate(
    String token, {
    String path = '/ws',
  }) async {
    if (_isDisposed) return;

    final cleaned = token.trim();
    if (cleaned.isEmpty) {
      _setState(WsConnectionState.authFailed);
      return;
    }

    _authToken = cleaned;
    _activePath = path;
    _shouldReconnect = true;
    _reconnectAttempts = 0;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;

    await _openConnection(isReconnect: false);
  }

  Future<void> _openConnection({required bool isReconnect}) async {
    if (_isDisposed || _authToken == null) return;

    await _closeActiveChannel();

    _setState(
      isReconnect
          ? WsConnectionState.reconnecting
          : WsConnectionState.connecting,
    );

    final uri = buildEndpointUri(path: _activePath);

    try {
      final channel = _channelFactory(uri);
      _channel = channel;
      await channel.ready;

      if (_isDisposed || _authToken == null) {
        await channel.sink.close();
        return;
      }

      _subscription = channel.stream.listen(
        _handleIncomingRawFrame,
        onError: (Object _) {
          _handleTransportDrop();
        },
        onDone: () {
          _handleTransportDrop();
        },
      );

      _setState(WsConnectionState.authenticating);
      _sendRawJson(<String, dynamic>{
        'type': 'authenticate',
        'payload': <String, dynamic>{'token': _authToken},
      });
    } catch (_) {
      _handleTransportDrop();
    }
  }

  void _handleIncomingRawFrame(dynamic rawEvent) {
    if (_isDisposed || rawEvent is! String) return;
    try {
      final decoded = jsonDecode(rawEvent);
      if (decoded is! Map<String, dynamic>) return;

      final parsed = WsEvent.tryParse(decoded);
      if (parsed == null) return;

      if (parsed is WsAuthenticatedEvent) {
        _reconnectAttempts = 0;
        _setState(WsConnectionState.connected);
        _startPingTimer();
      } else if (parsed is WsAuthFailedEvent) {
        // Never reconnect indefinitely after authentication failure.
        _shouldReconnect = false;
        _authToken = null;
        _reconnectTimer?.cancel();
        _pingTimer?.cancel();
        _setState(WsConnectionState.authFailed);
      }

      if (!_eventController.isClosed) {
        _eventController.add(parsed);
      }
    } catch (_) {
      // Ignore unparseable frames without crashing the socket stream.
    }
  }

  void _handleTransportDrop() {
    _pingTimer?.cancel();
    _pingTimer = null;

    if (_isDisposed) return;

    if (!_shouldReconnect ||
        _authToken == null ||
        _currentState == WsConnectionState.authFailed ||
        _currentState == WsConnectionState.disconnected) {
      return;
    }

    if (_reconnectAttempts >= _maxReconnectAttempts) {
      _shouldReconnect = false;
      _setState(WsConnectionState.error);
      return;
    }

    final delay = _reconnectDelayBuilder(_reconnectAttempts);
    _reconnectAttempts++;
    _setState(WsConnectionState.reconnecting);

    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(delay, () {
      _openConnection(isReconnect: true);
    });
  }

  void _startPingTimer() {
    _pingTimer?.cancel();
    final interval = _pingInterval;
    if (interval == null) return;

    _pingTimer = Timer.periodic(interval, (_) {
      if (_currentState == WsConnectionState.connected) {
        try {
          sendJson(<String, dynamic>{
            'type': 'ping',
            'payload': <String, dynamic>{},
          });
        } catch (_) {
          // Transport drop handler will schedule reconnect.
        }
      }
    });
  }

  /// Sends a `send_message` event over the authenticated WebSocket.
  void sendChatMessage(
    String content, {
    String? clientMessageId,
  }) {
    sendJson(<String, dynamic>{
      'type': 'send_message',
      'payload': <String, dynamic>{
        'content': content,
        'message_type': 'text',
        'client_message_id': ?clientMessageId,
      },
    });
  }

  /// Sends a `delete_message` event over the authenticated WebSocket.
  void deleteChatMessage(String messageId) {
    sendJson(<String, dynamic>{
      'type': 'delete_message',
      'payload': <String, dynamic>{
        'message_id': messageId,
      },
    });
  }

  /// Sends a JSON-encoded payload when authenticated and connected.
  void sendJson(Map<String, dynamic> payload) {
    if (_channel == null || _currentState != WsConnectionState.connected) {
      throw StateError('WebSocket is not connected.');
    }
    _sendRawJson(payload);
  }

  void _sendRawJson(Map<String, dynamic> payload) {
    _channel?.sink.add(jsonEncode(payload));
  }

  Future<void> _closeActiveChannel() async {
    _pingTimer?.cancel();
    _pingTimer = null;

    final subscription = _subscription;
    _subscription = null;
    if (subscription != null) {
      await subscription.cancel();
    }

    final channel = _channel;
    _channel = null;
    if (channel != null) {
      try {
        await channel.sink.close();
      } catch (_) {}
    }
  }

  /// Closes the socket, cancels reconnect timers, and clears in-memory credentials.
  Future<void> disconnect({
    bool clearCredentials = true,
    bool emitState = true,
  }) async {
    _shouldReconnect = false;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;

    if (clearCredentials) {
      _authToken = null;
    }

    await _closeActiveChannel();

    if (emitState && !_isDisposed) {
      _setState(WsConnectionState.disconnected);
    }
  }

  void _setState(WsConnectionState nextState) {
    _currentState = nextState;
    if (!_stateController.isClosed) {
      _stateController.add(nextState);
    }
  }

  Future<void> dispose() async {
    _isDisposed = true;
    await disconnect(clearCredentials: true, emitState: false);
    if (!_stateController.isClosed) {
      unawaited(_stateController.close());
    }
    if (!_eventController.isClosed) {
      unawaited(_eventController.close());
    }
  }
}
