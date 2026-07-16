import 'dart:io';

import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../services/app_share_info.dart';
import '../services/streak_achievements_service.dart';

class StreakAchievementSheet extends StatefulWidget {
  final StreakAchievement achievement;

  const StreakAchievementSheet({super.key, required this.achievement});

  @override
  State<StreakAchievementSheet> createState() => _StreakAchievementSheetState();

  static void show(BuildContext context, StreakAchievement achievement) {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => StreakAchievementSheet(achievement: achievement),
    );
  }
}

class _StreakAchievementSheetState extends State<StreakAchievementSheet> {
  final GlobalKey _badgeKey = GlobalKey();
  bool _sharing = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = widget.achievement.badgeColors;

    final screenHeight = MediaQuery.of(context).size.height;

    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: SizedBox(
        height: screenHeight * 0.75,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              margin: const EdgeInsets.only(top: 12),
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.3),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 16),
            Flexible(
              child: RepaintBoundary(
                key: _badgeKey,
                child: _BadgeCard(
                  achievement: widget.achievement,
                  colors: c,
                ),
              ),
            ),
            const SizedBox(height: 20),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                FilledButton.icon(
                  icon: _sharing
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.share_rounded),
                  label: Text(_sharing ? 'Sharing...' : 'Share Image'),
                  onPressed: _sharing ? null : () => _shareImage(context),
                ),
                const SizedBox(width: 12),
                OutlinedButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Dismiss'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            TextButton.icon(
              icon: const Icon(Icons.text_fields, size: 16),
              label: const Text('Share as text'),
              onPressed: () => _shareText(),
            ),
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
  }

  void _shareText() {
    SharePlus.instance.share(
      ShareParams(
        text: AppShareInfo.withDownloadLink(
          'I just unlocked "${widget.achievement.title}" in Advent Study Hub! 🎉\n\n'
          '${widget.achievement.description}',
        ),
      ),
    );
  }

  Future<void> _shareImage(BuildContext context) async {
    setState(() => _sharing = true);
    try {
      final boundary = _badgeKey.currentContext?.findRenderObject()
          as RenderRepaintBoundary?;
      if (boundary == null) return;

      final image = await boundary.toImage(pixelRatio: 3.0);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      if (byteData == null) return;

      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/badge_${widget.achievement.id}.png');
      await file.writeAsBytes(byteData.buffer.asUint8List());

      await SharePlus.instance.share(
        ShareParams(
          text: AppShareInfo.withDownloadLink(
            'I just unlocked "${widget.achievement.title}" in Advent Study Hub! 🎉',
          ),
          files: [XFile(file.path)],
        ),
      );
    } catch (e) {
      debugPrint('Badge share failed: $e');
      _shareText();
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }
}

class _BadgeCard extends StatelessWidget {
  final StreakAchievement achievement;
  final StreakBadgeColors colors;

  const _BadgeCard({required this.achievement, required this.colors});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Container(
      width: 280,
      padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 20),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [colors.dark, colors.primary, colors.primary],
        ),
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: colors.dark.withValues(alpha: 0.4),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(
              color: colors.light.withValues(alpha: 0.25),
              shape: BoxShape.circle,
            ),
            child: Center(
              child: Text(
                achievement.iconAsset,
                style: const TextStyle(fontSize: 32),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'Achievement Unlocked!',
            style: theme.textTheme.labelLarge?.copyWith(
              color: colors.light.withValues(alpha: 0.85),
              letterSpacing: 1.2,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            achievement.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w800,
              color: Colors.white,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 4),
          Text(
            achievement.description,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.light.withValues(alpha: 0.9),
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 14),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Image.asset(
                AppShareInfo.appIconAsset,
                width: 20,
                height: 20,
                errorBuilder: (_, __, ___) =>
                    Icon(Icons.church, color: Colors.white70, size: 20),
              ),
              const SizedBox(width: 6),
              Text(
                AppShareInfo.appName,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: colors.light.withValues(alpha: 0.85),
                  letterSpacing: 0.5,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
