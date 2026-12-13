import 'package:flutter/foundation.dart';

import '../models/participant.dart';
import '../services/api_service.dart';

/// Holds the active participant's session credentials strictly in memory.
///
/// Credentials are never persisted to `SharedPreferences` or `localStorage`.
class AuthProvider extends ChangeNotifier {
  AuthProvider({required this._apiService});

  final ApiService _apiService;

  String? _token;
  RoomParticipants? _roomSession;
  bool _isAuthenticating = false;
  String? _errorMessage;
  bool _isDisposed = false;

  String? get token => _token;
  RoomParticipants? get roomSession => _roomSession;
  bool get isAuthenticating => _isAuthenticating;
  String? get errorMessage => _errorMessage;

  bool get isAuthenticated => _token != null && _roomSession != null;
  String? get roomId => _roomSession?.roomId;
  String? get roomName => _roomSession?.roomName;
  Participant? get currentParticipant => _roomSession?.currentParticipant;
  Participant? get partnerParticipant => _roomSession?.partnerParticipant;
  List<Participant> get participants =>
      _roomSession?.participants ?? const <Participant>[];

  /// Validates [rawToken] against `GET /api/participants` and starts session.
  Future<bool> signInWithToken(String rawToken) async {
    if (_isDisposed) return false;

    final cleaned = rawToken.trim();
    if (cleaned.isEmpty) {
      _errorMessage = 'Please enter your private access token.';
      notifyListeners();
      return false;
    }

    _isAuthenticating = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final session = await _apiService.fetchParticipants(cleaned);
      if (_isDisposed) return false;

      _token = cleaned;
      _roomSession = session;
      _errorMessage = null;
      return true;
    } on ApiException catch (exc) {
      if (_isDisposed) return false;
      _token = null;
      _roomSession = null;
      _errorMessage = exc.message;
      return false;
    } catch (_) {
      if (_isDisposed) return false;
      _token = null;
      _roomSession = null;
      _errorMessage = 'Unable to verify access token right now.';
      return false;
    } finally {
      if (!_isDisposed) {
        _isAuthenticating = false;
        notifyListeners();
      }
    }
  }

  /// Updates room participant metadata from WebSocket `authenticated` payload.
  void updateRoomParticipants({
    required String roomId,
    required String roomName,
    required String currentParticipantId,
    required List<Participant> participants,
  }) {
    if (_isDisposed || _token == null) return;
    _roomSession = RoomParticipants(
      roomId: roomId,
      roomName: roomName,
      currentParticipantId: currentParticipantId,
      participants: participants,
    );
    notifyListeners();
  }

  /// Clears in-memory credentials and terminates the authenticated session.
  void signOut({String? reason}) {
    if (_isDisposed) return;
    _token = null;
    _roomSession = null;
    _isAuthenticating = false;
    _errorMessage = reason;
    notifyListeners();
  }

  void clearError() {
    if (_errorMessage == null || _isDisposed) return;
    _errorMessage = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _isDisposed = true;
    _token = null;
    _roomSession = null;
    super.dispose();
  }
}
