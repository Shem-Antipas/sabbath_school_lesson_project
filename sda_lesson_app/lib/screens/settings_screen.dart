import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

// ✅ IMPORTS
import '../providers/favorites_provider.dart';
import '../providers/theme_provider.dart';
import '../providers/settings_provider.dart'; // ✅ Providers are loaded from here
import '../providers/data_providers.dart';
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
          // 🌅 SABBATH REMINDER SECTION (Automatic)
          // -----------------------------------------------------------------
          const ListTile(
            leading: Icon(Icons.brightness_5_rounded, color: Colors.orange),
            title: Text("Sabbath Start Reminder"),
            subtitle: Text(
              "Automatic every Friday at 6:30 PM (if app notifications are allowed).",
            ),
          ),
          ListTile(
            leading: const Icon(Icons.health_and_safety_outlined),
            title: const Text("Notification Diagnostics"),
            subtitle: const Text(
              "Check permissions and test scheduled reminders on this device.",
            ),
            trailing: const Icon(Icons.arrow_forward_ios, size: 16),
            onTap: () => _showNotificationDiagnostics(
              context,
              reminderTime: reminderTime,
              language: currentLang,
              dailyReminderEnabled: reminderEnabled,
            ),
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
          // 💾 DATA MANAGEMENT
          // -----------------------------------------------------------------
          ListTile(
            title: Text(
              "Data Management",
              style: TextStyle(fontWeight: FontWeight.bold, color: iconColor),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.delete_sweep, color: Colors.red),
            title: const Text("Clear All Favorites"),
            onTap: () => _showClearFavoritesDialog(context, ref),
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

  // ✅ CUSTOM ABOUT DIALOG
  void _showCustomAboutDialog(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 24,
            vertical: 24,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: colorScheme.primary.withValues(alpha: 0.12),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.menu_book_rounded,
                      size: 40,
                      color: colorScheme.primary,
                    ),
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    "Advent Study Hub",
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                  ),
                  const Text("1.0.6", style: TextStyle(color: Colors.grey)),
                  const SizedBox(height: 16),
                  const Text(
                    "A comprehensive study tool designed to aid spiritual growth through accessible Sabbath School lessons, Bible reading, hymns, mission stories, EGW books, and devotional materials.",
                    textAlign: TextAlign.center,
                    style: TextStyle(height: 1.5),
                  ),
                  const SizedBox(height: 20),
                  Divider(color: colorScheme.outlineVariant),
                  const SizedBox(height: 12),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      "Content Attributions",
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        color: colorScheme.primary,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  const _AttributionLine(
                    icon: Icons.info_outline_rounded,
                    text:
                        "This is an independent app. All content rights belong to their respective owners.",
                  ),
                  const SizedBox(height: 8),
                  const _AttributionLine(
                    icon: Icons.school_outlined,
                    text:
                        "Sabbath School lesson materials are fetched from Adventech / General Conference of Seventh-day Adventists sources. Ownership remains with the respective rights holders.",
                  ),
                  const SizedBox(height: 8),
                  const _AttributionLine(
                    icon: Icons.auto_stories_outlined,
                    text:
                        "Ellen G. White Estate quotations and writings are attributed to the Ellen G. White Estate.",
                  ),
                  const SizedBox(height: 8),
                  const _AttributionLine(
                    icon: Icons.cloud_outlined,
                    text:
                        "External content is displayed for study use and remains subject to its source ownership and permissions.",
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text("Close"),
            ),
          ],
        );
      },
    );
  }

  void _showClearFavoritesDialog(BuildContext context, WidgetRef ref) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text("Clear Favorites?"),
        content: const Text(
          "This will remove all books from your favorites list.",
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text("CANCEL"),
          ),
          TextButton(
            onPressed: () {
              ref.read(favoritesProvider.notifier).clearAll();
              Navigator.pop(context);
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text("All favorites cleared")),
              );
            },
            child: const Text("CLEAR ALL", style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
  }

  void _showNotificationDiagnostics(
    BuildContext context, {
    required TimeOfDay reminderTime,
    required String language,
    required bool dailyReminderEnabled,
  }) {
    final notificationService = NotificationService();
    var diagnosticsFuture = notificationService.getDiagnostics();

    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            Future<void> refreshDiagnostics() async {
              setSheetState(() {
                diagnosticsFuture = notificationService.getDiagnostics();
              });
            }

            return SafeArea(
              child: FutureBuilder<NotificationDiagnostics>(
                future: diagnosticsFuture,
                builder: (context, snapshot) {
                  final diagnostics = snapshot.data;
                  return Padding(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          "Notification Diagnostics",
                          style: Theme.of(context).textTheme.titleLarge
                              ?.copyWith(fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(height: 14),
                        if (snapshot.connectionState == ConnectionState.waiting)
                          const LinearProgressIndicator()
                        else if (diagnostics == null)
                          const Text("Unable to load notification diagnostics.")
                        else ...[
                          _DiagnosticRow(
                            label: "Notifications allowed",
                            value: diagnostics.notificationsAllowed
                                ? "Yes"
                                : "No",
                            healthy: diagnostics.notificationsAllowed,
                          ),
                          _DiagnosticRow(
                            label: "Exact alarms allowed",
                            value: diagnostics.exactAlarmsAllowed
                                ? "Yes"
                                : "No",
                            healthy: diagnostics.exactAlarmsAllowed,
                          ),
                          _DiagnosticRow(
                            label: "Daily reminder scheduled",
                            value: diagnostics.dailyScheduled ? "Yes" : "No",
                            healthy: diagnostics.dailyScheduled,
                          ),
                          _DiagnosticRow(
                            label: "Sabbath reminder scheduled",
                            value: diagnostics.sabbathScheduled ? "Yes" : "No",
                            healthy: diagnostics.sabbathScheduled,
                          ),
                          _DiagnosticRow(
                            label: "Timezone",
                            value: diagnostics.timezoneName,
                            healthy: true,
                          ),
                          _DiagnosticRow(
                            label: "Pending reminders",
                            value: diagnostics.pendingCount.toString(),
                            healthy: diagnostics.pendingCount > 0,
                          ),
                          if (diagnostics.pendingSummary.isNotEmpty) ...[
                            const SizedBox(height: 10),
                            Text(
                              diagnostics.pendingSummary,
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ],
                        ],
                        const SizedBox(height: 18),
                        FilledButton.icon(
                          onPressed: () async {
                            final allowed = await notificationService
                                .requestPermissions();
                            if (!allowed) {
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text(
                                      "Notifications are blocked for this app.",
                                    ),
                                  ),
                                );
                              }
                              return;
                            }

                            if (dailyReminderEnabled) {
                              await notificationService
                                  .scheduleDailyLessonReminderQueue(
                                    time: reminderTime,
                                    allowNearPastTrigger: true,
                                    language: language,
                                  );
                            }
                            await notificationService
                                .scheduleWeeklySabbathNotification();
                            await refreshDiagnostics();

                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text(
                                    "Reminder schedule repaired. Check pending reminders now.",
                                  ),
                                ),
                              );
                            }
                          },
                          icon: const Icon(Icons.build_circle_outlined),
                          label: const Text("Repair reminder schedule"),
                        ),
                        const SizedBox(height: 10),
                        FilledButton.icon(
                          onPressed: () async {
                            final allowed = await notificationService
                                .requestPermissions();
                            if (!allowed) {
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text(
                                      "Notifications are blocked for this app.",
                                    ),
                                  ),
                                );
                              }
                              return;
                            }

                            await notificationService
                                .scheduleDiagnosticNotificationIn30Seconds();
                            await refreshDiagnostics();
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text(
                                    "Scheduled test set. Wait 30 seconds.",
                                  ),
                                ),
                              );
                            }
                          },
                          icon: const Icon(Icons.timer_outlined),
                          label: const Text("Schedule 30-second test"),
                        ),
                        const SizedBox(height: 10),
                        OutlinedButton.icon(
                          onPressed: () async {
                            await notificationService.showTestNotification();
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text("Immediate test sent."),
                                ),
                              );
                            }
                          },
                          icon: const Icon(Icons.notifications_active_outlined),
                          label: const Text("Send immediate test"),
                        ),
                        const SizedBox(height: 14),
                        Text(
                          "On Xiaomi/Redmi, if the immediate test works but the 30-second test does not, enable Autostart and set Battery Saver to No restrictions for this app.",
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  );
                },
              ),
            );
          },
        );
      },
    );
  }
}

class _DiagnosticRow extends StatelessWidget {
  final String label;
  final String value;
  final bool healthy;

  const _DiagnosticRow({
    required this.label,
    required this.value,
    required this.healthy,
  });

  @override
  Widget build(BuildContext context) {
    final color = healthy ? Colors.green : Colors.orange;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Icon(
            healthy ? Icons.check_circle : Icons.warning_amber_rounded,
            size: 18,
            color: color,
          ),
          const SizedBox(width: 10),
          Expanded(child: Text(label)),
          Text(value, style: const TextStyle(fontWeight: FontWeight.w700)),
        ],
      ),
    );
  }
}

class _AttributionLine extends StatelessWidget {
  final IconData icon;
  final String text;

  const _AttributionLine({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18, color: colorScheme.primary),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            text,
            style: TextStyle(
              height: 1.4,
              color: colorScheme.onSurface.withValues(alpha: 0.82),
              fontSize: 13,
            ),
          ),
        ),
      ],
    );
  }
}
