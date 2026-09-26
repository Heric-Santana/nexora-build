import 'dart:async';
import 'dart:typed_data';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _messagesChannel = AndroidNotificationChannel(
  'nexora_messages',
  'Mensagens',
  description: 'Novas mensagens recebidas na Nexora',
  importance: Importance.high,
  playSound: true,
  enableVibration: true,
);

const _callsChannel = AndroidNotificationChannel(
  'nexora_calls',
  'Chamadas',
  description: 'Chamadas de áudio e vídeo da Nexora',
  importance: Importance.max,
  playSound: true,
  enableVibration: true,
);

final FlutterLocalNotificationsPlugin _localNotifications =
    FlutterLocalNotificationsPlugin();

bool _localNotificationsReady = false;

int _stableNotificationId(String value) {
  var hash = 0;
  for (final codeUnit in value.codeUnits) {
    hash = ((hash * 31) + codeUnit) & 0x7fffffff;
  }
  return hash;
}

Future<void> initializeLocalNotifications() async {
  if (_localNotificationsReady) return;
  const settings = InitializationSettings(
    android: AndroidInitializationSettings('@mipmap/ic_launcher'),
  );
  await _localNotifications.initialize(settings: settings);
  final android = _localNotifications.resolvePlatformSpecificImplementation<
      AndroidFlutterLocalNotificationsPlugin>();
  await android?.createNotificationChannel(_messagesChannel);
  await android?.createNotificationChannel(_callsChannel);
  _localNotificationsReady = true;
}

Future<void> handleRemoteNotification(RemoteMessage message) async {
  await initializeLocalNotifications();
  final type = message.data['type'];
  final callId = message.data['call_id'] ?? message.messageId ?? 'nexora-call';

  if (type == 'call_ended') {
    await _localNotifications.cancel(id: _stableNotificationId(callId));
    return;
  }

  if (type == 'incoming_call') {
    final caller = message.data['caller_name']?.trim().isNotEmpty == true
        ? message.data['caller_name']!
        : 'Contato Nexora';
    final video = message.data['kind'] == 'video';
    await _localNotifications.show(
      id: _stableNotificationId(callId),
      title: caller,
      body: video ? 'Videochamada recebida' : 'Chamada de voz recebida',
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          _callsChannel.id,
          _callsChannel.name,
          channelDescription: _callsChannel.description,
          importance: Importance.max,
          priority: Priority.max,
          category: AndroidNotificationCategory.call,
          visibility: NotificationVisibility.public,
          fullScreenIntent: true,
          ongoing: true,
          autoCancel: false,
          playSound: true,
          enableVibration: true,
          timeoutAfter: 60000,
          additionalFlags: Int32List.fromList(<int>[4]),
        ),
      ),
      payload: 'call:$callId',
    );
    return;
  }

  final notification = message.notification;
  await _localNotifications.show(
    id: _stableNotificationId(
      message.messageId ?? DateTime.now().toIso8601String(),
    ),
    title: notification?.title ?? 'Nexora',
    body: notification?.body ?? 'Você recebeu uma nova mensagem',
    notificationDetails: NotificationDetails(
      android: AndroidNotificationDetails(
        _messagesChannel.id,
        _messagesChannel.name,
        channelDescription: _messagesChannel.description,
        importance: Importance.high,
        priority: Priority.high,
        category: AndroidNotificationCategory.message,
        playSound: true,
        enableVibration: true,
      ),
    ),
  );
}

class NotificationService {
  NotificationService._();

  static final instance = NotificationService._();

  StreamSubscription<String>? _tokenSubscription;
  StreamSubscription<RemoteMessage>? _messageSubscription;

  Future<void> initialize() async {
    await initializeLocalNotifications();
    _messageSubscription ??=
        FirebaseMessaging.onMessage.listen(handleRemoteNotification);
  }

  Future<bool> syncForSignedInUser({bool requestPermission = false}) async {
    if (Supabase.instance.client.auth.currentUser == null) return false;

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
      final android = _localNotifications.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      await android?.requestNotificationsPermission();
      await android?.requestFullScreenIntentPermission();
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

  Future<void> cancelCallNotification(String callId) async {
    await initializeLocalNotifications();
    await _localNotifications.cancel(id: _stableNotificationId(callId));
  }

  Future<void> notifyConversation({required String conversationId}) async {
    try {
      await Supabase.instance.client.functions.invoke(
        'send-message-notification',
        body: {'conversation_id': conversationId},
      );
    } catch (_) {
      // A mensagem já foi salva. Falha de push nunca deve impedir a conversa.
    }
  }
}
