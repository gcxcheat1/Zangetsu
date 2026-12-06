class ProfileLockException implements Exception {
  const ProfileLockException(this.code, {this.retryAfter});
  final String code;
  final int? retryAfter;

  String get message => switch (code) {
    'biometric_cancelled' =>
      'Fingerprint was not enabled. Try again or cancel.',
    'invalid_pin' => 'Choose a 4 or 6 digit PIN.',
    'verification_failed' => 'Incorrect PIN or recovery code.',
    'rate_limited' => 'Too many attempts. Please try again later.',
    'sign_in_required' => 'Sign in to use a synced profile lock.',
    'online_required' =>
      'Connect to the internet to check this profile’s lock.',
    'offline_pin_unavailable' =>
      'Connect once and unlock this profile with its PIN to enable offline access on this device.',
    'device_limit' =>
      'Too many fingerprint devices. Change the PIN to reset them.',
    'profile_not_found' => 'This profile is no longer available.',
    'profile_locked' =>
      'Unlock every locked profile before accessing a full backup.',
    'backup_other_account' =>
      'This device has profile data from another account. A full backup cannot verify that account’s locks.',
    _ => 'Could not check the profile lock. Please try again.',
  };
  @override
  String toString() => 'ProfileLockException($code)';
}

abstract interface class ProfileLockRemote {
  Future<Map<String, dynamic>> request(
    String action, {
    String? profileId,
    String? pin,
    String? newPin,
    String? secret,
  });
}
