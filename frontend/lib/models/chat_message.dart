/// Chat message model synced between REST APIs and WebSocket events.
class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.roomId,
    required this.senderId,
    required this.content,
    required this.messageType,
    required this.createdAt,
    this.updatedAt,
    this.isDeleted = false,
    this.clientMessageId,
    this.isPending = false,
    this.hasFailed = false,
    this.errorMessage,
  });

  final String id;
  final String roomId;
  final String senderId;
  final String? content;
  final String messageType;
  final DateTime createdAt;
  final DateTime? updatedAt;
  final bool isDeleted;

  /// Client-generated correlation ID for in-flight deduplication only.
  final String? clientMessageId;
  final bool isPending;
  final bool hasFailed;
  final String? errorMessage;

  factory ChatMessage.fromJson(
    Map<String, dynamic> json, {
    String? clientMessageId,
  }) {
    final rawUpdatedAt = json['updated_at'] as String?;
    return ChatMessage(
      id: json['id'] as String,
      roomId: json['room_id'] as String,
      senderId: json['sender_id'] as String,
      content: json['content'] as String?,
      messageType: (json['message_type'] as String?) ?? 'text',
      createdAt: DateTime.parse(json['created_at'] as String).toLocal(),
      updatedAt:
          rawUpdatedAt != null ? DateTime.parse(rawUpdatedAt).toLocal() : null,
      isDeleted: (json['is_deleted'] as bool?) ?? false,
      clientMessageId: clientMessageId,
    );
  }

  ChatMessage copyWith({
    String? id,
    String? roomId,
    String? senderId,
    String? content,
    bool clearContent = false,
    String? messageType,
    DateTime? createdAt,
    DateTime? updatedAt,
    bool? isDeleted,
    String? clientMessageId,
    bool? isPending,
    bool? hasFailed,
    String? errorMessage,
  }) {
    return ChatMessage(
      id: id ?? this.id,
      roomId: roomId ?? this.roomId,
      senderId: senderId ?? this.senderId,
      content: clearContent ? null : (content ?? this.content),
      messageType: messageType ?? this.messageType,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      isDeleted: isDeleted ?? this.isDeleted,
      clientMessageId: clientMessageId ?? this.clientMessageId,
      isPending: isPending ?? this.isPending,
      hasFailed: hasFailed ?? this.hasFailed,
      errorMessage: errorMessage ?? this.errorMessage,
    );
  }
}

/// Paginated chronological message response from `GET /api/messages`.
class MessagePage {
  const MessagePage({
    required this.items,
    required this.limit,
    required this.hasMore,
    this.nextCursor,
  });

  final List<ChatMessage> items;
  final int limit;
  final bool hasMore;
  final String? nextCursor;

  factory MessagePage.fromJson(Map<String, dynamic> json) {
    final rawItems = (json['items'] as List<dynamic>? ?? <dynamic>[])
        .cast<Map<String, dynamic>>();
    return MessagePage(
      items: rawItems.map((item) => ChatMessage.fromJson(item)).toList(),
      limit: (json['limit'] as int?) ?? 50,
      hasMore: (json['has_more'] as bool?) ?? false,
      nextCursor: json['next_cursor'] as String?,
    );
  }
}
