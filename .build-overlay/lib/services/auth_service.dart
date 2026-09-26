import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/profile.dart';

export '../models/profile.dart';

class AuthService {
  AuthService({SupabaseClient? client})
      : _client = client ?? Supabase.instance.client;

  final SupabaseClient _client;

  User? get currentUser => _client.auth.currentUser;

  Future<void> signInWithEmail({
    required String email,
    required String password,
  }) async {
    await _client.auth.signInWithPassword(
      email: email.trim(),
      password: password,
    );
  }

  Future<bool> signUpWithEmail({
    required String email,
    required String password,
    required String fullName,
  }) async {
    final response = await _client.auth.signUp(
      email: email.trim(),
      password: password,
      data: {'full_name': fullName.trim()},
    );
    return response.session != null;
  }

  Future<UserProfile> ensureMyProfile() async {
    final user = currentUser;
    if (user == null) throw StateError('Sessão não encontrada.');

    var row = await _client
        .from('profiles')
        .select('id, full_name, username, avatar_url, status, about, last_seen_at, show_last_seen')
        .eq('id', user.id)
        .maybeSingle();

    if (row == null) {
      final metadataName = user.userMetadata?['full_name'] as String?;
      row = await _client
          .from('profiles')
          .upsert({
            'id': user.id,
            'full_name': metadataName,
            'status': 'active',
          })
          .select('id, full_name, username, avatar_url, status, about, last_seen_at, show_last_seen')
          .single();
    }

    return UserProfile.fromMap(row);
  }

  Future<UserProfile> updateMyProfile({
    required String fullName,
    required String username,
    String? about,
    bool? showLastSeen,
  }) async {
    final user = currentUser;
    if (user == null) throw StateError('Sessão não encontrada.');
    final row = await _client
        .from('profiles')
        .update({
          'full_name': fullName.trim(),
          'username': username.trim().toLowerCase(),
          if (about != null) 'about': about.trim(),
          if (showLastSeen != null) 'show_last_seen': showLastSeen,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        })
        .eq('id', user.id)
        .select('id, full_name, username, avatar_url, status, about, last_seen_at, show_last_seen')
        .single();
    return UserProfile.fromMap(row);
  }

  Future<void> signOut() => _client.auth.signOut();

  Future<UserProfile> updateAvatar({
    required Uint8List bytes,
    required String extension,
  }) async {
    final user = currentUser;
    if (user == null) throw StateError('Sessão não encontrada.');
    final safeExtension =
        const {'jpg', 'jpeg', 'png', 'webp'}.contains(extension.toLowerCase())
            ? extension.toLowerCase()
            : 'jpg';
    final path = '${user.id}/avatar.$safeExtension';
    final contentType = switch (safeExtension) {
      'png' => 'image/png',
      'webp' => 'image/webp',
      _ => 'image/jpeg',
    };
    await _client.storage.from('avatars').uploadBinary(
      path,
      bytes,
      fileOptions: FileOptions(
        upsert: true,
        contentType: contentType,
        cacheControl: '3600',
      ),
    );
    final publicUrl = _client.storage.from('avatars').getPublicUrl(path);
    final cacheBusted =
        '$publicUrl?v=${DateTime.now().millisecondsSinceEpoch}';
    final row = await _client
        .from('profiles')
        .update({
          'avatar_url': cacheBusted,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        })
        .eq('id', user.id)
        .select(
            'id, full_name, username, avatar_url, status, about, last_seen_at, show_last_seen')
        .single();
    return UserProfile.fromMap(row);
  }

  Future<void> deleteMyAccount() async {
    final response = await _client.functions.invoke('delete-account');
    if (response.status < 200 || response.status >= 300) {
      throw StateError('Não foi possível excluir a conta.');
    }
    await _client.auth.signOut(scope: SignOutScope.global);
  }

  Future<void> touchLastSeen() async {
    final user = currentUser;
    if (user == null) return;
    await _client.from('profiles').update({
      'last_seen_at': DateTime.now().toUtc().toIso8601String(),
    }).eq('id', user.id);
  }
}
