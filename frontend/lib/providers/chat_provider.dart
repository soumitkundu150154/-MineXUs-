import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/chat_message.dart';
import '../models/ws_connection_state.dart';
import '../models/ws_event.dart';
import '../services/api_service.dart';
import '../services/websocket_service.dart';
import 'auth_provider.dart';

/// Coordinates REST history, WebSocket real-time events, deduplication, and presence.
class ChatProvider extends ChangeNotifier {
  ChatProvider({
    required this._apiService,
    required this._webSocketService,
    required this._authProvider,
  });

  static const int maxMessageLength = 4000;

  final ApiService _apiService;
  final WebSocketService _webSocketService;
  final AuthProvider _authProvider;

  final List<ChatMessage> _messages = <ChatMessage>[];
  final Set<String> _onlineParticipantIds = <String>{};

  StreamSubscription<WsConnectionState>? _wsStateSub;
  StreamSubscription<WsEvent>? _wsEventSub;

  bool _isLoadingHistory = false;
  bool _isLoadingOlder = false;
  bool _hasMore = false;
  String? _nextCursor;
  String? _errorMessage;
  WsConnectionState _connectionState = WsConnectionState.standby;
  bool _hasConnectedOnce = false;
  bool _isSessionActive = false;
  int _localSequence = 0;
  bool _isDisposed = false;

  List<ChatMessage> get messages => List<ChatMessage>.unmodifiable(_messages);
  Set<String> get onlineParticipantIds =>
      Set<String>.unmodifiable(_onlineParticipantIds);
  bool get isLoadingHistory => _isLoadingHistory;
  bool get isLoadingOlder => _isLoadingOlder;
  bool get hasMore => _hasMore;
  String? get errorMessage => _errorMessage;
  WsConnectionState get connectionState => _connectionState;

  bool isParticipantOnline(String? participantId) {
    if (participantId == null) return false;
    return _onlineParticipantIds.contains(participantId);
  }

  /// Starts REST history loading and authenticated WebSocket streaming.
  Future<void> startSession() async {
    final token = _authProvider.token;
    if (token == null || _isDisposed) return;

    await stopSession(disconnectSocket: true, notify: false);

    _isSessionActive = true;
    _hasConnectedOnce = false;
    _errorMessage = null;
    _connectionState = _webSocketService.currentState;

    _wsStateSub = _webSocketService.stateStream.listen(_handleWsStateChange);
    _wsEventSub = _webSocketService.events.listen(_handleWsEvent);

    // Connect WebSocket in parallel with initial REST history load.
    unawaited(_webSocketService.connectAndAuthenticate(token));
    await _loadInitialHistory(token);
  }

  Future<void> _loadInitialHistory(String token) async {
    if (_isDisposed || !_isSessionActive) return;

    _isLoadingHistory = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final page = await _apiService.fetchMessages(token);
      if (_isDisposed || !_isSessionActive) return;

      _hasMore = page.hasMore;
      _nextCursor = page.nextCursor;
      _mergeRestMessages(page.items, replaceSnapshot: true);
    } on ApiException catch (exc) {
      if (_isDisposed || !_isSessionActive) return;
      if (exc.isUnauthorized || exc.isForbidden) {
        await _handleInvalidSession(exc.message);
        return;
      }
      _errorMessage = exc.message;
    } catch (_) {
      if (_isDisposed || !_isSessionActive) return;
      _errorMessage = 'Failed to load conversation history.';
    } finally {
      if (!_isDisposed && _isSessionActive) {
        _isLoadingHistory = false;
        notifyListeners();
      }
    }
  }

  /// Fetches older messages before the current earliest message cursor.
  Future<void> loadOlderMessages() async {
    final token = _authProvider.token;
    if (token == null ||
        !_isSessionActive ||
        !_hasMore ||
        _isLoadingOlder ||
        _nextCursor == null ||
        _isDisposed) {
      return;
    }

    _isLoadingOlder = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final page = await _apiService.fetchMessages(
        token,
        before: _nextCursor,
      );
      if (_isDisposed || !_isSessionActive) return;

      _hasMore = page.hasMore;
      _nextCursor = page.nextCursor;
      _mergeRestMessages(page.items, replaceSnapshot: false);
    } on ApiException catch (exc) {
      if (_isDisposed || !_isSessionActive) return;
      if (exc.isUnauthorized || exc.isForbidden) {
        await _handleInvalidSession(exc.message);
        return;
      }
      _errorMessage = exc.message;
    } catch (_) {
      if (_isDisposed || !_isSessionActive) return;
      _errorMessage = 'Failed to load older messages.';
    } finally {
      if (!_isDisposed && _isSessionActive) {
        _isLoadingOlder = false;
        notifyListeners();
      }
    }
  }

  /// Sends a message via WebSocket when connected, or REST while reconnecting.
  Future<bool> sendMessage(String rawContent) async {
    final token = _authProvider.token;
    final sender = _authProvider.currentParticipant;
    if (token == null || sender == null || !_isSessionActive || _isDisposed) {
      return false;
    }

    if (rawContent.trim().isEmpty) {
      _errorMessage = 'Message cannot be empty.';
      notifyListeners();
      return false;
    }
    if (rawContent.length > maxMessageLength) {
      _errorMessage = 'Message cannot exceed $maxMessageLength characters.';
      notifyListeners();
      return false;
    }

    _errorMessage = null;
    final clientMsgId =
        'pending-${DateTime.now().microsecondsSinceEpoch}-${_localSequence++}';
    final pendingMessage = ChatMessage(
      id: clientMsgId,
      roomId: sender.roomId,
      senderId: sender.id,
      content: rawContent,
      messageType: 'text',
      createdAt: DateTime.now(),
      clientMessageId: clientMsgId,
      isPending: true,
    );

    _messages.add(pendingMessage);
    notifyListeners();

    if (_webSocketService.isConnected) {
      try {
        _webSocketService.sendChatMessage(
          rawContent,
          clientMessageId: clientMsgId,
        );
        return true;
      } catch (_) {
        // Fall through to REST fallback if socket dropped mid-call.
      }
    }

    // Fallback to REST when WebSocket is reconnecting/disconnected.
    try {
      final saved = await _apiService.sendMessage(
        token,
        content: rawContent,
      );
      if (_isDisposed || !_isSessionActive) return false;
      _upsertMessage(saved, clientMessageId: clientMsgId);
      notifyListeners();
      return true;
    } on ApiException catch (exc) {
      if (_isDisposed || !_isSessionActive) return false;
      if (exc.isUnauthorized || exc.isForbidden) {
        await _handleInvalidSession(exc.message);
        return false;
      }
      _markPendingFailed(clientMsgId, exc.message);
      _errorMessage = exc.message;
      notifyListeners();
      return false;
    } catch (_) {
      if (_isDisposed || !_isSessionActive) return false;
      const msg = 'Message could not be delivered. Please retry.';
      _markPendingFailed(clientMsgId, msg);
      _errorMessage = msg;
      notifyListeners();
      return false;
    }
  }

  /// Retries a previously failed outgoing message.
  Future<void> retryFailedMessage(ChatMessage failedMessage) async {
    final content = failedMessage.content;
    if (!failedMessage.hasFailed || content == null) return;
    _messages.removeWhere((item) => item.id == failedMessage.id);
    notifyListeners();
    await sendMessage(content);
  }

  /// Soft-deletes a message owned by the current participant.
  Future<void> deleteMessage(String messageId) async {
    final token = _authProvider.token;
    if (token == null || !_isSessionActive || _isDisposed) return;

    _errorMessage = null;

    if (_webSocketService.isConnected) {
      try {
        _webSocketService.deleteChatMessage(messageId);
        return;
      } catch (_) {
        // Fall through to REST if socket dropped.
      }
    }

    try {
      final deleted = await _apiService.deleteMessage(
        token,
        messageId: messageId,
      );
      if (_isDisposed || !_isSessionActive) return;
      _applyMessageDeleted(deleted);
      notifyListeners();
    } on ApiException catch (exc) {
      if (_isDisposed || !_isSessionActive) return;
      if (exc.isUnauthorized || exc.isForbidden) {
        await _handleInvalidSession(exc.message);
        return;
      }
      _errorMessage = exc.message;
      notifyListeners();
    } catch (_) {
      if (_isDisposed || !_isSessionActive) return;
      _errorMessage = 'Could not delete message.';
      notifyListeners();
    }
  }

  /// Manually reconciles chat history with REST (`GET /api/messages`).
  Future<void> refreshHistory() async {
    final token = _authProvider.token;
    if (token == null || !_isSessionActive || _isDisposed) return;

    try {
      final page = await _apiService.fetchMessages(token);
      if (_isDisposed || !_isSessionActive) return;
      _hasMore = page.hasMore;
      _nextCursor = page.nextCursor;
      _mergeRestMessages(page.items, replaceSnapshot: true);
      _errorMessage = null;
      notifyListeners();
    } on ApiException catch (exc) {
      if (_isDisposed || !_isSessionActive) return;
      if (exc.isUnauthorized || exc.isForbidden) {
        await _handleInvalidSession(exc.message);
        return;
      }
      _errorMessage = exc.message;
      notifyListeners();
    }
  }

  /// Manually retries the authenticated WebSocket connection and syncs history.
  Future<void> reconnectWebSocket() async {
    final token = _authProvider.token;
    if (token == null || !_isSessionActive || _isDisposed) return;
    _errorMessage = null;
    await _webSocketService.connectAndAuthenticate(token);
    await refreshHistory();
  }

  void _handleWsStateChange(WsConnectionState nextState) {
    if (_isDisposed || !_isSessionActive) return;

    final previous = _connectionState;
    _connectionState = nextState;

    if (nextState == WsConnectionState.connected) {
      final wasReconnect = _hasConnectedOnce ||
          previous == WsConnectionState.reconnecting ||
          previous == WsConnectionState.error;
      _hasConnectedOnce = true;
      if (wasReconnect) {
        unawaited(refreshHistory());
      }
    } else if (nextState == WsConnectionState.reconnecting ||
        nextState == WsConnectionState.disconnected) {
      _onlineParticipantIds.clear();
    }

    notifyListeners();
  }

  void _handleWsEvent(WsEvent event) {
    if (_isDisposed || !_isSessionActive) return;

    switch (event) {
      case WsAuthenticatedEvent():
        _onlineParticipantIds
          ..clear()
          ..addAll(event.onlineParticipantIds);
        _authProvider.updateRoomParticipants(
          roomId: event.roomId,
          roomName: event.roomName,
          currentParticipantId: event.participant.id,
          participants: event.participants,
        );
        notifyListeners();
      case WsAuthFailedEvent():
        unawaited(_handleInvalidSession(event.message));
      case WsNewMessageEvent():
        _upsertMessage(
          event.message,
          clientMessageId: event.clientMessageId,
        );
        notifyListeners();
      case WsMessageDeletedEvent():
        _applyMessageDeleted(event.message);
        notifyListeners();
      case WsPresenceUpdateEvent():
        _onlineParticipantIds
          ..clear()
          ..addAll(event.onlineParticipantIds);
        notifyListeners();
      case WsErrorEvent():
        _errorMessage = event.message;
        notifyListeners();
      case WsPongEvent():
        break;
    }
  }

  Future<void> _handleInvalidSession(String reason) async {
    await stopSession(disconnectSocket: true, notify: false);
    _authProvider.signOut(reason: reason);
  }

  void _upsertMessage(
    ChatMessage incoming, {
    String? clientMessageId,
  }) {
    final existingIdx = _messages.indexWhere((m) => m.id == incoming.id);
    if (existingIdx != -1) {
      _messages[existingIdx] = incoming.copyWith(
        isPending: false,
        hasFailed: false,
      );
      _sortChronologically();
      return;
    }

    if (clientMessageId != null) {
      final pendingIdx = _messages.indexWhere(
        (m) => m.clientMessageId == clientMessageId || m.id == clientMessageId,
      );
      if (pendingIdx != -1) {
        _messages[pendingIdx] = incoming.copyWith(
          isPending: false,
          hasFailed: false,
        );
        _sortChronologically();
        return;
      }
    }

    // Also match single identical in-flight pending message from same sender
    // if server broadcast arrived before clientMessageId ack.
    final sameContentPendingIdx = _messages.indexWhere(
      (m) =>
          m.isPending &&
          m.senderId == incoming.senderId &&
          m.content == incoming.content,
    );
    if (sameContentPendingIdx != -1) {
      _messages[sameContentPendingIdx] = incoming;
      _sortChronologically();
      return;
    }

    _messages.add(incoming);
    _sortChronologically();
  }

  void _applyMessageDeleted(ChatMessage deleted) {
    final idx = _messages.indexWhere((m) => m.id == deleted.id);
    if (idx != -1) {
      _messages[idx] = deleted.copyWith(
        clearContent: true,
        isDeleted: true,
        isPending: false,
        hasFailed: false,
      );
    }
  }

  void _mergeRestMessages(
    List<ChatMessage> restItems, {
    required bool replaceSnapshot,
  }) {
    final mergedById = <String, ChatMessage>{};
    final restIds = restItems.map((m) => m.id).toSet();

    for (final existing in _messages) {
      // Keep local pending/failed items or live-deleted tombstones or newer WS items
      if (existing.isPending || existing.hasFailed || existing.isDeleted) {
        mergedById[existing.id] = existing;
      } else if (!replaceSnapshot) {
        mergedById[existing.id] = existing;
      } else if (restItems.isEmpty ||
          existing.createdAt.isAfter(restItems.last.createdAt)) {
        // Keep messages delivered via WebSocket during the REST snapshot fetch
        mergedById[existing.id] = existing;
      } else if (restIds.contains(existing.id)) {
        mergedById[existing.id] = existing;
      }
    }

    for (final item in restItems) {
      final existing = mergedById[item.id];
      if (existing != null && existing.isDeleted) {
        continue;
      }
      mergedById[item.id] = item;
    }

    _messages
      ..clear()
      ..addAll(mergedById.values);
    _sortChronologically();
  }

  void _markPendingFailed(String clientMsgId, String message) {
    final idx = _messages.indexWhere(
      (m) => m.clientMessageId == clientMsgId || m.id == clientMsgId,
    );
    if (idx != -1) {
      _messages[idx] = _messages[idx].copyWith(
        isPending: false,
        hasFailed: true,
        errorMessage: message,
      );
    }
  }

  void _sortChronologically() {
    _messages.sort((a, b) {
      final timeCmp = a.createdAt.compareTo(b.createdAt);
      if (timeCmp != 0) return timeCmp;
      if (a.isPending != b.isPending) return a.isPending ? 1 : -1;
      return a.id.compareTo(b.id);
    });
  }

  void clearError() {
    if (_errorMessage == null || _isDisposed) return;
    _errorMessage = null;
    notifyListeners();
  }

  /// Tears down the active chat session and clears in-memory message state.
  Future<void> stopSession({
    bool disconnectSocket = true,
    bool notify = true,
  }) async {
    _isSessionActive = false;
    final stateSub = _wsStateSub;
    _wsStateSub = null;
    await stateSub?.cancel();

    final eventSub = _wsEventSub;
    _wsEventSub = null;
    await eventSub?.cancel();

    if (disconnectSocket) {
      await _webSocketService.disconnect(clearCredentials: true);
    }

    _messages.clear();
    _onlineParticipantIds.clear();
    _isLoadingHistory = false;
    _isLoadingOlder = false;
    _hasMore = false;
    _nextCursor = null;
    _errorMessage = null;
    _hasConnectedOnce = false;
    _connectionState = _webSocketService.currentState;

    if (notify && !_isDisposed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _isDisposed = true;
    unawaited(_wsStateSub?.cancel());
    unawaited(_wsEventSub?.cancel());
    super.dispose();
  }
}
