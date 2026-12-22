import '../../../core/network/api_client.dart';
import '../models/call_model.dart';

class CallApiService {
  CallApiService({ApiClient? apiClient}) : _api = apiClient ?? ApiClient();

  final ApiClient _api;

  Future<LiveKitJoinCredentials> initiateCall({
    required List<int> participantIds,
    required bool isVideo,
  }) async {
    final resp = await _api.post(
      'api/calls/initiate',
      data: {
        if (participantIds.length == 1) 'receiver_id': participantIds.first,
        'participant_ids': participantIds,
        'call_type': isVideo ? 'video' : 'audio',
      },
      timeout: const Duration(seconds: 10),
    );
    return LiveKitJoinCredentials.fromJson(
      Map<String, dynamic>.from(resp.data as Map),
    );
  }

  Future<LiveKitJoinCredentials> acceptCall(String callId) async {
    final resp = await _api.post(
      'api/calls/$callId/accept',
      timeout: const Duration(seconds: 8),
    );
    return LiveKitJoinCredentials.fromJson(
      Map<String, dynamic>.from(resp.data as Map),
    );
  }

  Future<void> rejectCall(String callId) async {
    await _api.post(
      'api/calls/$callId/reject',
      timeout: const Duration(seconds: 6),
    );
  }

  Future<void> cancelCall(String callId) async {
    await _api.post(
      'api/calls/$callId/cancel',
      timeout: const Duration(seconds: 6),
    );
  }

  Future<LiveKitJoinCredentials> getJoinToken(String callId) async {
    final resp = await _api.post(
      'api/calls/$callId/token',
      timeout: const Duration(seconds: 8),
    );
    return LiveKitJoinCredentials.fromJson(
      Map<String, dynamic>.from(resp.data as Map),
    );
  }

  Future<void> endCall(String callId) async {
    await _api.post(
      'api/calls/$callId/end',
      timeout: const Duration(seconds: 6),
    );
  }

  Future<List<CallRecordModel>> getHistory({int limit = 40, int offset = 0}) async {
    final resp = await _api.get(
      'api/calls/history',
      queryParameters: {'limit': limit, 'offset': offset},
      timeout: const Duration(seconds: 10),
    );
    final data = resp.data;
    if (data is Map && data['calls'] is List) {
      return (data['calls'] as List)
          .whereType<Map>()
          .map((e) => CallRecordModel.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    }
    return const [];
  }

  Future<CallRecordModel?> getCallDetails(String callId) async {
    final resp = await _api.get(
      'api/calls/$callId',
      timeout: const Duration(seconds: 6),
    );
    if (resp.data is Map && resp.data['call'] is Map) {
      return CallRecordModel.fromJson(
        Map<String, dynamic>.from(resp.data['call'] as Map),
      );
    }
    return null;
  }

  Future<List<CallRecordModel>> getActiveCalls() async {
    final resp = await _api.get(
      'api/calls/active',
      timeout: const Duration(seconds: 6),
    );
    if (resp.data is Map && resp.data['calls'] is List) {
      return (resp.data['calls'] as List)
          .whereType<Map>()
          .map((e) => CallRecordModel.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    }
    return const [];
  }

  Future<void> registerVoipToken(String voipToken) async {
    await _api.post(
      'api/calls/voip-token',
      data: {
        'voip_token': voipToken,
        'platform': 'ios',
      },
      timeout: const Duration(seconds: 6),
    );
  }
}
