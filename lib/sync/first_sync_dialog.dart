import 'package:flutter/material.dart';

import '../l10n/lang.dart';
import '../platform/platform.dart';
import 'drive_sync.dart';

/// Both this device and Drive already have different entries.
Future<FirstSyncChoice?> askFirstSync(BuildContext context, FirstSyncCounts n) {
  final where = isWeb
      ? tr('এখানে (ওয়েব ভার্সনে)', 'This web version')
      : isDesktop
      ? tr('এই কম্পিউটারে', 'This computer')
      : tr('এই ফোনে', 'This phone');
  final style = Theme.of(context).textTheme.bodyMedium?.copyWith(height: 1.45);
  return showDialog<FirstSyncChoice>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(tr('দুই জায়গাতেই হিসাব আছে', 'Both have entries')),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              tr(
                '$where ${nd(n.here)}টি, Drive-এ (অন্য ডিভাইস থেকে) ${nd(n.there)}টি।',
                '$where has ${n.here} and Drive (from your other device) has ${n.there}.',
              ),
              style: style,
            ),
            if (n.same > 0) ...[
              const SizedBox(height: 8),
              Text(
                tr(
                  'এর মধ্যে ${nd(n.same)}টি দুই জায়গাতেই হুবহু এক।',
                  '${n.same} of them ${n.same == 1 ? 'is' : 'are'} exactly the same on both.',
                ),
                style: style?.copyWith(fontWeight: FontWeight.w700),
              ),
            ],
            const SizedBox(height: 18),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, FirstSyncChoice.combine),
              child: Text(
                n.same > 0
                    ? tr('মিলিয়ে নিন, একরকমগুলো একবার', 'Combine, same ones once')
                    : tr('দুটো মিলিয়ে নিন', 'Combine both'),
              ),
            ),
            const SizedBox(height: 8),
            if (n.same > 0) ...[
              OutlinedButton(
                onPressed: () => Navigator.pop(ctx, FirstSyncChoice.keepAll),
                child: Text(tr('মিলিয়ে নিন, সব রাখুন', 'Combine, keep every one')),
              ),
              const SizedBox(height: 8),
            ],
            OutlinedButton(
              onPressed: () => Navigator.pop(ctx, FirstSyncChoice.useDrive),
              child: Text(tr('শুধু Drive-এরটা রাখুন', 'Use only Drive\'s data')),
            ),
            const SizedBox(height: 10),
            Text(
              tr(
                'শুধু Drive-এরটা রাখলে এখানকার হিসাব ৩০ দিন ট্রাশে থাকবে। অন্য ডিভাইসে কিছু মুছবে না।',
                'With only Drive\'s data, the entries here stay in the Trash for 30 days. Nothing is deleted on your other device.',
              ),
              style: Theme.of(
                ctx,
              ).textTheme.bodySmall?.copyWith(color: Theme.of(ctx).colorScheme.onSurfaceVariant, height: 1.4),
            ),
          ],
        ),
      ),
      scrollable: true,
      actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('বাতিল', 'Cancel')))],
    ),
  );
}
