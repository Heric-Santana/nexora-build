import 'dart:async';
import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/conversation.dart';
import '../models/message.dart';
import '../models/profile.dart';
import 'notification_service.dart';

class ChatService {
  ChatService({SupabaseClient? client})
      : _client = client ?? Supabase.instance.client;

  final SupabaseClient _client;

  String get _userId {
    final id = _client.auth.currentUser?.id;
    if (id == null) throw StateError('Sessão não encontrada.');
    return id;
  }

  Stream<List<ConversationSummary>> watchConversationSummaries() {
    late final StreamController<List<ConversationSummary>> controller;
    RealtimeChannel? channel;
    Timer? debounce;

    Future<void> reload() async {
      try {
        final data = await _client.rpc('get_my_conversations');
        final rows = (data as List<dynamic>)
            .cast<Map<String, dynamic>>()
            .map(ConversationSummary.fromMap)
            .toList(growable: false);
        if (!controller.isClosed) controller.add(rows);
      } catch (error, stackTrace) {
        if (!controller.isClosed) controller.addError(error, stackTrace);
      }
    }

    void scheduleReload() {
      debounce?.cancel();
      debounce = Timer(const Duration(milliseconds: 180), reload);
    }

    controller = StreamController<List<ConversationSummary>>(
      onListen: () {
        channel = _client
            .channel('conversation-list-$_userId')
            .onPostgresChanges(
              event: PostgresChangeEvent.all,
              schema: 'public',
              table: 'messages',
              callback: (_) => scheduleReload(),
            )
            .onPostgresChanges(
              event: PostgresChangeEvent.all,
              schema: 'public',
              table: 'conversation_members',
              callback: (_) => scheduleReload(),
            )
            .onPostgresChanges(
              event: PostgresChangeEvent.update,
              schema: 'public',
              table: 'conversations',
              callback: (_) => scheduleReload(),
            )
            .subscribe();
        reload();
      },
      onCancel: () async {
        debounce?.cancel();
        final currentChannel = channel;
        if (currentChannel != null) {
          await _client.removeChannel(currentChannel);
        }
      },
    );

    return controller.stream;
  }

  Stream<List<ChatMessage>> watchMessages(String conversationId) {
    late final StreamController<List<ChatMessage>> controller;
    RealtimeChannel? channel;
    Timer? debounce;

    Future<void> reload() async {
      try {
        final results = await Future.wait([
          _client
              .from('messages')
              .select()
              .eq('conversation_id', conversationId)
              .order('created_at'),
          _client
              .from('conversation_members')
              .select('user_id, last_read_at, last_delivered_at')
              .eq('conversation_id', conversationId),
        ]);
        final members = (results[1] as List<dynamic>)
            .cast<Map<String, dynamic>>()
            .where((member) => member['user_id'] != _userId)
            .toList(growable: false);
        final messages = (results[0] as List<dynamic>)
            .cast<Map<String, dynamic>>()
            .map(ChatMessage.fromMap)
            .map((message) {
          if (message.senderId != _userId || members.isEmpty) return message;
          final readByAll = members.every(
            (member) => _isAtOrAfter(member['last_read_at'], message.createdAt),
          );
          final deliveredToAll = members.every(
            (member) =>
                _isAtOrAfter(member['last_delivered_at'], message.createdAt),
          );
          return message.copyWith(
            deliveryStatus: readByAll
                ? MessageDeliveryStatus.read
                : deliveredToAll
                    ? MessageDeliveryStatus.delivered
                    : MessageDeliveryStatus.sent,
          );
        }).toList(growable: false);
        if (!controller.isClosed) controller.add(messages);
      } catch (error, stackTrace) {
        if (!controller.isClosed) controller.addError(error, stackTrace);
      }
    }

    void scheduleReload() {
      debounce?.cancel();
      debounce = Timer(const Duration(milliseconds: 160), reload);
    }

    controller = StreamController<List<ChatMessage>>(
      onListen: () {
        channel = _client
            .channel('messages-$conversationId-${DateTime.now().microsecondsSinceEpoch}')
            .onPostgresChanges(
              event: PostgresChangeEvent.all,
              schema: 'public',
              table: 'messages',
              filter: PostgresChangeFilter(
                type: PostgresChangeFilterType.eq,
                column: 'conversation_id',
                value: conversationId,
              ),
              callback: (_) => scheduleReload(),
            )
            .onPostgresChanges(
              event: PostgresChangeEvent.update,
              schema: 'public',
              table: 'conversation_members',
              filter: PostgresChangeFilter(
                type: PostgresChangeFilterType.eq,
                column: 'conversation_id',
                value: conversationId,
              ),
              callback: (_) => scheduleReload(),
            )
            .subscribe((status, error) {
          if (status == RealtimeSubscribeStatus.subscribed) scheduleReload();
        });
        reload();
      },
      onCancel: () async {
        debounce?.cancel();
        final currentChannel = channel;
        if (currentChannel != null) await _client.removeChannel(currentChannel);
      },
    );
    return controller.stream;
  }

  bool _isAtOrAfter(dynamic rawValue, DateTime messageTime) {
    if (rawValue is! String) return false;
    return !DateTime.parse(rawValue).toUtc().isBefore(messageTime.toUtc());
  }

  Future<void> sendTextMessage({
    required String conversationId,
    required String body,
    String? replyToId,
  }) async {
    final cleanBody = body.trim();
    if (cleanBody.isEmpty) return;
    await _client.from('messages').insert({
      'conversation_id': conversationId,
      'sender_id': _userId,
      'message_type': 'text',
      'body': cleanBody,
      'reply_to_id': replyToId,
    });
    unawaited(NotificationService.instance.notifyConversation(
      conversationId: conversationId,
    ));
  }

  Future<void> sendAttachment({
    required String conversationId,
    required Uint8List bytes,
    required String fileName,
    required String mimeType,
    required String messageType,
    String? caption,
  }) async {
    if (bytes.isEmpty || bytes.length > 20 * 1024 * 1024) {
      throw ArgumentError('O arquivo deve ter no máximo 20 MB.');
    }
    final safeName = fileName.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
    final path = '$conversationId/$_userId/${DateTime.now().microsecondsSinceEpoch}_$safeName';
    await _client.storage.from('chat-media').uploadBinary(
      path,
      bytes,
      fileOptions: FileOptions(contentType: mimeType, upsert: false),
    );
    try {
      await _client.from('messages').insert({
        'conversation_id': conversationId,
        'sender_id': _userId,
        'message_type': messageType,
        'body': caption?.trim(),
        'attachment_path': path,
        'attachment_name': safeName,
        'attachment_mime': mimeType,
        'attachment_size': bytes.length,
      });
      unawaited(NotificationService.instance.notifyConversation(
        conversationId: conversationId,
      ));
    } catch (_) {
      await _client.storage.from('chat-media').remove([path]);
      rethrow;
    }
  }

  Future<String> createAttachmentUrl(String path) async {
    return _client.storage.from('chat-media').createSignedUrl(path, 900);
  }

  Future<void> editMessage(String messageId, String body) async {
    final cleanBody = body.trim();
    if (cleanBody.isEmpty) return;
    await _client.from('messages').update({
      'body': cleanBody,
      'edited_at': DateTime.now().toUtc().toIso8601String(),
    }).eq('id', messageId);
  }

  Future<void> deleteMessage(String messageId) async {
    await _client.from('messages').update({
      'body': null,
      'deleted_at': DateTime.now().toUtc().toIso8601String(),
    }).eq('id', messageId);
  }

  Future<void> toggleReaction(String messageId, String emoji) async {
    final existing = await _client
        .from('message_reactions')
        .select('message_id')
        .eq('message_id', messageId)
        .eq('user_id', _userId)
        .eq('emoji', emoji)
        .maybeSingle();
    if (existing == null) {
      await _client.from('message_reactions').insert({
        'message_id': messageId,
        'user_id': _userId,
        'emoji': emoji,
      });
    } else {
      await _client
          .from('message_reactions')
          .delete()
          .eq('message_id', messageId)
          .eq('user_id', _userId)
          .eq('emoji', emoji);
    }
  }

  Future<String> createGroup({
    required String title,
    required List<String> memberIds,
  }) async {
    final result = await _client.rpc('create_group_conversation', params: {
      'group_title': title.trim(),
      'member_ids': memberIds,
    });
    return result.toString();
  }

  Future<void> setMuted(String conversationId, bool muted) async {
    await _client.from('conversation_members').update({
      'muted_until': muted
          ? DateTime.now().toUtc().add(const Duration(days: 3650)).toIso8601String()
          : null,
    }).eq('conversation_id', conversationId).eq('user_id', _userId);
  }

  Future<void> archiveConversation(String conversationId) async {
    await _client.from('conversation_members').update({
      'archived_at': DateTime.now().toUtc().toIso8601String(),
    }).eq('conversation_id', conversationId).eq('user_id', _userId);
  }

  Future<void> blockUser(String blockedUserId) async {
    await _client.from('blocked_users').upsert({
      'blocker_id': _userId,
      'blocked_id': blockedUserId,
    });
  }

  Future<String?> getOtherParticipantId(String conversationId) async {
    final rows = await _client
        .from('conversation_members')
        .select('user_id')
        .eq('conversation_id', conversationId)
        .neq('user_id', _userId)
        .limit(1);
    if (rows.isEmpty) return null;
    return rows.first['user_id'] as String?;
  }

  Future<void> reportConversation({
    required String conversationId,
    required String reason,
    String? details,
  }) async {
    final reportedUserId = await getOtherParticipantId(conversationId);
    await _client.from('user_reports').insert({
      'reporter_id': _userId,
      'reported_user_id': reportedUserId,
      'conversation_id': conversationId,
      'reason': reason,
      'details': details?.trim(),
    });
  }

  Future<void> markConversationRead(String conversationId) async {
    await _client
        .from('conversation_members')
        .update({'last_read_at': DateTime.now().toUtc().toIso8601String()})
        .eq('conversation_id', conversationId)
        .eq('user_id', _userId);
  }

  Future<void> markConversationDelivered(String conversationId) async {
    await _client
        .from('conversation_members')
        .update({'last_delivered_at': DateTime.now().toUtc().toIso8601String()})
        .eq('conversation_id', conversationId)
        .eq('user_id', _userId);
  }

  Future<List<UserProfile>> searchPeople(String term) async {
    final safeTerm = term
        .trim()
        .replaceAll(RegExp(r'[^a-zA-Z0-9À-ÿ _.\-]'), '');

    final dynamic data;
    if (safeTerm.isEmpty) {
      return const <UserProfile>[];
    } else {
      data = await _client
          .from('profiles')
          .select('id, full_name, username, avatar_url, status')
          .eq('status', 'active')
          .neq('id', _userId)
          .or(
            'full_name.ilike.%$safeTerm%,username.ilike.%$safeTerm%',
          )
          .order('full_name')
          .limit(30);
    }

    return (data as List<dynamic>)
        .cast<Map<String, dynamic>>()
        .map(UserProfile.fromMap)
        .toList(growable: false);
  }

  Future<List<UserProfile>> getContacts() async {
    final data = await _client.rpc('get_my_contacts');
    return (data as List<dynamic>)
        .cast<Map<String, dynamic>>()
        .map(UserProfile.fromMap)
        .toList(growable: false);
  }

  Future<void> addContact(String contactId) async {
    await _client.from('contacts').upsert({
      'owner_id': _userId,
      'contact_id': contactId,
    });
  }

  Future<String> startDirectConversation(String otherUserId) async {
    final result = await _client.rpc(
      'start_direct_conversation',
      params: {'other_user_id': otherUserId},
    );
    return result.toString();
  }


  Future<Map<String, dynamic>> getConversationDetails(
    String conversationId,
  ) async {
    final conversation = await _client
        .from('conversations')
        .select(
          'id, kind, title, description, avatar_url, created_by, created_at',
        )
        .eq('id', conversationId)
        .single();

    final memberRows = await _client
        .from('conversation_members')
        .select('user_id, role, joined_at')
        .eq('conversation_id', conversationId);
    final members = (memberRows as List<dynamic>)
        .cast<Map<String, dynamic>>();
    final memberIds =
        members.map((row) => row['user_id'] as String).toList(growable: false);

    final profileRows = memberIds.isEmpty
        ? const <Map<String, dynamic>>[]
        : (await _client
                .from('profiles')
                .select(
                  'id, full_name, username, avatar_url, about, last_seen_at, show_last_seen',
                )
                .inFilter('id', memberIds) as List<dynamic>)
            .cast<Map<String, dynamic>>();
    final profilesById = {
      for (final profile in profileRows) profile['id'] as String: profile,
    };
    final detailedMembers = members.map((member) {
      final profile = profilesById[member['user_id']] ??
          <String, dynamic>{'id': member['user_id']};
      return <String, dynamic>{...profile, ...member};
    }).toList(growable: false);

    String? contactId;
    String? alias;
    if (conversation['kind'] == 'direct') {
      for (final member in detailedMembers) {
        if (member['user_id'] != _userId) {
          contactId = member['user_id'] as String;
          break;
        }
      }
      if (contactId != null) {
        final contact = await _client
            .from('contacts')
            .select('alias')
            .eq('owner_id', _userId)
            .eq('contact_id', contactId)
            .maybeSingle();
        alias = contact?['alias'] as String?;
      }
    }

    return {
      'conversation': conversation,
      'members': detailedMembers,
      'contact_id': contactId,
      'alias': alias,
      'current_user_id': _userId,
    };
  }

  Future<void> updateContactAlias({
    required String contactId,
    required String? alias,
  }) async {
    final cleaned = alias?.trim();
    await _client.from('contacts').upsert({
      'owner_id': _userId,
      'contact_id': contactId,
      'alias': cleaned == null || cleaned.isEmpty ? null : cleaned,
    });
  }

  Future<void> updateGroupInfo({
    required String conversationId,
    required String title,
    required String description,
    required String? avatarUrl,
  }) async {
    await _client.rpc('update_group_info', params: {
      'target_conversation_id': conversationId,
      'group_title': title.trim(),
      'group_description': description.trim(),
      'group_avatar_url': avatarUrl ?? '',
    });
  }

  Future<String> uploadGroupAvatar({
    required String conversationId,
    required Uint8List bytes,
    required String mimeType,
  }) async {
    if (bytes.isEmpty || bytes.length > 8 * 1024 * 1024) {
      throw ArgumentError('A foto deve ter no máximo 8 MB.');
    }
    final extension = mimeType.toLowerCase().contains('png') ? 'png' : 'jpg';
    final path = '$_userId/groups/$conversationId.$extension';
    await _client.storage.from('avatars').uploadBinary(
      path,
      bytes,
      fileOptions: FileOptions(contentType: mimeType, upsert: true),
    );
    return _client.storage.from('avatars').getPublicUrl(path);
  }

  Future<int> addGroupMembers(
    String conversationId,
    List<String> userIds,
  ) async {
    if (userIds.isEmpty) return 0;
    final result = await _client.rpc('add_group_members', params: {
      'target_conversation_id': conversationId,
      'target_user_ids': userIds,
    });
    return (result as num?)?.toInt() ?? 0;
  }

  Future<void> removeGroupMember(
    String conversationId,
    String userId,
  ) =>
      _client.rpc('remove_group_member', params: {
        'target_conversation_id': conversationId,
        'target_user_id': userId,
      });

  Future<void> setGroupMemberAdmin(
    String conversationId,
    String userId,
    bool makeAdmin,
  ) =>
      _client.rpc('set_group_member_admin', params: {
        'target_conversation_id': conversationId,
        'target_user_id': userId,
        'make_admin': makeAdmin,
      });

  Future<void> leaveGroup(String conversationId) =>
      _client.rpc('leave_group', params: {
        'target_conversation_id': conversationId,
      });

  Future<List<ChatMessage>> getConversationMedia(String conversationId) async {
    final rows = await _client
        .from('messages')
        .select()
        .eq('conversation_id', conversationId)
        .not('attachment_path', 'is', null)
        .isFilter('deleted_at', null)
        .order('created_at', ascending: false)
        .limit(250);
    return (rows as List<dynamic>)
        .cast<Map<String, dynamic>>()
        .map(ChatMessage.fromMap)
        .toList(growable: false);
  }
}
