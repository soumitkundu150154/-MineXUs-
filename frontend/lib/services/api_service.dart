import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../core/config/app_config.dart';
import '../models/chat_message.dart';
import '../models/health_status.dart';
import '../models/participant.dart';

/// Exception thrown by [ApiService] on network, timeout, or HTTP failures.
class ApiException implements Exception {
  const ApiException(
    this.message, {
    this.statusCode,
    this.code,
  });

  final String message;
  final int? statusCode;
  final String? code;

  bool get isUnauthorized => statusCode == 401;
  bool get isForbidden => statusCode == 403;

  @override
  String toString() =>
      'ApiException(statusCode: $statusCode, code: $code, message: $message)';
}

/// Centralized REST API client for communicating with the MineXus FastAPI backend.
class ApiService {
  ApiService({
    http.Client? client,
    String? baseUrl,
    Duration? timeout,
  })  : _client = client ?? http.Client(),
        _ownsClient = client == null,
        _baseUrl = baseUrl ?? AppConfig.apiBaseUrl,
        _timeout = timeout ?? AppConfig.requestTimeout;

  final http.Client _client;
  final bool _ownsClient;
  final String _baseUrl;
  final Duration _timeout;

  Uri _uri(String path, {Map<String, String>? queryParameters}) {
    final normalizedBase = _baseUrl.endsWith('/')
        ? _baseUrl.substring(0, _baseUrl.length - 1)
        : _baseUrl;
    final normalizedPath = path.startsWith('/') ? path : '/$path';
    final baseUri = Uri.parse('$normalizedBase$normalizedPath');
    if (queryParameters == null || queryParameters.isEmpty) {
      return baseUri;
    }
    return baseUri.replace(queryParameters: queryParameters);
  }

  /// Queries `GET /api/health` to verify backend and database availability.
  Future<HealthStatus> checkHealth() async {
    final json = await getJson('/api/health');
    return HealthStatus.fromJson(json);
  }

  /// Verifies [bearerToken] and loads the authorized room and two participants.
  Future<RoomParticipants> fetchParticipants(String bearerToken) async {
    final json = await getJson('/api/participants', bearerToken: bearerToken);
    return RoomParticipants.fromJson(json);
  }

  /// Retrieves chronological message history (`GET /api/messages`).
  Future<MessagePage> fetchMessages(
    String bearerToken, {
    int limit = 50,
    String? before,
  }) async {
    final query = <String, String>{
      'limit': limit.toString(),
      if (before != null && before.isNotEmpty) 'before': before,
    };
    final json = await getJson(
      '/api/messages',
      bearerToken: bearerToken,
      queryParameters: query,
    );
    return MessagePage.fromJson(json);
  }

  /// Sends a text message over REST (`POST /api/messages`).
  Future<ChatMessage> sendMessage(
    String bearerToken, {
    required String content,
    String messageType = 'text',
  }) async {
    final json = await postJson(
      '/api/messages',
      bearerToken: bearerToken,
      body: <String, dynamic>{
        'content': content,
        'message_type': messageType,
      },
    );
    return ChatMessage.fromJson(json);
  }

  /// Soft-deletes a message owned by the authenticated participant (`DELETE /api/messages/{id}`).
  Future<ChatMessage> deleteMessage(
    String bearerToken, {
    required String messageId,
  }) async {
    final json = await deleteJson(
      '/api/messages/$messageId',
      bearerToken: bearerToken,
    );
    return ChatMessage.fromJson(json);
  }

  /// Executes a JSON GET request against [path] with consistent error handling.
  Future<Map<String, dynamic>> getJson(
    String path, {
    String? bearerToken,
    Map<String, String>? queryParameters,
  }) {
    return _sendJson(
      'GET',
      path,
      bearerToken: bearerToken,
      queryParameters: queryParameters,
    );
  }

  /// Executes a JSON POST request against [path] with consistent error handling.
  Future<Map<String, dynamic>> postJson(
    String path, {
    required Map<String, dynamic> body,
    String? bearerToken,
  }) {
    return _sendJson(
      'POST',
      path,
      bearerToken: bearerToken,
      body: body,
    );
  }

  /// Executes a JSON DELETE request against [path] with consistent error handling.
  Future<Map<String, dynamic>> deleteJson(
    String path, {
    String? bearerToken,
  }) {
    return _sendJson(
      'DELETE',
      path,
      bearerToken: bearerToken,
    );
  }

  Future<Map<String, dynamic>> _sendJson(
    String method,
    String path, {
    String? bearerToken,
    Map<String, String>? queryParameters,
    Map<String, dynamic>? body,
  }) async {
    final uri = _uri(path, queryParameters: queryParameters);
    final headers = <String, String>{
      'Accept': 'application/json',
      if (body != null) 'Content-Type': 'application/json; charset=utf-8',
      if (bearerToken != null && bearerToken.trim().isNotEmpty)
        'Authorization': 'Bearer ${bearerToken.trim()}',
    };

    try {
      late final http.Response response;
      switch (method) {
        case 'GET':
          response = await _client.get(uri, headers: headers).timeout(_timeout);
        case 'POST':
          response = await _client
              .post(uri, headers: headers, body: jsonEncode(body))
              .timeout(_timeout);
        case 'DELETE':
          response =
              await _client.delete(uri, headers: headers).timeout(_timeout);
        default:
          throw UnsupportedError('Unsupported HTTP method $method');
      }

      return _decodeJsonResponse(response);
    } on TimeoutException {
      throw const ApiException(
        'Request timed out while waiting for the backend.',
        code: 'timeout',
      );
    } on http.ClientException catch (exc) {
      throw ApiException(
        'Unable to reach backend at $_baseUrl (${exc.message}).',
        code: 'network_error',
      );
    } on FormatException {
      throw const ApiException(
        'Received an invalid response format from the backend.',
        code: 'invalid_json',
      );
    }
  }

  Map<String, dynamic> _decodeJsonResponse(http.Response response) {
    final body = response.body.trim();
    final decoded = body.isEmpty ? <String, dynamic>{} : jsonDecode(body);

    if (response.statusCode >= 200 && response.statusCode < 300) {
      if (decoded is Map<String, dynamic>) {
        return decoded;
      }
      throw const ApiException(
        'Expected a JSON object from backend.',
        code: 'invalid_payload',
      );
    }

    String message = 'Backend returned HTTP ${response.statusCode}.';
    String? code;
    if (decoded is Map<String, dynamic>) {
      final errorObj = decoded['error'];
      if (errorObj is Map<String, dynamic>) {
        message = (errorObj['message'] as String?) ?? message;
        code = errorObj['code'] as String?;
      } else if (decoded['detail'] is String) {
        message = decoded['detail'] as String;
      }
    }

    throw ApiException(
      message,
      statusCode: response.statusCode,
      code: code ?? 'http_${response.statusCode}',
    );
  }

  void dispose() {
    if (_ownsClient) {
      _client.close();
    }
  }
}
