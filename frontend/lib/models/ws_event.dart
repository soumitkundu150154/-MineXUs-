import 'chat_message.dart';
import 'participant.dart';

/// Base class for typed Server -> Client WebSocket JSON events.
sealed class WsEvent {
  const WsEvent();

  static WsEvent? tryParse(Map<String, dynamic> json) {
    final type = json['type'] as String?;
    final payload = (json['payload'] as Map<String, dynamic>?) ?? <String, dynamic>{};

    return switch (type) {
      'authenticated' => WsAuthenticatedEvent.fromPayload(payload),
      'authentication_failed' => WsAuthFailedEvent(
          code: (payload['code'] as String?) ?? 'authentication_failed',
          message: (payload['message'] as String?) ?? 'Authentication failed.',
        ),
      'new_message' => WsNewMessageEvent(
          message: ChatMessage.fromJson(
            payload['message'] as Map<String, dynamic>,
            clientMessageId: payload['client_message_id'] as String?,
          ),
          clientMessageId: payload['client_message_id'] as String?,
        ),
      'message_deleted' => WsMessageDeletedEvent(
          message: ChatMessage.fromJson(
            payload['message'] as Map<String, dynamic>,
          ),
        ),
      'presence_update' => WsPresenceUpdateEvent(
          roomId: (payload['room_id'] as String?) ?? '',
          participantId: (payload['participant_id'] as String?) ?? '',
          isOnline: (payload['is_online'] as bool?) ?? false,
          onlineParticipantIds:
              ((payload['online_participant_ids'] as List<dynamic>?) ?? <dynamic>[])
                  .cast<String>()
                  .toSet(),
        ),
      'pong' => WsPongEvent(
          timestamp: (payload['timestamp'] as String?) ?? '',
        ),
      'error' => WsErrorEvent(
          code: (payload['code'] as String?) ?? 'ws_error',
          message: (payload['message'] as String?) ?? 'WebSocket error.',
        ),
      _ => null,
    };
  }
}

class WsAuthenticatedEvent extends WsEvent {
  const WsAuthenticatedEvent({
    required this.participant,
    required this.roomId,
    required this.roomName,
    required this.participants,
    required this.onlineParticipantIds,
  });

  final Participant participant;
  final String roomId;
  final String roomName;
  final List<Participant> participants;
  final Set<String> onlineParticipantIds;

  factory WsAuthenticatedEvent.fromPayload(Map<String, dynamic> payload) {
    final roomMap = (payload['room'] as Map<String, dynamic>?) ?? <String, dynamic>{};
    final rawParticipants =
        (payload['participants'] as List<dynamic>? ?? <dynamic>[])
            .cast<Map<String, dynamic>>();
    final onlineIds =
        ((payload['online_participant_ids'] as List<dynamic>?) ?? <dynamic>[])
            .cast<String>()
            .toSet();

    return WsAuthenticatedEvent(
      participant:
          Participant.fromJson(payload['participant'] as Map<String, dynamic>),
      roomId: (roomMap['id'] as String?) ?? '',
      roomName: (roomMap['name'] as String?) ?? 'MineXus Private Room',
      participants: rawParticipants.map(Participant.fromJson).toList(),
      onlineParticipantIds: onlineIds,
    );
  }
}

class WsAuthFailedEvent extends WsEvent {
  const WsAuthFailedEvent({
    required this.code,
    required this.message,
  });

  final String code;
  final String message;
}

class WsNewMessageEvent extends WsEvent {
  const WsNewMessageEvent({
    required this.message,
    this.clientMessageId,
  });

  final ChatMessage message;
  final String? clientMessageId;
}

class WsMessageDeletedEvent extends WsEvent {
  const WsMessageDeletedEvent({required this.message});

  final ChatMessage message;
}

class WsPresenceUpdateEvent extends WsEvent {
  const WsPresenceUpdateEvent({
    required this.roomId,
    required this.participantId,
    required this.isOnline,
    required this.onlineParticipantIds,
  });

  final String roomId;
  final String participantId;
  final bool isOnline;
  final Set<String> onlineParticipantIds;
}

class WsPongEvent extends WsEvent {
  const WsPongEvent({required this.timestamp});

  final String timestamp;
}

class WsErrorEvent extends WsEvent {
  const WsErrorEvent({
    required this.code,
    required this.message,
  });

  final String code;
  final String message;
}
