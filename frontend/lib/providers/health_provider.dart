import 'package:flutter/foundation.dart';

import '../models/health_status.dart';
import '../services/api_service.dart';

enum HealthLoadState {
  initial,
  loading,
  loaded,
  error,
}

/// Manages backend health-check state (`GET /api/health`) for the UI.
class HealthProvider extends ChangeNotifier {
  HealthProvider({required this._apiService});

  final ApiService _apiService;

  HealthLoadState _loadState = HealthLoadState.initial;
  HealthStatus? _status;
  String? _errorMessage;
  DateTime? _lastCheckedAt;
  bool _isDisposed = false;

  HealthLoadState get loadState => _loadState;
  HealthStatus? get status => _status;
  String? get errorMessage => _errorMessage;
  DateTime? get lastCheckedAt => _lastCheckedAt;

  bool get isLoading => _loadState == HealthLoadState.loading;
  bool get hasError => _loadState == HealthLoadState.error;
  bool get isConnected =>
      _loadState == HealthLoadState.loaded && (_status?.isHealthy ?? false);

  Future<void> checkHealth() async {
    if (_isDisposed) return;

    _loadState = HealthLoadState.loading;
    _errorMessage = null;
    notifyListeners();

    try {
      final result = await _apiService.checkHealth();
      if (_isDisposed) return;

      _status = result;
      _lastCheckedAt = DateTime.now();
      _loadState = HealthLoadState.loaded;
    } on ApiException catch (exc) {
      if (_isDisposed) return;
      _status = null;
      _errorMessage = exc.message;
      _loadState = HealthLoadState.error;
    } catch (_) {
      if (_isDisposed) return;
      _status = null;
      _errorMessage = 'Unexpected error while checking backend health.';
      _loadState = HealthLoadState.error;
    } finally {
      if (!_isDisposed) {
        notifyListeners();
      }
    }
  }

  @override
  void dispose() {
    _isDisposed = true;
    super.dispose();
  }
}
