/// Configuration centrale du module d'appels.
/// Passer [useLiveKit] à `false` pour revenir instantanément à l'ancien système WebRTC P2P.
class CallFeatureConfig {
  static const bool useLiveKit = true;
}

enum LiveKitCallState {
  idle,
  outgoingRinging,
  incomingRinging,
  connecting,
  connected,
  reconnecting,
}

class CallParticipantModel {
  final int userId;
  final String role; // 'caller' | 'receiver'
  final String status; // 'invited' | 'accepted' | 'joined' | 'left' | 'rejected' | 'missed'
  final String nom;
  final String? photoProfil;
  final int? idRole;
  final DateTime? joinedAt;
  final DateTime? leftAt;

  const CallParticipantModel({
    required this.userId,
    required this.role,
    required this.status,
    required this.nom,
    this.photoProfil,
    this.idRole,
    this.joinedAt,
    this.leftAt,
  });

  factory CallParticipantModel.fromJson(Map<String, dynamic> json) {
    return CallParticipantModel(
      userId: int.tryParse(json['userId']?.toString() ?? '0') ?? 0,
      role: (json['role'] ?? 'receiver').toString(),
      status: (json['status'] ?? 'invited').toString(),
      nom: (json['nom'] ?? 'ApothiCare').toString(),
      photoProfil: json['photoProfil']?.toString(),
      idRole: int.tryParse(json['idRole']?.toString() ?? ''),
      joinedAt: DateTime.tryParse(json['joinedAt']?.toString() ?? ''),
      leftAt: DateTime.tryParse(json['leftAt']?.toString() ?? ''),
    );
  }
}

class CallRecordModel {
  final String id;
  final String roomName;
  final int callerId;
  final String callType; // 'audio' | 'video'
  final String status;
  final String direction; // 'incoming' | 'outgoing'
  final bool isGroup;
  final int participantCount;
  final int durationSeconds;
  final DateTime? startedAt;
  final DateTime? answeredAt;
  final DateTime? endedAt;
  final DateTime? createdAt;
  final CallParticipantModel? caller;
  final CallParticipantModel? peer;
  final List<CallParticipantModel> participants;

  const CallRecordModel({
    required this.id,
    required this.roomName,
    required this.callerId,
    required this.callType,
    required this.status,
    this.direction = 'outgoing',
    this.isGroup = false,
    this.participantCount = 2,
    this.durationSeconds = 0,
    this.startedAt,
    this.answeredAt,
    this.endedAt,
    this.createdAt,
    this.caller,
    this.peer,
    this.participants = const [],
  });

  bool get isVideo => callType == 'video';

  bool get isMissedOrRejected =>
      status == 'missed' || status == 'rejected' || status == 'cancelled';

  String get formattedDuration {
    final m = (durationSeconds ~/ 60).toString().padLeft(2, '0');
    final s = (durationSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  factory CallRecordModel.fromJson(Map<String, dynamic> json) {
    final callerJson = json['caller'] is Map
        ? Map<String, dynamic>.from(json['caller'] as Map)
        : null;
    final peerJson = json['peer'] is Map
        ? Map<String, dynamic>.from(json['peer'] as Map)
        : null;
    final rawParts = json['participants'] is List
        ? (json['participants'] as List)
            .whereType<Map>()
            .map((e) => CallParticipantModel.fromJson(Map<String, dynamic>.from(e)))
            .toList()
        : <CallParticipantModel>[];

    return CallRecordModel(
      id: (json['id'] ?? '').toString(),
      roomName: (json['roomName'] ?? '').toString(),
      callerId: int.tryParse(json['callerId']?.toString() ?? '0') ?? 0,
      callType: (json['callType'] ?? 'audio').toString(),
      status: (json['status'] ?? 'initiated').toString(),
      direction: (json['direction'] ?? 'outgoing').toString(),
      isGroup: json['isGroup'] == true || rawParts.length > 2,
      participantCount: int.tryParse(json['participantCount']?.toString() ?? '') ??
          (rawParts.isNotEmpty ? rawParts.length : 2),
      durationSeconds:
          int.tryParse(json['durationSeconds']?.toString() ?? '0') ?? 0,
      startedAt: DateTime.tryParse(json['startedAt']?.toString() ?? ''),
      answeredAt: DateTime.tryParse(json['answeredAt']?.toString() ?? ''),
      endedAt: DateTime.tryParse(json['endedAt']?.toString() ?? ''),
      createdAt: DateTime.tryParse(json['createdAt']?.toString() ?? ''),
      caller: callerJson != null
          ? CallParticipantModel(
              userId: int.tryParse(callerJson['id']?.toString() ?? '0') ?? 0,
              role: 'caller',
              status: 'accepted',
              nom: (callerJson['nom'] ?? 'ApothiCare').toString(),
              photoProfil: callerJson['photoProfil']?.toString(),
              idRole: int.tryParse(callerJson['idRole']?.toString() ?? ''),
            )
          : null,
      peer: peerJson != null
          ? CallParticipantModel(
              userId: int.tryParse(peerJson['id']?.toString() ?? '0') ?? 0,
              role: 'receiver',
              status: '',
              nom: (peerJson['nom'] ?? 'ApothiCare').toString(),
              photoProfil: peerJson['photoProfil']?.toString(),
              idRole: int.tryParse(peerJson['idRole']?.toString() ?? ''),
            )
          : null,
      participants: rawParts,
    );
  }
}

class LiveKitJoinCredentials {
  final String livekitUrl;
  final String token;
  final String roomName;
  final CallRecordModel? call;

  const LiveKitJoinCredentials({
    required this.livekitUrl,
    required this.token,
    required this.roomName,
    this.call,
  });

  factory LiveKitJoinCredentials.fromJson(Map<String, dynamic> json) {
    final callMap = json['call'] is Map
        ? Map<String, dynamic>.from(json['call'] as Map)
        : null;
    return LiveKitJoinCredentials(
      livekitUrl: (json['livekitUrl'] ?? '').toString(),
      token: (json['token'] ?? '').toString(),
      roomName: (json['roomName'] ?? '').toString(),
      call: callMap != null ? CallRecordModel.fromJson(callMap) : null,
    );
  }
}
