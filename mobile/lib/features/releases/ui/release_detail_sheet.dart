import 'package:cached_network_image/cached_network_image.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import '../../../core/deep_link_launcher.dart';
import '../models/release_item.dart';

class ReleaseDetailSheet extends StatelessWidget {
  const ReleaseDetailSheet({super.key, required this.item});

  final ReleaseItem item;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (item.posterUrl.isNotEmpty) ...[
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: CachedNetworkImage(
                      imageUrl: item.posterUrl,
                      width: 82,
                      height: 118,
                      fit: BoxFit.cover,
                      errorWidget: (_, __, ___) => const SizedBox.shrink(),
                    ),
                  ),
                  const SizedBox(width: 14),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: item.platform.brandColor,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              item.platform.label,
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w600,
                                fontSize: 12,
                              ),
                            ),
                          ),
                          Text(
                            '${item.typeLabel} • ${item.language}',
                            style: theme.textTheme.labelMedium,
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Text(item.title, style: theme.textTheme.headlineSmall),
                      const SizedBox(height: 4),
                      Text(
                        'Added ${item.relativeAddedLabel}',
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (item.synopsis.isNotEmpty) ...[
              const SizedBox(height: 14),
              Text(item.synopsis, style: theme.textTheme.bodyMedium),
            ],
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: () async {
                  final opened = await OttDeepLinkLauncher.openTitle(item);
                  if (!context.mounted) return;
                  if (!opened) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          'Could not open ${item.platform.label} on this device.',
                        ),
                      ),
                    );
                  }
                  Navigator.of(context).pop();
                },
                icon: const Icon(Icons.play_arrow_rounded),
                label: Text('Watch on ${item.platform.label}'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
