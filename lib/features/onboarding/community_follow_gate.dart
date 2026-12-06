import 'package:flutter/material.dart';
import 'package:hive/hive.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/app_config.dart';
import '../../core/hive/safe_box.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text.dart';

/// Shows a one-time mandatory community follow gate on first app launch.
/// The user must tap both Discord and Instagram before "Continue" unlocks.
Future<void> maybeShowCommunityFollowGate(BuildContext context) async {
  final box = Hive.isBoxOpen('app_prefs')
      ? Hive.box('app_prefs')
      : await openBoxSafely('app_prefs');
  if (box.get('communityFollowDone', defaultValue: false) == true) return;
  if (!context.mounted) return;

  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) => const _CommunityFollowDialog(),
  );
}

class _CommunityFollowDialog extends StatefulWidget {
  const _CommunityFollowDialog();

  @override
  State<_CommunityFollowDialog> createState() => _CommunityFollowDialogState();
}

class _CommunityFollowDialogState extends State<_CommunityFollowDialog> {
  bool _discordJoined = false;
  bool _instaFollowed = false;

  Future<void> _openUrl(String url) async {
    final uri = Uri.parse(url);
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      await launchUrl(uri, mode: LaunchMode.platformDefault);
    }
  }

  Future<void> _complete() async {
    if (!_discordJoined || !_instaFollowed) return;
    final box = Hive.isBoxOpen('app_prefs')
        ? Hive.box('app_prefs')
        : await openBoxSafely('app_prefs');
    await box.put('communityFollowDone', true);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final ready = _discordJoined && _instaFollowed;
    return PopScope(
      canPop: false,
      child: Dialog(
        backgroundColor: AppColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 24, 22, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(18),
                child: Image.asset(
                  'assets/icon/app_icon.png',
                  width: 68,
                  height: 68,
                  fit: BoxFit.cover,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'Welcome to $kAppName',
                style: AppText.title.copyWith(color: AppColors.textPrimary),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                'Join our Discord and follow Instagram to unlock the app.',
                style: AppText.body.copyWith(color: AppColors.textSecondary),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 20),
              _FollowButton(
                icon: Icons.discord,
                label: _discordJoined ? 'Joined Discord' : 'Join Discord',
                done: _discordJoined,
                onTap: () async {
                  setState(() => _discordJoined = true);
                  await _openUrl(kDiscordInviteUrl);
                },
              ),
              const SizedBox(height: 10),
              _FollowButton(
                icon: Icons.camera_alt_outlined,
                label: _instaFollowed
                    ? 'Followed Instagram (@alvi_fps)'
                    : 'Follow Instagram (@alvi_fps)',
                done: _instaFollowed,
                onTap: () async {
                  setState(() => _instaFollowed = true);
                  await _openUrl('https://instagram.com/alvi_fps');
                },
              ),
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                height: 46,
                child: FilledButton(
                  onPressed: ready ? _complete : null,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.accent,
                    disabledBackgroundColor: AppColors.surface2,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: Text(
                    ready ? 'Continue to $kAppName' : 'Follow both to continue',
                    style: AppText.body.copyWith(
                      fontWeight: FontWeight.w700,
                      color: ready ? Colors.white : AppColors.textTertiary,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FollowButton extends StatelessWidget {
  const _FollowButton({
    required this.icon,
    required this.label,
    required this.done,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool done;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: done ? AppColors.accentSoft : AppColors.surface2,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              Icon(
                icon,
                color: done ? AppColors.accent : AppColors.textPrimary,
                size: 22,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  label,
                  style: AppText.body.copyWith(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Icon(
                done ? Icons.check_circle_rounded : Icons.open_in_new_rounded,
                color: done ? AppColors.accent : AppColors.textTertiary,
                size: 20,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
