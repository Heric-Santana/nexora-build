class UserProfile {
  const UserProfile({
    required this.id,
    required this.status,
    this.fullName,
    this.username,
    this.avatarUrl,
    this.about,
    this.lastSeenAt,
    this.showLastSeen = true,
  });

  final String id;
  final String status;
  final String? fullName;
  final String? username;
  final String? avatarUrl;
  final String? about;
  final DateTime? lastSeenAt;
  final bool showLastSeen;

  bool get isActive => status == 'active';

  String get displayName {
    final name = fullName?.trim();
    if (name != null && name.isNotEmpty) return name;
    final handle = username?.trim();
    if (handle != null && handle.isNotEmpty) return '@$handle';
    return 'Usuário Nexora';
  }

  factory UserProfile.fromMap(Map<String, dynamic> map) {
    return UserProfile(
      id: map['id'] as String,
      status: (map['status'] as String?) ?? 'pending',
      fullName: map['full_name'] as String?,
      username: map['username'] as String?,
      avatarUrl: map['avatar_url'] as String?,
      about: map['about'] as String?,
      lastSeenAt: map['last_seen_at'] == null
          ? null
          : DateTime.parse(map['last_seen_at'] as String).toLocal(),
      showLastSeen: (map['show_last_seen'] as bool?) ?? true,
    );
  }
}
