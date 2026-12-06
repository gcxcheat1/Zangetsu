import 'package:flutter/material.dart';

import '../../core/app_mode.dart';
import '../../core/di/injector.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text.dart';
import '../../l10n/l10n.dart';
import 'auth_cubit.dart';

/// Guest-only build: nothing in the app requires a cloud account any more.
/// Kept as a tiny compatibility shim for older call sites.
bool requireLogin(BuildContext context, {String? action}) => true;

Future<void> showForgotPasswordDialog(
  BuildContext context, {
  String? email,
}) async {
  // No password exists in a local guest build.
}

/// Friendly local-mode notice, shown by legacy call sites that used to open
/// the sign-in screen (e.g. a profile that still carries an old cloud lock).
class LoginScreen extends StatelessWidget {
  const LoginScreen({super.key});

  @override
  Widget build(BuildContext context) => const _LocalModeScreen();
}

class SignupScreen extends StatelessWidget {
  const SignupScreen({super.key});

  @override
  Widget build(BuildContext context) => const _LocalModeScreen();
}

class _LocalModeScreen extends StatelessWidget {
  const _LocalModeScreen();

  @override
  Widget build(BuildContext context) {
    final isTv = sl.isRegistered<AppMode>() && sl<AppMode>().isTv;
    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: AppBar(
        backgroundColor: AppColors.bg,
        title: Text(
          isTv ? 'Akatsuki' : context.l10n.guest,
          style: AppText.title,
        ),
      ),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.person_outline_rounded,
                size: 56,
                color: AppColors.textTertiary,
              ),
              const SizedBox(height: 16),
              Text(
                'Local guest mode — no account needed.',
                style: AppText.body,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                'Everything is saved on this device. Use Profiles to add '
                'as many people (including kids) as you like.',
                style: AppText.caption,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 24),
              TextButton(
                onPressed: () => Navigator.of(context).maybePop(),
                child: const Text('Back'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
