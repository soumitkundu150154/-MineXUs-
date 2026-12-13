/// Compile-time environment configuration for MineXus Web.
///
/// Pass production endpoints at build time via `--dart-define`:
/// `--dart-define=API_BASE_URL=https://your-backend.onrender.com`
/// `--dart-define=WS_BASE_URL=wss://your-backend.onrender.com`
class AppConfig {
  const AppConfig._();

  static const String appName = 'MineXus';
  static const String appTagline = 'A quiet, private space for two.';
  static const String milestoneLabel = 'Private Messaging';

  static const String apiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'http://localhost:8001',
  );

  static const String wsBaseUrl = String.fromEnvironment(
    'WS_BASE_URL',
    defaultValue: 'ws://localhost:8001',
  );

  static const Duration requestTimeout = Duration(seconds: 10);

  /// Returns true if either configured base URL points to a local loop-back host.
  static bool get isLocalDevelopment =>
      _isLocalHost(apiBaseUrl) || _isLocalHost(wsBaseUrl);

  /// Returns true when configured with HTTPS/WSS and non-local endpoints.
  static bool get isProductionSecure =>
      apiBaseUrl.startsWith('https://') &&
      wsBaseUrl.startsWith('wss://') &&
      !isLocalDevelopment;

  static bool _isLocalHost(String url) {
    final lower = url.toLowerCase();
    return lower.contains('localhost') ||
        lower.contains('127.0.0.1') ||
        lower.contains('[::1]');
  }

  /// Joins [apiBaseUrl] with a relative [path] cleanly.
  static Uri buildApiUri(String path) => _joinUri(apiBaseUrl, path);

  /// Joins [wsBaseUrl] with a relative [path] cleanly.
  static Uri buildWsUri(String path) => _joinUri(wsBaseUrl, path);

  static Uri _joinUri(String base, String path) {
    final normalizedBase = base.endsWith('/')
        ? base.substring(0, base.length - 1)
        : base;
    final normalizedPath = path.startsWith('/') ? path : '/$path';
    return Uri.parse('$normalizedBase$normalizedPath');
  }
}
