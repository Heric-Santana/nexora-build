import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/call.dart';

class CallService {
  CallService({SupabaseClient? client})
      : _client = client ?? Supabase.instance.client;

  final SupabaseClient _client;

  Future<NexoraCall> startCall({
    required String conversationId,
    required bool video,
  }) async {
    final userId = _client.auth.currentUser?.id;
    if (userId == null) throw StateError('Sessão não encontrada.');
    final members = await _client
        .from('conversation_members')
        .select('user_id')
        .eq('conversation_id', conversationId)
        .neq('user_id', userId)
        .limit(1);
    if (members.isEmpty) throw StateError('Contato não encontrado.');
    final row = await _client
        .from('calls')
        .insert({
          'conversation_id': conversationId,
          'caller_id': userId,
          'callee_id': members.first['user_id'],
          'kind': video ? 'video' : 'audio',
        })
        .select()
        .single();
    return NexoraCall.fromMap(row);
  }

  Stream<List<NexoraCall>> watchIncomingCalls() {
    final userId = _client.auth.currentUser?.id;
    if (userId == null) return const Stream.empty();
    return _client
        .from('calls')
        .stream(primaryKey: ['id'])
        .eq('callee_id', userId)
        .map((rows) => rows
            .map(NexoraCall.fromMap)
            .where((call) => call.status == 'ringing')
            .toList());
  }

  Future<void> answer(String callId) => _client
      .from('calls')
      .update({'status': 'active', 'answered_at': DateTime.now().toUtc().toIso8601String()})
      .eq('id', callId);

  Future<void> decline(String callId) => _finish(callId, 'declined');

  Future<void> end(String callId) => _finish(callId, 'ended');

  Future<void> _finish(String callId, String status) => _client
      .from('calls')
      .update({'status': status, 'ended_at': DateTime.now().toUtc().toIso8601String()})
      .eq('id', callId);

  Future<({String url, String token})> createRoomToken(String callId) async {
    final response = await _client.functions.invoke(
      'livekit-token',
      body: {'call_id': callId},
    );
    final data = response.data as Map<String, dynamic>;
    return (url: data['url'] as String, token: data['token'] as String);
  }
}
