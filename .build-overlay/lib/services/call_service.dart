import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/call.dart';
import 'notification_service.dart';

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
    final row = await _client.rpc('start_conversation_call', params: {
      'target_conversation_id': conversationId,
      'call_kind': video ? 'video' : 'audio',
    });
    final call = NexoraCall.fromMap(
      Map<String, dynamic>.from(row as Map),
    );
    unawaited(_notifyCall(call.id, 'ring'));
    return call;
  }

  Stream<List<NexoraCall>> watchIncomingCalls() {
    final userId = _client.auth.currentUser?.id;
    if (userId == null) return const Stream.empty();
    return _client
        .from('call_participants')
        .stream(primaryKey: ['call_id', 'user_id'])
        .eq('user_id', userId)
        .asyncMap((rows) async {
          final ids = rows
              .where((row) => row['status'] == 'ringing')
              .map((row) => row['call_id'] as String)
              .toList(growable: false);
          if (ids.isEmpty) return <NexoraCall>[];
          final calls = await _client
              .from('calls')
              .select()
              .inFilter('id', ids)
              .inFilter('status', ['ringing', 'active'])
              .order('created_at');
          return (calls as List<dynamic>)
              .cast<Map<String, dynamic>>()
              .map(NexoraCall.fromMap)
              .toList(growable: false);
        });
  }

  Stream<NexoraCall?> watchCall(String callId) => _client
      .from('calls')
      .stream(primaryKey: ['id'])
      .eq('id', callId)
      .map((rows) => rows.isEmpty ? null : NexoraCall.fromMap(rows.first));

  Future<String> callerDisplayName(String callerId) async {
    final row = await _client
        .from('profiles')
        .select('full_name, username')
        .eq('id', callerId)
        .single();
    final name = (row['full_name'] as String?)?.trim();
    if (name != null && name.isNotEmpty) return name;
    final username = (row['username'] as String?)?.trim();
    return username == null || username.isEmpty
        ? 'Contato Nexora'
        : '@$username';
  }

  Future<void> answer(String callId) async {
    await NotificationService.instance.cancelCallNotification(callId);
    await _client.rpc('answer_conversation_call', params: {
      'target_call_id': callId,
    });
  }

  Future<void> decline(String callId) async {
    await NotificationService.instance.cancelCallNotification(callId);
    await _client.rpc('decline_conversation_call', params: {
      'target_call_id': callId,
    });
  }

  Future<void> end(NexoraCall call) async {
    await NotificationService.instance.cancelCallNotification(call.id);
    final result = await _client.rpc('leave_conversation_call', params: {
      'target_call_id': call.id,
    });
    if (result == true) {
      unawaited(_notifyCall(call.id, 'ended'));
    }
  }

  Future<void> _notifyCall(String callId, String event) async {
    try {
      await _client.functions.invoke(
        'send-call-notification',
        body: {'call_id': callId, 'event': event},
      );
    } catch (_) {
      // O estado da chamada continua sendo sincronizado pelo banco em tempo real.
    }
  }

  Future<({String url, String token})> createRoomToken(String callId) async {
    final response = await _client.functions.invoke(
      'livekit-token',
      body: {'call_id': callId},
    );
    final data = response.data as Map<String, dynamic>;
    return (url: data['url'] as String, token: data['token'] as String);
  }
}
