import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:cached_network_image/cached_network_image.dart';

import '../theme/app_theme.dart';
import '../theme/app_colors.dart';

class AppGridSpecs {
  static const double contentCardAspectRatio = 0.68;
  static const double contentCardMiniAspectRatio = 0.66;
}

class AppSectionHeader extends StatelessWidget {
  final String title;
  final IconData? icon;
  final VoidCallback? onSeeAll;
  final String seeAllLabel;

  const AppSectionHeader({
    super.key,
    required this.title,
    this.icon,
    this.onSeeAll,
    this.seeAllLabel = 'See All',
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final titleColor = colorScheme.primary;

    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppTokens.spaceLg,
        vertical: AppTokens.spaceSm,
      ),
      child: Row(
        children: [
          if (icon != null) ...[
            Icon(icon, size: 20, color: titleColor),
            const SizedBox(width: AppTokens.spaceSm),
          ],
          Expanded(
            child: Text(
              title.toUpperCase(),
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: titleColor,
                letterSpacing: 1.1,
              ),
            ),
          ),
          if (onSeeAll != null)
            TextButton.icon(
              onPressed: onSeeAll,
              style: TextButton.styleFrom(
                foregroundColor: AppTokens.accentGoldFor(Theme.of(context).brightness),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              ),
              iconAlignment: IconAlignment.end,
              icon: const Icon(Icons.chevron_right, size: 18),
              label: Text(
                seeAllLabel,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
        ],
      ),
    );
  }
}

class AppEmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final String? ctaLabel;
  final VoidCallback? onPressed;
  final bool compact;

  const AppEmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    this.ctaLabel,
    this.onPressed,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppTokens.spaceLg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: compact ? 52 : 68,
              height: compact ? 52 : 68,
              decoration: BoxDecoration(
                color: colorScheme.primary.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(AppTokens.radiusLg),
              ),
              child: Icon(
                icon,
                size: compact ? 24 : 30,
                color: colorScheme.primary,
              ),
            ),
            const SizedBox(height: AppTokens.spaceMd),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: compact ? 16 : 18,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: AppTokens.spaceXs),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: colorScheme.onSurfaceVariant,
                height: 1.4,
              ),
            ),
            if (ctaLabel != null && onPressed != null) ...[
              const SizedBox(height: AppTokens.spaceMd),
              FilledButton.icon(
                onPressed: onPressed,
                icon: const Icon(Icons.refresh),
                label: Text(ctaLabel!),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class AppContentAttribution extends StatelessWidget {
  final String text;
  final EdgeInsetsGeometry padding;
  final bool compact;

  const AppContentAttribution({
    super.key,
    this.text =
        'Content © General Conference of Seventh-day Adventists, Adventech, and Ellen G. White Estate. Used with attribution to the respective rights holders.',
    this.padding = const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: padding,
      child: Container(
        width: double.infinity,
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 12 : 14,
          vertical: compact ? 9 : 11,
        ),
        decoration: BoxDecoration(
          color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.55),
          borderRadius: BorderRadius.circular(AppTokens.radiusMd),
          border: Border.all(
            color: colorScheme.outlineVariant.withValues(alpha: 0.65),
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              Icons.copyright_rounded,
              size: compact ? 14 : 16,
              color: colorScheme.onSurfaceVariant,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                text,
                style: TextStyle(
                  fontSize: compact ? 11 : 12,
                  height: 1.35,
                  color: colorScheme.onSurfaceVariant,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

AppBar buildStandardAppBar({
  required BuildContext context,
  required Widget title,
  List<Widget>? actions,
  Widget? leading,
  bool centerTitle = true,
  PreferredSizeWidget? bottom,
  Color? backgroundColor,
  Color? foregroundColor,
  bool useSystemOverlayStyle = true,
}) {
  final theme = Theme.of(context);
  final bg =
      backgroundColor ??
      theme.appBarTheme.backgroundColor ??
      theme.colorScheme.primary;
  final fg =
      foregroundColor ??
      (ThemeData.estimateBrightnessForColor(bg) == Brightness.dark
          ? Colors.white
          : Colors.black);

  final appBar = AppBar(
    title: title,
    centerTitle: centerTitle,
    elevation: 0,
    backgroundColor: bg,
    foregroundColor: fg,
    actions: actions,
    leading: leading,
    bottom: bottom,
    systemOverlayStyle: useSystemOverlayStyle
        ? SystemUiOverlayStyle(
            statusBarColor: bg,
            statusBarBrightness: ThemeData.estimateBrightnessForColor(bg),
            statusBarIconBrightness:
                ThemeData.estimateBrightnessForColor(bg) == Brightness.dark
                ? Brightness.light
                : Brightness.dark,
          )
        : null,
  );
  return appBar;
}

class AppMatchBadge extends StatelessWidget {
  final int count;
  final String? label;

  const AppMatchBadge({super.key, required this.count, this.label});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final appColors = Theme.of(context).extension<AppColors>();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: isDark
            ? appColors!.accent.withValues(alpha: 0.95)
            : colorScheme.primary.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        label == null ? "${count}x" : "${count}x ${label!}",
        style: TextStyle(
          fontWeight: FontWeight.w700,
          fontSize: 12,
          color: isDark ? Colors.white : colorScheme.primary,
        ),
      ),
    );
  }
}

class AppNetworkCoverImage extends StatelessWidget {
  final String imageUrl;
  final BorderRadius borderRadius;
  final BoxFit fit;
  final Alignment alignment;
  final Widget? fallback;

  const AppNetworkCoverImage({
    super.key,
    required this.imageUrl,
    this.borderRadius = const BorderRadius.all(
      Radius.circular(AppTokens.radiusMd),
    ),
    this.fit = BoxFit.cover,
    this.alignment = Alignment.center,
    this.fallback,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final defaultFallback = Container(
      color: isDark ? const Color(0xFF1C2230) : const Color(0xFFE9ECF3),
      alignment: Alignment.center,
      child: Icon(
        Icons.broken_image_outlined,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    );

    return ClipRRect(
      borderRadius: borderRadius,
      child: CachedNetworkImage(
        imageUrl: imageUrl,
        fit: fit,
        alignment: alignment,
        memCacheHeight: 1400,
        fadeInDuration: const Duration(milliseconds: 220),
        placeholderFadeInDuration: const Duration(milliseconds: 120),
        placeholder: (_, __) => Container(
          color: isDark ? const Color(0xFF1C2230) : const Color(0xFFE9ECF3),
          child: Center(
            child: Icon(
              Icons.photo_outlined,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        errorWidget: (_, __, ___) => fallback ?? defaultFallback,
      ),
    );
  }
}

Future<T?> showAppBottomSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool isScrollControlled = false,
}) {
  final theme = Theme.of(context);
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: isScrollControlled,
    backgroundColor: theme.colorScheme.surface,
    showDragHandle: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(AppTokens.radiusLg),
      ),
    ),
    builder: builder,
  );
}
