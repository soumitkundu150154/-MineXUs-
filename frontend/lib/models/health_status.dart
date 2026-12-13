/// Strongly typed response model for `GET /api/health`.
class HealthStatus {
  const HealthStatus({
    required this.status,
    required this.app,
    required this.version,
    required this.environment,
    required this.database,
    required this.timestamp,
  });

  final String status;
  final String app;
  final String version;
  final String environment;
  final String database;
  final DateTime timestamp;

  bool get isHealthy =>
      status.toLowerCase() == 'ok' && database.toLowerCase() == 'connected';

  factory HealthStatus.fromJson(Map<String, dynamic> json) {
    final rawTimestamp = json['timestamp'] as String?;
    return HealthStatus(
      status: (json['status'] as String?) ?? 'unknown',
      app: (json['app'] as String?) ?? 'MineXus API',
      version: (json['version'] as String?) ?? '0.0.0',
      environment: (json['environment'] as String?) ?? 'unknown',
      database: (json['database'] as String?) ?? 'unknown',
      timestamp: rawTimestamp != null
          ? DateTime.parse(rawTimestamp).toLocal()
          : DateTime.now(),
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'status': status,
      'app': app,
      'version': version,
      'environment': environment,
      'database': database,
      'timestamp': timestamp.toUtc().toIso8601String(),
    };
  }
}
