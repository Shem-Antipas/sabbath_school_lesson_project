import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:share_plus/share_plus.dart';

import '../providers/theme_provider.dart';
import '../providers/settings_provider.dart'; // ✅ Providers are loaded from here
import '../providers/data_providers.dart';
import '../screens/all_highlights_screen.dart';
import '../services/notification_service.dart';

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

    final isDarkMode = Theme.of(context).brightness == Brightness.dark;
    final iconColor = isDarkMode ? Colors.tealAccent : Colors.teal;

    return Scaffold(
      appBar: AppBar(title: const Text("Settings"), centerTitle: true),
      body: ListView(
        children: [
          // -----------------------------------------------------------------
          // 🔔 DAILY REMINDER SECTION
          // -----------------------------------------------------------------
          ListTile(
            title: Text(
              "Daily Reminder",
              style: TextStyle(fontWeight: FontWeight.bold, color: iconColor),
            ),
          ),
          SwitchListTile(
            secondary: Icon(
              reminderEnabled
                  ? Icons.notifications_active
                  : Icons.notifications_off_outlined,
              color: reminderEnabled ? Colors.redAccent : Colors.grey,
            ),
            title: const Text("Daily Reminder"),
            subtitle: Text(
              reminderEnabled
                  ? "Next reminder: ${reminderTime.format(context)}"
                  : "Receive a notification to study at a specific time",
            ),
            value: reminderEnabled,
            onChanged: (val) async {
              // 1. Update the UI state immediately
              await ref.read(reminderEnabledProvider.notifier).setEnabled(val);

              final notifService = NotificationService();

              if (val) {
                // 2. Enabling: Request Permissions first
                bool granted = await notifService.requestPermissions();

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

                  // 3. Permission Granted: Schedule
                  await notifService.scheduleDailyLessonReminderQueue(
                    time: reminderTime,
                    allowNearPastTrigger: true,
                    language: currentLang,
                  );
                  final canExact = await notifService.canScheduleExactAlarms();
                  final scheduled = await notifService
                      .isDailyReminderScheduled();
                  if (!scheduled) {
                    await ref
                        .read(reminderEnabledProvider.notifier)
                        .setEnabled(false);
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
                  // 4. Permission Denied: Revert switch
                  await ref
                      .read(reminderEnabledProvider.notifier)
                      .setEnabled(false);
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
                // 5. Disabling: Cancel
                await notifService.cancelDailyLessonReminderQueue();
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text("Daily reminder turned off")),
                  );
                }
              }
            },
          ),
          // Only show Time Picker if reminder is enabled
          ListTile(
            enabled: reminderEnabled,
            leading: const Icon(Icons.access_time),
            title: const Text("Reminder Time"),
            subtitle: Text(reminderTime.format(context)),
            trailing: const Icon(Icons.arrow_forward_ios, size: 16),
            onTap: () async {
              if (!reminderEnabled) return;

              final TimeOfDay? picked = await showTimePicker(
                context: context,
                initialTime: reminderTime,
              );

              if (picked != null && picked != reminderTime) {
                // Update State
                await ref.read(reminderTimeProvider.notifier).setTime(picked);

                // Reschedule Notification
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

                await notifService.scheduleDailyLessonReminderQueue(
                  time: picked,
                  allowNearPastTrigger: true,
                  language: currentLang,
                );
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
            },
          ),
          const Divider(),

          // -----------------------------------------------------------------
          // 🎨 APPEARANCE SECTION
          // -----------------------------------------------------------------
          ListTile(
            title: Text(
              "Appearance",
              style: TextStyle(fontWeight: FontWeight.bold, color: iconColor),
            ),
          ),
          RadioListTile<ThemeMode>(
            title: const Text("System Default"),
            value: ThemeMode.system,
            groupValue: currentTheme,
            onChanged: (value) =>
                ref.read(themeProvider.notifier).setTheme(value!),
          ),
          RadioListTile<ThemeMode>(
            title: const Text("Light Mode"),
            value: ThemeMode.light,
            groupValue: currentTheme,
            onChanged: (value) =>
                ref.read(themeProvider.notifier).setTheme(value!),
          ),
          RadioListTile<ThemeMode>(
            title: const Text("Dark Mode"),
            value: ThemeMode.dark,
            groupValue: currentTheme,
            onChanged: (value) =>
                ref.read(themeProvider.notifier).setTheme(value!),
          ),
          const Divider(),

          // -----------------------------------------------------------------
          // 📱 DISPLAY SETTINGS
          // -----------------------------------------------------------------
          ListTile(
            title: Text(
              "Display Settings",
              style: TextStyle(fontWeight: FontWeight.bold, color: iconColor),
            ),
          ),
          SwitchListTile(
            secondary: const Icon(
              Icons.lightbulb_outline,
              color: Colors.orange,
            ),
            title: const Text("Keep Screen Awake"),
            value: keepScreenOn,
            onChanged: (val) {
              // Assuming you updated settings_provider.dart to use WakelockPlus logic:
              ref.read(keepScreenOnProvider.notifier).state = val;
              // If you are still using simple StateProvider, use: .state = val;
            },
          ),
          const Divider(),

          // -----------------------------------------------------------------
          // ✨ HIGHLIGHTS
          // -----------------------------------------------------------------
          ListTile(
            title: Text(
              "My Highlights",
              style: TextStyle(fontWeight: FontWeight.bold, color: iconColor),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.highlight_alt_rounded),
            title: const Text("View Saved Highlights"),
            subtitle: const Text(
              "Bible, lessons, EGW books, and devotionals. Available offline after syncing.",
            ),
            trailing: const Icon(Icons.arrow_forward_ios, size: 16),
            onTap: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const AllHighlightsScreen()),
              );
            },
          ),
          const Divider(),

          // -----------------------------------------------------------------
          // ℹ️ ABOUT & SUPPORT SECTION
          // -----------------------------------------------------------------
          ListTile(
            title: Text(
              "About",
              style: TextStyle(fontWeight: FontWeight.bold, color: iconColor),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.share_outlined),
            title: const Text("Share App"),
            subtitle: const Text("Share with friends and family"),
            onTap: () {
              // Replace [YOUR LINK] with your actual Play Store / App Store link
              Share.share(
                'Check out Advent Study Hub! A comprehensive study tool for SDA faithfuls. Download here: https://play.google.com/store/apps/details?id=adventist.study.hub',
              );
            },
          ),
          ListTile(
            leading: const Icon(Icons.info_outline),
            title: const Text("About App"),
            trailing: const Icon(Icons.arrow_forward_ios, size: 16),
            onTap: () => _showCustomAboutDialog(context),
          ),

          // --- BRANDING ---
          const SizedBox(height: 40),
          Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  "Powered by",
                  style: TextStyle(
                    color: isDarkMode ? Colors.white54 : Colors.grey[600],
                    fontSize: 12,
                  ),
                ),
                const SizedBox(height: 8),
                Opacity(
                  opacity: 0.8,
                  child: Image.asset(
                    'assets/branding.png',
                    width: 100,
                    color: isDarkMode ? Colors.white : Colors.black87,
                  ),
                ),
                const SizedBox(height: 40),
              ],
            ),
          ),
        ],
      ),
    );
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
                              fontWeight: FontWeight.w900,
                              letterSpacing: -0.3,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            alignment: WrapAlignment.center,
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              _AboutChip(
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
                        fontWeight: FontWeight.w900,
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
                    fontWeight: FontWeight.w900,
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
