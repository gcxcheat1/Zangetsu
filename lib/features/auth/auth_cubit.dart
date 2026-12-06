import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:hive/hive.dart';

import '../../core/hive/safe_box.dart';
import '../../core/supabase/auth_user.dart';

enum AuthStatus { unknown, authenticated, unauthenticated }

/// Auth view-state. The app is guest-only now: [user] is the device-local
/// guest identity, created on first launch and cached in Hive.
class AuthState extends Equatable {
  const AuthState({
    this.status = AuthStatus.unknown,
    this.user,
    this.avatarUrl,
    this.busy = false,
    this.error,
    this.needsReconnect = false,
  });

  final AuthStatus status;
  final AuthUser? user;
  final String? avatarUrl;
  final bool busy;
  final bool needsReconnect;
  final String? error;

  bool get isLoggedIn => status == AuthStatus.authenticated && user != null;
  String get displayName =>
      user?.name.isNotEmpty == true ? user!.name : (user?.email ?? '');

  AuthState copyWith({
    AuthStatus? status,
    AuthUser? Function()? user,
    String? Function()? avatarUrl,
    bool? busy,
    String? Function()? error,
    bool? needsReconnect,
  }) => AuthState(
    status: status ?? this.status,
    user: user != null ? user() : this.user,
    avatarUrl: avatarUrl != null ? avatarUrl() : this.avatarUrl,
    busy: busy ?? this.busy,
    error: error != null ? error() : this.error,
    needsReconnect: needsReconnect ?? this.needsReconnect,
  );

  @override
  List<Object?> get props => [status, user?.id, user?.name, avatarUrl, busy, error, needsReconnect];
}

/// Device-local guest session. There is no sign-in, no server call and no
/// session to restore — the guest identity is created once and kept in Hive.
///
/// Profiles (ViewerProfileStore) are the "accounts": any number can be added,
/// including kids profiles, and everything is stored locally.
class AuthCubit extends Cubit<AuthState> {
  AuthCubit() : super(const AuthState());

  static const String cacheBoxName = 'auth_cache';
  static const String _userKey = 'guest_user';
  static const String guestId = '__device_guest__';
  static const AuthUser _defaultGuest = AuthUser(
    id: guestId,
    name: 'Guest',
    email: '',
  );

  bool get hasLiveSession => state.isLoggedIn;

  Future<bool> ensureFreshSession() async => true;

  Future<void> revalidateIfFlagged({bool force = false}) async {
    if (!state.isLoggedIn) await restore();
  }

  Future<void> restore() async {
    AuthUser user = _defaultGuest;
    try {
      if (Hive.isBoxOpen(cacheBoxName)) {
        final raw = Hive.box(cacheBoxName).get(_userKey);
        if (raw is Map) {
          user = AuthUser.fromJson(Map<String, dynamic>.from(raw));
        }
      }
    } catch (_) {
      // A corrupt cached identity just falls back to the default guest.
    }
    emit(
      AuthState(
        status: AuthStatus.authenticated,
        user: user,
        avatarUrl: user.avatarPath,
      ),
    );
  }

  Future<bool> login(String email, String password) async {
    await restore();
    return true;
  }

  Future<bool> signUp(String name, String email, String password) async {
    await updateName(name);
    return true;
  }

  Future<bool> adoptCurrentSession() async {
    await restore();
    return true;
  }

  Future<bool> reconnect(String password) async {
    await restore();
    return true;
  }

  Future<String?> sendRecovery(String email) async => null;

  Future<void> logout() async {
    // No account to sign out of — stay the same local guest so nothing is lost.
    await restore();
  }

  Future<bool> updateName(String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return false;
    final current = state.user ?? _defaultGuest;
    final updated = AuthUser(
      id: current.id,
      name: trimmed,
      email: current.email,
      avatarPath: current.avatarPath,
    );
    await _cache(updated);
    emit(state.copyWith(user: () => updated));
    return true;
  }

  Future<bool> updateAvatar(String path) async {
    final current = state.user ?? _defaultGuest;
    final updated = AuthUser(
      id: current.id,
      name: current.name,
      email: current.email,
      avatarPath: path.isEmpty ? null : path,
    );
    await _cache(updated);
    emit(state.copyWith(user: () => updated, avatarUrl: () => updated.avatarPath));
    return true;
  }

  Future<void> _cache(AuthUser user) async {
    try {
      final box = Hive.isBoxOpen(cacheBoxName)
          ? Hive.box(cacheBoxName)
          : await openBoxSafely(cacheBoxName);
      await box.put(_userKey, user.toJson());
    } catch (_) {}
  }
}
