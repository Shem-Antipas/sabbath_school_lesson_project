import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../providers/theme_provider.dart';
import '../providers/settings_provider.dart'; // ✅ Providers are loaded from here
import '../providers/data_providers.dart';
import '../screens/all_highlights_screen.dart';
import '../services/app_share_info.dart';
import '../services/notification_service.dart';
import '../services/sync_service.dart';
import '../services/cloud_backup_service.dart';
import '../theme/app_theme.dart';
import '../theme/app_colors.dart';

Color _settingsAccentColor(BuildContext context) {
  final appColors = Theme.of(context).extension<AppColors>();
  final isDark = Theme.of(context).brightness == Brightness.dark;
  if (isDark) {
    return appColors?.textPrimary ?? Colors.white;
  }
  return appColors?.accent ??
      AppTokens.interactiveBlue(Theme.of(context).brightness);
}

Color _settingsSelectedColor(BuildContext context, WidgetRef ref) {
  final isWarm = ref.watch(isWarmProvider);
  if (isWarm) {
    return AppColors.warm.accent;
  }
  return AppTokens.interactiveBlueStrong(Theme.of(context).brightness);
}

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Watch providers (from settings_provider.dart)
    final keepScreenOn = ref.watch(keepScreenOnProvider);
    final currentTheme = ref.watch(themeProvider);
    final reminderEnabled = ref.watch(reminderEnabledProvider);
    final reminderTime = ref.watch(reminderTimeProvider);
    final currentLang = ref.watch(languageProvider);

    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDarkMode = theme.brightness == Brightness.dark;
    final isWarm = ref.watch(isWarmProvider);
    final appColors = Theme.of(context).extension<AppColors>();

    Future<void> setReminderEnabled(bool val) async {
      await ref.read(reminderEnabledProvider.notifier).setEnabled(val);

      final notifService = NotificationService();

      if (val) {
        final granted = await notifService.requestPermissions();

        if (granted) {
          if (context.mounted) {
            ScaffoldMessenger.of(context)
              ..clearSnackBars()
              ..showSnackBar(
                SnackBar(
                  content: Text(
                    "Reminder time saved for ${reminderTime.format(context)}. Scheduling...",
                  ),
                ),
              );
          }

          bool schedulingTimedOut = false;
          await notifService
              .scheduleDailyLessonReminderQueue(
                time: reminderTime,
                allowNearPastTrigger: true,
                language: currentLang,
              )
              .timeout(
                const Duration(seconds: 8),
                onTimeout: () => schedulingTimedOut = true,
              );

          if (schedulingTimedOut) {
            if (context.mounted) {
              ScaffoldMessenger.of(context)
                ..clearSnackBars()
                ..showSnackBar(
                  SnackBar(
                    content: Text(
                      "Still finishing setup for ${reminderTime.format(context)} — "
                      "it'll be ready shortly. Check Settings again in a moment.",
                    ),
                  ),
                );
            }
            return;
          }

          final canExact = await notifService.canScheduleExactAlarms();
          final scheduled = await notifService.isDailyReminderScheduled();
          if (!scheduled) {
            await ref.read(reminderEnabledProvider.notifier).setEnabled(false);
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text(
                    "Reminder could not be scheduled on this device.",
                  ),
                  backgroundColor: Colors.red,
                ),
              );
            }
            return;
          }

          if (context.mounted) {
            ScaffoldMessenger.of(context)
              ..clearSnackBars()
              ..showSnackBar(
                SnackBar(
                  content: Text(
                    canExact
                        ? "Reminder set for ${reminderTime.format(context)}"
                        : "Reminder set for ${reminderTime.format(context)} (inexact mode on this device)",
                  ),
                ),
              );
          }
        } else {
          await ref.read(reminderEnabledProvider.notifier).setEnabled(false);
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text(
                  "Permission denied. Please enable notifications.",
                ),
                backgroundColor: Colors.red,
              ),
            );
          }
        }
      } else {
        await notifService.cancelDailyLessonReminderQueue();
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text("Daily reminder turned off")),
          );
        }
      }
    }

    Future<void> pickReminderTime() async {
      if (!reminderEnabled) return;

      final picked = await showTimePicker(
        context: context,
        initialTime: reminderTime,
      );

      if (picked != null && picked != reminderTime) {
        await ref.read(reminderTimeProvider.notifier).setTime(picked);

        final notifService = NotificationService();
        await notifService.cancelDailyLessonReminderQueue();

        if (context.mounted) {
          ScaffoldMessenger.of(context)
            ..clearSnackBars()
            ..showSnackBar(
              SnackBar(
                content: Text(
                  "Reminder time saved for ${picked.format(context)}. Scheduling...",
                ),
              ),
            );
        }

        bool schedulingTimedOut = false;
        await notifService
            .scheduleDailyLessonReminderQueue(
              time: picked,
              allowNearPastTrigger: true,
              language: currentLang,
            )
            .timeout(
              const Duration(seconds: 8),
              onTimeout: () => schedulingTimedOut = true,
            );

        if (schedulingTimedOut) {
          if (context.mounted) {
            ScaffoldMessenger.of(context)
              ..clearSnackBars()
              ..showSnackBar(
                SnackBar(
                  content: Text(
                    "Still finishing setup for ${picked.format(context)} — "
                    "it'll be ready shortly. Check Settings again in a moment.",
                  ),
                ),
              );
          }
          return;
        }

        final canExact = await notifService.canScheduleExactAlarms();

        if (context.mounted) {
          ScaffoldMessenger.of(context)
            ..clearSnackBars()
            ..showSnackBar(
              SnackBar(
                content: Text(
                  canExact
                      ? "Time updated to ${picked.format(context)}"
                      : "Time updated to ${picked.format(context)} (inexact mode on this device)",
                ),
              ),
            );
        }
      }
    }

    return Scaffold(
      appBar: AppBar(title: const Text("My Study Space"), centerTitle: true),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 18, 18, 34),
        children: [
          _SettingsHero(
            isDarkMode: isDarkMode,
            title: "Shape your study rhythm",
            subtitle:
                "Tune reminders, appearance, highlights, and support options from one calm space.",
          ),
          const SizedBox(height: 18),
          _SettingsSection(
            title: "Spiritual Routine",
            icon: Icons.notifications_active_outlined,
            children: [
              _SettingsSwitchRow(
                icon: reminderEnabled
                    ? Icons.notifications_active_rounded
                    : Icons.notifications_none_rounded,
                title: "Daily Lesson Reminder",
                subtitle: reminderEnabled
                    ? "Next reminder: ${reminderTime.format(context)}"
                    : "Receive a notification to study at a specific time",
                value: reminderEnabled,
                activeColor: appColors!.accent,
                onChanged: setReminderEnabled,
              ),
              _SettingsActionRow(
                enabled: reminderEnabled,
                icon: Icons.schedule_rounded,
                title: "Reminder Time",
                subtitle: reminderTime.format(context),
                onTap: pickReminderTime,
              ),
            ],
          ),
          _SettingsSection(
            title: "Appearance",
            icon: Icons.palette_outlined,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 6, 14, 16),
                child: _ThemeSegmentedControl(
                  selected: isWarm
                      ? _ThemeOption.warm
                      : currentTheme == ThemeMode.system
                      ? _ThemeOption.system
                      : currentTheme == ThemeMode.dark
                      ? _ThemeOption.dark
                      : _ThemeOption.light,
                  onChanged: (option) {
                    final notifier = ref.read(themeProvider.notifier);
                    switch (option) {
                      case _ThemeOption.system:
                        ref.read(isWarmProvider.notifier).state = false;
                        notifier.setTheme(ThemeMode.system);
                        break;
                      case _ThemeOption.light:
                        ref.read(isWarmProvider.notifier).state = false;
                        notifier.setTheme(ThemeMode.light);
                        break;
                      case _ThemeOption.dark:
                        ref.read(isWarmProvider.notifier).state = false;
                        notifier.setTheme(ThemeMode.dark);
                        break;
                      case _ThemeOption.warm:
                        ref.read(isWarmProvider.notifier).state = true;
                        notifier.setWarmTheme();
                        break;
                    }
                  },
                ),
              ),
            ],
          ),
          _SettingsSection(
            title: "Reading Experience",
            icon: Icons.chrome_reader_mode_outlined,
            children: [
              _SettingsSwitchRow(
                icon: Icons.lightbulb_outline_rounded,
                title: "Keep Screen Awake",
                subtitle: "Prevent the screen from sleeping while reading.",
                value: keepScreenOn,
                activeColor: appColors!.accent,
                onChanged: (val) =>
                    ref.read(keepScreenOnProvider.notifier).setEnabled(val),
              ),
            ],
          ),
          _SettingsSection(
            title: "Highlights & Notes",
            icon: Icons.highlight_alt_rounded,
            children: [
              _SettingsActionRow(
                icon: Icons.highlight_alt_rounded,
                title: "View Saved Highlights",
                subtitle:
                    "Bible, lessons, EGW books, and devotionals. Available offline after syncing.",
                onTap: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => const AllHighlightsScreen(),
                    ),
                  );
                },
              ),
            ],
          ),
          _SettingsSection(
            title: "Support",
            icon: Icons.support_agent_rounded,
            children: [
              _SettingsActionRow(
                icon: Icons.help_outline_rounded,
                title: "Help & Feedback",
                subtitle: "Email the Advent Study Hub support inbox.",
                onTap: () => _launchHelpFeedbackEmail(context),
              ),
              _SettingsActionRow(
                icon: Icons.privacy_tip_outlined,
                title: "Privacy Policy",
                subtitle: "Read how app data and privacy are handled.",
                trailingIcon: Icons.open_in_new_rounded,
                onTap: () => _openPrivacyPolicy(context),
              ),
            ],
          ),
          _SettingsSection(
            title: "Community",
            icon: Icons.favorite_border_rounded,
            children: [
              _SettingsActionRow(
                icon: Icons.share_outlined,
                title: "Share App",
                subtitle: "Invite friends and family to study with you.",
                onTap: () {
                  Share.share(
                    AppShareInfo.withDownloadLink(
                      'Check out Advent Study Hub! A comprehensive study tool for SDA faithfuls.',
                    ),
                  );
                },
              ),
              _SettingsActionRow(
                icon: Icons.star_rate_rounded,
                title: "Rate & Review",
                subtitle: "Leave a Play Store review.",
                trailingIcon: Icons.open_in_new_rounded,
                onTap: () => _rateAndReview(context),
              ),
            ],
          ),
          _SettingsSection(
            title: "Cloud Backup",
            icon: Icons.cloud_upload_rounded,
            children: [
              _SettingsActionRow(
                icon: Icons.cloud_upload_rounded,
                title: "Backup Now",
                subtitle:
                    "Save your streaks, bookmarks, and settings to the cloud.",
                onTap: () => _handleCloudBackup(context),
              ),
              _SettingsActionRow(
                icon: Icons.cloud_download_rounded,
                title: "Restore from Cloud",
                subtitle: "Pull your latest backup to this device.",
                onTap: () => _handleCloudRestore(context),
              ),
              _SettingsActionRow(
                icon: Icons.sync_rounded,
                title: "Sync Now",
                subtitle: "Push highlights & streaks to your account.",
                onTap: () => _handleSyncNow(context),
              ),
            ],
          ),
          _SettingsSection(
            title: "App Info",
            icon: Icons.info_outline_rounded,
            children: [
              _SettingsActionRow(
                icon: Icons.info_outline_rounded,
                title: "About App",
                subtitle: "Version, ministry statement, and attributions.",
                onTap: () => _showCustomAboutDialog(context),
              ),
            ],
          ),
          const SizedBox(height: 24),
          Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  "Powered by",
                  style: TextStyle(
                    color: colorScheme.onSurface.withValues(alpha: 0.48),
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 8),
                Opacity(
                  opacity: 0.75,
                  child: Image.asset(
                    'assets/branding.png',
                    width: 92,
                    color: isDarkMode ? Colors.white : Colors.black87,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _launchHelpFeedbackEmail(BuildContext context) async {
    final uri = Uri(
      scheme: 'mailto',
      path: 'antipasshem@gmail.com',
      queryParameters: {'subject': 'Advent Study Hub Feedback'},
    );

    final ok = await launchUrl(uri);
    if (!ok && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Could not open email app.")),
      );
    }
  }

  Future<void> _openPrivacyPolicy(BuildContext context) async {
    final uri = Uri.parse(
      'https://sites.google.com/view/ash-privacy-policy/home',
    );
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Could not open Privacy Policy.")),
      );
    }
  }

  Future<void> _handleCloudBackup(BuildContext context) async {
    final signedIn = await CloudBackupService.isSignedIn();
    if (!signedIn) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Sign in on the Profile tab to enable cloud backup.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
    final success = await CloudBackupService.backup();
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          success ? 'Backup complete!' : 'Backup failed. Please try again.',
        ),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _handleCloudRestore(BuildContext context) async {
    final signedIn = await CloudBackupService.isSignedIn();
    if (!signedIn) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Sign in on the Profile tab to restore from cloud.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
    final exists = await CloudBackupService.isBackupAvailable();
    if (!exists) {
      if (!context.mounted) return;
      final errorMsg = CloudBackupService.lastErrorMessage;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            errorMsg != null
                ? 'Backup check failed: $errorMsg'
                : 'No backup found. Tap "Backup Now" first.',
          ),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 4),
        ),
      );
      return;
    }
    final success = await CloudBackupService.restore();
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          success ? 'Restore complete!' : 'Restore failed. Please try again.',
        ),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _handleSyncNow(BuildContext context) async {
    final success = await SyncService.syncNow();
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(success ? 'Synced!' : 'Sign in to sync.'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _rateAndReview(BuildContext context) async {
    const packageId = 'adventist.study.hub';
    final marketUri = Uri.parse('market://details?id=$packageId');
    final webUri = Uri.parse(
      'https://play.google.com/store/apps/details?id=$packageId',
    );

    final openedMarket = await launchUrl(
      marketUri,
      mode: LaunchMode.externalApplication,
    );
    if (!openedMarket) {
      final openedWeb = await launchUrl(
        webUri,
        mode: LaunchMode.externalApplication,
      );
      if (!openedWeb && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("Could not open Play Store link.")),
        );
      }
    }
  }

  void _showCustomAboutDialog(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (context) {
        return FutureBuilder<PackageInfo>(
          future: PackageInfo.fromPlatform(),
          builder: (context, snapshot) {
            final version = snapshot.hasData
                ? 'Version ${snapshot.data!.version}'
                : 'Version 2.0.0';

            return DraggableScrollableSheet(
              expand: false,
              initialChildSize: 0.82,
              minChildSize: 0.5,
              maxChildSize: 0.94,
              builder: (context, scrollController) => Container(
                decoration: BoxDecoration(
                  color: colorScheme.surface,
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(30),
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(
                        alpha: isDark ? 0.45 : 0.18,
                      ),
                      blurRadius: 32,
                      offset: const Offset(0, -12),
                    ),
                  ],
                ),
                child: ListView(
                  controller: scrollController,
                  padding: const EdgeInsets.fromLTRB(22, 12, 22, 28),
                  children: [
                    Center(
                      child: Container(
                        width: 52,
                        height: 5,
                        decoration: BoxDecoration(
                          color: colorScheme.onSurface.withValues(alpha: 0.18),
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),
                    Container(
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            colorScheme.primary,
                            const Color(0xFF0E7C86),
                          ],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        borderRadius: BorderRadius.circular(28),
                      ),
                      child: Column(
                        children: [
                          Container(
                            width: 88,
                            height: 88,
                            padding: const EdgeInsets.all(13),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(24),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.20),
                                  blurRadius: 18,
                                  offset: const Offset(0, 10),
                                ),
                              ],
                            ),
                            child: Image.asset(
                              'assets/icon.png',
                              fit: BoxFit.contain,
                            ),
                          ),
                          const SizedBox(height: 16),
                          const Text(
                            "Advent Study Hub",
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 24,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.3,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            alignment: WrapAlignment.center,
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              const _AboutChip(
                                icon: Icons.verified_user_outlined,
                                label: "Independent ministry app",
                              ),
                              _AboutChip(
                                icon: Icons.new_releases_outlined,
                                label: version,
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 20),
                    Text(
                      "A comprehensive study tool designed to aid spiritual growth through accessible Sabbath School lessons, Bible reading, hymns, mission stories, EGW books, and devotional materials.",
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        height: 1.45,
                        color: colorScheme.onSurface.withValues(alpha: 0.78),
                        fontSize: 14,
                      ),
                    ),
                    const SizedBox(height: 24),
                    Text(
                      "Content Attributions",
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: colorScheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: 12),
                    const _AttributionLine(
                      icon: Icons.info_outline_rounded,
                      title: "Independent App",
                      text:
                          "Advent Study Hub is an independent ministry app that supports the mission of the Seventh-day Adventist® Church. It is not affiliated with, endorsed by, or supported by the General Conference of Seventh-day Adventists® or any of its affiliates.",
                    ),
                    const _AttributionLine(
                      icon: Icons.school_outlined,
                      title: "Sabbath School Content",
                      text:
                          "Sabbath School lesson content is © General Conference of Seventh-day Adventists®. All rights reserved. Content is displayed unaltered as a ministry service to support Bible study and Sabbath School engagement.",
                    ),
                    const _AttributionLine(
                      icon: Icons.api_rounded,
                      title: "Adventech API",
                      text: "Lesson data is powered by the Adventech API.",
                    ),
                    const _AttributionLine(
                      icon: Icons.auto_stories_outlined,
                      title: "Ellen G. White Estate",
                      text:
                          "Ellen G. White Estate quotations and writings remain the property of the Ellen G. White Estate and are displayed for study use.",
                    ),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.check_rounded),
                      label: const Text("Done"),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(52),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}

class _SettingsHero extends StatelessWidget {
  final bool isDarkMode;
  final String title;
  final String subtitle;

  const _SettingsHero({
    required this.isDarkMode,
    required this.title,
    required this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final appColors = Theme.of(context).extension<AppColors>();
    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: isDarkMode
              ? [const Color(0xFF07111F), appColors!.surface, appColors!.accent]
              : [appColors!.accent, AppTokens.accentCyan],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(30),
        boxShadow: [
          BoxShadow(
            color: AppTokens.interactiveBlueStrong(
              Theme.of(context).brightness,
            ).withValues(alpha: isDarkMode ? 0.32 : 0.18),
            blurRadius: 26,
            offset: const Offset(0, 14),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: Colors.white.withValues(alpha: 0.20)),
            ),
            child: const Icon(
              Icons.tune_rounded,
              color: Colors.white,
              size: 28,
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                    height: 1.15,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  subtitle,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Colors.white.withValues(alpha: isDark ? 0.82 : 0.78),
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SettingsSection extends StatelessWidget {
  final String title;
  final IconData icon;
  final List<Widget> children;

  const _SettingsSection({
    required this.title,
    required this.icon,
    required this.children,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final accent = _settingsAccentColor(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 4, 4, 10),
            child: Row(
              children: [
                Icon(icon, color: accent, size: 20),
                const SizedBox(width: 8),
                Text(
                  title,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    color: colorScheme.onSurface,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          Container(
            decoration: BoxDecoration(
              color: colorScheme.surface,
              borderRadius: BorderRadius.circular(26),
              border: Border.all(
                color: colorScheme.outlineVariant.withValues(alpha: 0.65),
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(
                    alpha: Theme.of(context).brightness == Brightness.dark
                        ? 0.22
                        : 0.05,
                  ),
                  blurRadius: 18,
                  offset: const Offset(0, 10),
                ),
              ],
            ),
            child: Column(children: children),
          ),
        ],
      ),
    );
  }
}

class _SettingsActionRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final bool enabled;
  final IconData trailingIcon;

  const _SettingsActionRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.enabled = true,
    this.trailingIcon = Icons.chevron_right_rounded,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final foreground = enabled
        ? colorScheme.onSurface
        : colorScheme.onSurface.withValues(alpha: 0.38);
    return InkWell(
      borderRadius: BorderRadius.circular(24),
      onTap: enabled ? onTap : null,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            _SettingsIconTile(icon: icon, enabled: enabled),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      color: foreground,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    subtitle,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: foreground.withValues(alpha: 0.62),
                      height: 1.35,
                    ),
                  ),
                ],
              ),
            ),
            Icon(trailingIcon, color: foreground.withValues(alpha: 0.5)),
          ],
        ),
      ),
    );
  }
}

class _SettingsSwitchRow extends ConsumerWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final bool value;
  final Color activeColor;
  final ValueChanged<bool> onChanged;

  const _SettingsSwitchRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.activeColor,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colorScheme = Theme.of(context).colorScheme;
    final effectiveActiveColor = Theme.of(context).brightness == Brightness.dark
        ? _settingsSelectedColor(context, ref)
        : activeColor;
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          _SettingsIconTile(icon: icon, enabled: true),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: Theme.of(
                    context,
                  ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                Text(
                  subtitle,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurface.withValues(alpha: 0.62),
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
          Switch(
            value: value,
            thumbColor: WidgetStateProperty.resolveWith((states) {
              if (states.contains(WidgetState.selected))
                return effectiveActiveColor;
              return colorScheme.onSurface.withValues(alpha: 0.6);
            }),
            trackColor: WidgetStateProperty.resolveWith((states) {
              if (states.contains(WidgetState.selected)) {
                return effectiveActiveColor.withValues(alpha: 0.36);
              }
              return colorScheme.onSurface.withValues(alpha: 0.2);
            }),
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }
}

class _SettingsIconTile extends StatelessWidget {
  final IconData icon;
  final bool enabled;

  const _SettingsIconTile({required this.icon, required this.enabled});

  @override
  Widget build(BuildContext context) {
    final color = enabled
        ? _settingsAccentColor(context)
        : Theme.of(context).disabledColor;
    return Container(
      width: 48,
      height: 48,
      decoration: BoxDecoration(
        color: color.withValues(alpha: enabled ? 0.12 : 0.07),
        borderRadius: BorderRadius.circular(17),
      ),
      child: Icon(icon, color: color, size: 23),
    );
  }
}

enum _ThemeOption { system, light, dark, warm }

class _ThemeSegmentedControl extends StatelessWidget {
  final _ThemeOption selected;
  final ValueChanged<_ThemeOption> onChanged;

  const _ThemeSegmentedControl({
    required this.selected,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(5),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.42),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        children: [
          _ThemeOptionButton(
            label: "System",
            icon: Icons.devices_rounded,
            selected: selected == _ThemeOption.system,
            onTap: () => onChanged(_ThemeOption.system),
          ),
          _ThemeOptionButton(
            label: "Light",
            icon: Icons.light_mode_rounded,
            selected: selected == _ThemeOption.light,
            onTap: () => onChanged(_ThemeOption.light),
          ),
          _ThemeOptionButton(
            label: "Dark",
            icon: Icons.dark_mode_rounded,
            selected: selected == _ThemeOption.dark,
            onTap: () => onChanged(_ThemeOption.dark),
          ),
          _ThemeOptionButton(
            label: "Warm",
            icon: Icons.wb_sunny_rounded,
            selected: selected == _ThemeOption.warm,
            onTap: () => onChanged(_ThemeOption.warm),
          ),
        ],
      ),
    );
  }
}

class _ThemeOptionButton extends ConsumerWidget {
  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  const _ThemeOptionButton({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colorScheme = Theme.of(context).colorScheme;
    final selectedColor = _settingsSelectedColor(context, ref);
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(
            color: selected ? selectedColor : Colors.transparent,
            borderRadius: BorderRadius.circular(14),
            boxShadow: selected
                ? [
                    BoxShadow(
                      color: selectedColor.withValues(alpha: 0.28),
                      blurRadius: 12,
                      offset: const Offset(0, 6),
                    ),
                  ]
                : null,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                color: selected
                    ? Colors.white
                    : colorScheme.onSurface.withValues(alpha: 0.64),
                size: 19,
              ),
              const SizedBox(height: 5),
              Text(
                label,
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: selected
                      ? Colors.white
                      : colorScheme.onSurface.withValues(alpha: 0.72),
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AboutChip extends StatelessWidget {
  final IconData icon;
  final String label;

  const _AboutChip({required this.icon, required this.label});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: Colors.white.withValues(alpha: 0.22)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: Colors.white, size: 16),
          const SizedBox(width: 6),
          Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 12,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}

class _AttributionLine extends StatelessWidget {
  final IconData icon;
  final String title;
  final String text;

  const _AttributionLine({
    required this.icon,
    required this.title,
    required this.text,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.42),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: colorScheme.outlineVariant),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: colorScheme.primary.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(13),
            ),
            child: Icon(icon, size: 20, color: colorScheme.primary),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: colorScheme.onSurface,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  text,
                  style: TextStyle(
                    height: 1.38,
                    color: colorScheme.onSurface.withValues(alpha: 0.76),
                    fontSize: 12.5,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
