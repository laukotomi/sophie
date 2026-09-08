import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:sophie/services/alerts.dart';
import 'package:sophie/services/storage.dart';

/// Shows a dialog explaining that alarms need the "full screen notifications"
/// system setting enabled manually, and remembers the user's choice so it is
/// never shown again regardless of which action they pick.
Future<void> showFullScreenIntentDialogIfNeeded(BuildContext context) async {
  if (kIsWeb) return;
  if (Storage.fullScreenIntentDialogDismissed) return;
  if (await Alerts.hasFullScreenIntentPermission()) return;
  if (!context.mounted) return;

  final openSettings = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Enable full-screen alarms'),
      content: const Text(
        'To make sure alarms show up even when your phone is locked, please '
        'enable "Full screen notifications" for Sophie in system settings. '
        'This has to be turned on manually, Android does not allow apps to '
        'request it directly.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: const Text('Not now'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(true),
          child: const Text('Open settings'),
        ),
      ],
    ),
  );

  await Storage.setFullScreenIntentDialogDismissed(true);
  if (openSettings == true) {
    await Alerts.openFullScreenIntentSettings();
  }
}
