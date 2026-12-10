import 'package:dio/dio.dart';
import 'package:flutter/material.dart';

import 'theme/app_colors.dart';
import 'theme/app_text.dart';

/// Remote kill-switch backed by a plain-text status file (`on` / `off`).
/// When `off`, sources are prevented from loading and a blocking
/// "App is updating" dialog is shown on launch.
class AppStatusGate {
  AppStatusGate._();

  static const String statusUrl =
      'https://raw.githubusercontent.com/alvifps/status/refs/heads/main/stat';

  static bool? _cachedAllowed;
  static Future<bool>? _inFlight;

  static bool get isBlocked => _cachedAllowed == false;

  /// Returns `true` when the app is allowed to load sources (`on` or
  /// unreachable), or `false` when the remote status is `off`.
  static Future<bool> check({bool force = false}) {
    if (!force && _cachedAllowed != null) {
      return Future<bool>.value(_cachedAllowed!);
    }
    if (!force && _inFlight != null) return _inFlight!;

    final future = _fetchStatus();
    _inFlight = future;
    return future.whenComplete(() {
      if (identical(_inFlight, future)) _inFlight = null;
    });
  }

  static Future<bool> _fetchStatus() async {
    final dio = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 4),
        receiveTimeout: const Duration(seconds: 4),
        responseType: ResponseType.plain,
      ),
    );
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        final res = await dio.get<String>(statusUrl);
        final value = (res.data ?? '').trim().toLowerCase();
        final allowed = value == 'on';
        _cachedAllowed = allowed;
        return allowed;
      } on DioException {
        if (attempt == 1) {
          // Offline or unreachable: never block the user with an Update popup.
          _cachedAllowed = true;
          return true;
        }
      } catch (_) {
        if (attempt == 1) {
          _cachedAllowed = true;
          return true;
        }
      }
    }
    _cachedAllowed = true;
    return true;
  }
}

/// Blocking popup shown when [AppStatusGate.statusUrl] returns `off`.
Future<void> showAppUpdatingDialog(
  BuildContext context, {
  Future<void> Function()? onUnlocked,
}) async {
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _AppUpdatingDialog(onUnlocked: onUnlocked),
  );
}

class _AppUpdatingDialog extends StatefulWidget {
  const _AppUpdatingDialog({this.onUnlocked});

  final Future<void> Function()? onUnlocked;

  @override
  State<_AppUpdatingDialog> createState() => _AppUpdatingDialogState();
}

class _AppUpdatingDialogState extends State<_AppUpdatingDialog> {
  bool _checking = false;

  Future<void> _retry() async {
    if (_checking) return;
    setState(() => _checking = true);
    final allowed = await AppStatusGate.check(force: true);
    if (!mounted) return;
    if (allowed) {
      Navigator.of(context).pop();
      await widget.onUnlocked?.call();
      return;
    }
    setState(() => _checking = false);
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      child: Dialog(
        backgroundColor: AppColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 26, 24, 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 60,
                height: 60,
                decoration: BoxDecoration(
                  color: AppColors.accent.withValues(alpha: 0.14),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.system_update_rounded,
                  color: AppColors.accent,
                  size: 30,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'Update coming',
                style: AppText.title.copyWith(color: AppColors.textPrimary),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                'Please check back soon.',
                style: AppText.body.copyWith(color: AppColors.textSecondary),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: _checking ? null : _retry,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.accent,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: _checking
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Text('Retry'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
