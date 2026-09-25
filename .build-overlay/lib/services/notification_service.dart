import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class NotificationService {
  NotificationService._();

  static final instance = NotificationService._();

  StreamSubscription<String>? _tokenSubscription;
  StreamSubscription<RemoteMessage>? _messageSubscription;

  Future<void> initialize() async {
    _messageSubscription ??= FirebaseMessaging.onMessage.listen((message) {
      // A lista de conversas já é atualizada em tempo real. Esta escuta mantém
      // o FCM ativo no primeiro plano sem duplicar a notificação do sistema.
    });
  }

  Future<bool> syncForSignedInUser({bool requestPermission = false}) async {
    if (Supabase.instance.client.auth.currentUser == null) {
      return false;
    }

    final prefs = await SharedPreferences.getInstance();
    if (!(prefs.getBool('notifications') ?? true)) return false;

    final messaging = FirebaseMessaging.instance;
    if (requestPermission) {
      final settings = await messaging.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );
      if (settings.authorizationStatus == AuthorizationStatus.denied) {
        return false;
      }
    }

    final token = await messaging.getToken();
    if (token == null || token.isEmpty) return false;
    await _saveToken(token);
    _tokenSubscription ??= messaging.onTokenRefresh.listen(_saveToken);
    return true;
  }

  Future<void> _saveToken(String token) async {
    final user = Supabase.instance.client.auth.currentUser;
    if (user == null) return;
    await Supabase.instance.client.from('push_tokens').upsert({
      'token': token,
      'user_id': user.id,
      'platform': 'android',
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    });
  }

  Future<void> disableForCurrentDevice() async {
    final messaging = FirebaseMessaging.instance;
    final token = await messaging.getToken();
    if (token != null && Supabase.instance.client.auth.currentUser != null) {
      await Supabase.instance.client
          .from('push_tokens')
          .delete()
          .eq('token', token);
    }
    await messaging.deleteToken();
    await _tokenSubscription?.cancel();
    _tokenSubscription = null;
  }

  Future<void> clearLocalRegistration() async {
    await _tokenSubscription?.cancel();
    _tokenSubscription = null;
  }

  Future<void> notifyConversation({
    required String conversationId,
    required String preview,
    required String messageType,
  }) async {
    try {
      await Supabase.instance.client.functions.invoke(
        'send-message-notification',
        body: {
          'conversation_id': conversationId,
          'preview': preview,
          'message_type': messageType,
        },
      );
    } catch (_) {
      // A mensagem já foi salva. Falha de push nunca deve impedir a conversa.
    }
  }
}
