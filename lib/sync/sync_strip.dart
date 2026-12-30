import 'package:flutter/material.dart';

import '../backup/drive_screen.dart';
import '../l10n/lang.dart';
import '../state/app_state.dart';
import '../theme/app_colors.dart';
import '../widgets/glass.dart';
import 'drive_sync.dart';

/// Under the header when sync has stopped and will not start again by itself: the reason and one
/// button. (No internet for a while is no reason: sync carries on by itself then.)
class SyncStrip extends StatelessWidget {
  const SyncStrip({super.key});

  @override
  Widget build(BuildContext context) {
    final sync = DriveSync.of(AppScope.of(context));
    return ListenableBuilder(
      listenable: sync,
      builder: (context, _) {
        if (!sync.stopped) return const SizedBox.shrink();
        final color = AppColors.negative(context);
        final signIn = sync.problem == SyncOutcome.needsSignIn;
        return Padding(
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
          child: SoftCard(
            padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
            child: Row(
              children: [
                Icon(Icons.sync_problem_rounded, color: color, size: 22),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tr('সিঙ্ক থেমে আছে', 'Sync has stopped'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5, color: color),
                      ),
                      Text(
                        sync.lastError!,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12.5, height: 1.35),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                TextButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      // Signing in or trying again starts at once there.
                      builder: (_) => DriveScreen(resume: sync.problem == SyncOutcome.tooNew ? null : 'sync_now'),
                    ),
                  ),
                  child: Text(
                    signIn
                        ? tr('লগইন করুন', 'Sign in')
                        : sync.problem == SyncOutcome.tooNew
                        ? tr('দেখুন', 'Details')
                        : tr('আবার চেষ্টা', 'Try again'),
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
