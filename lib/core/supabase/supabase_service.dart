/// Legacy shim kept so the local stores' constructor shapes stay stable.
///
/// The app is guest-only: there is no cloud backend and no session, so this
/// always reports "not signed in". Remote stores below are inert no-ops.
class SupabaseService {
  String? currentUserId() => null;
}

final SupabaseService localOnlyService = SupabaseService();
