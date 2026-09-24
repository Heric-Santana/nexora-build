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

  Future<void> sendPhoneOtp({
    required String phone,
    required bool shouldCreateUser,
    String? fullName,
  }) async {
    await _client.auth.signInWithOtp(
      phone: phone,
      shouldCreateUser: shouldCreateUser,
      data: {
        if (fullName != null && fullName.trim().isNotEmpty)
          'full_name': fullName.trim(),
      },
    );
  }

  Future<void> verifyPhoneOtp({
    required String phone,
    required String token,
  }) async {
    await _client.auth.verifyOTP(
      type: OtpType.sms,
      phone: phone,
      token: token,
    );
  }

  Future<UserProfile> ensureMyProfile() async {
    final user = currentUser;
    if (user == null) throw StateError('Sessão não encontrada.');

    var row = await _client
        .from('profiles')
        .select('id, full_name, username, avatar_url, status')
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
          .select('id, full_name, username, avatar_url, status')
          .single();
    }

    return UserProfile.fromMap(row);
  }

  Future<UserProfile> updateMyProfile({
    required String fullName,
    required String username,
  }) async {
    final user = currentUser;
    if (user == null) throw StateError('Sessão não encontrada.');
    final row = await _client
        .from('profiles')
        .update({
          'full_name': fullName.trim(),
          'username': username.trim().toLowerCase(),
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        })
        .eq('id', user.id)
        .select('id, full_name, username, avatar_url, status')
        .single();
    return UserProfile.fromMap(row);
  }

  Future<void> signOut() => _client.auth.signOut();
}
