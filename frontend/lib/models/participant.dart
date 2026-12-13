/// Public participant model returned by the backend (never contains secrets).
class Participant {
  const Participant({
    required this.id,
    required this.roomId,
    required this.displayName,
    required this.createdAt,
    required this.isActive,
  });

  final String id;
  final String roomId;
  final String displayName;
  final DateTime createdAt;
  final bool isActive;

  factory Participant.fromJson(Map<String, dynamic> json) {
    return Participant(
      id: json['id'] as String,
      roomId: json['room_id'] as String,
      displayName: json['display_name'] as String,
      createdAt: DateTime.parse(json['created_at'] as String).toLocal(),
      isActive: (json['is_active'] as bool?) ?? true,
    );
  }
}

/// Authorized room metadata and its two participants returned by `GET /api/participants`.
class RoomParticipants {
  const RoomParticipants({
    required this.roomId,
    required this.roomName,
    required this.currentParticipantId,
    required this.participants,
  });

  final String roomId;
  final String roomName;
  final String currentParticipantId;
  final List<Participant> participants;

  Participant? get currentParticipant {
    for (final participant in participants) {
      if (participant.id == currentParticipantId) {
        return participant;
      }
    }
    return null;
  }

  Participant? get partnerParticipant {
    for (final participant in participants) {
      if (participant.id != currentParticipantId) {
        return participant;
      }
    }
    return null;
  }

  factory RoomParticipants.fromJson(Map<String, dynamic> json) {
    final rawList = (json['participants'] as List<dynamic>? ?? <dynamic>[])
        .cast<Map<String, dynamic>>();
    return RoomParticipants(
      roomId: json['room_id'] as String,
      roomName: json['room_name'] as String,
      currentParticipantId: (json['current_participant_id'] as String?) ?? '',
      participants: rawList.map(Participant.fromJson).toList(),
    );
  }
}
