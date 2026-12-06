/// App-owned local user model. The app runs as a device-local guest, so this
/// is just the identity shown in the UI — no SDK types, no network.
class AuthUser {
  const AuthUser({
    required this.id,
    required this.name,
    required this.email,
    this.avatarPath,
  });

  final String id;
  final String name;
  final String email;
  final String? avatarPath;

  String get displayName => name.isNotEmpty ? name : email;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'email': email,
    'avatarPath': avatarPath,
  };

  factory AuthUser.fromJson(Map<String, dynamic> json) => AuthUser(
    id: json['id'] as String,
    name: json['name'] as String,
    email: json['email'] as String,
    avatarPath: json['avatarPath'] as String?,
  );
}
