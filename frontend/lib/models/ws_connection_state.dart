/// Lifecycle states for the authenticated real-time WebSocket client.
enum WsConnectionState {
  /// Service is initialized and ready, awaiting participant authentication.
  standby,

  /// Actively opening the WebSocket transport connection.
  connecting,

  /// Socket open; awaiting first-message token verification from backend.
  authenticating,

  /// Authenticated and streaming real-time events.
  connected,

  /// Waiting to retry connection using exponential backoff.
  reconnecting,

  /// Closed cleanly by the user or session teardown.
  disconnected,

  /// Backend rejected credentials; automatic reconnection is halted.
  authFailed,

  /// Socket encountered an unexpected transport or protocol error.
  error,
}
