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
            subtitle: const Text(
              "Receive a notification to study at a specific time",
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
                    ScaffoldMessenger.of(context).showSnackBar(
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
          ListTile(
            enabled: reminderEnabled,
            leading: Icon(
              Icons.notifications_active_outlined,
              color: reminderEnabled ? Colors.teal : Colors.grey,
            ),
            title: const Text("Send Test Notification"),
            subtitle: const Text("Verify reminders are working on this device"),
            trailing: const Icon(Icons.arrow_forward_ios, size: 16),
            onTap: reminderEnabled
                ? () async {
                    final notifService = NotificationService();
                    await notifService.showTestNotification();
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text("Test notification sent."),
                        ),
                      );
                    }
                  }
                : null,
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

                await notifService.scheduleDailyLessonReminderQueue(
                  time: picked,
                  allowNearPastTrigger: true,
                  language: currentLang,
                );
                final canExact = await notifService.canScheduleExactAlarms();

                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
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
            leading: const Icon(Icons.sms_outlined),
            title: const Text("Send Sabbath Test Notification"),
            subtitle: const Text(
              "Verify Sabbath reminder appears on notification bar",
            ),
            trailing: const Icon(Icons.arrow_forward_ios, size: 16),
            onTap: () async {
              final notifService = NotificationService();
              final granted = await notifService.requestPermissions();
              if (!granted) {
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text(
                        "Permission denied. Enable app notifications.",
                      ),
                      backgroundColor: Colors.red,
                    ),
                  );
                }
                return;
              }
              await notifService.showSabbathTestNotification();
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text("Sabbath test notification sent."),
                  ),
                );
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
    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.blue.withOpacity(0.1),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.menu_book_rounded,
                  size: 40,
                  color: Colors.blue,
                ),
              ),
              const SizedBox(height: 16),
              const Text(
                "Advent Study Hub",
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
              ),
              const Text("1.0.0", style: TextStyle(color: Colors.grey)),
              const SizedBox(height: 16),
              const Text(
                "A comprehensive study tool designed to aid the spiritual growth of SDA faithfuls through accessible lesson studies, Bible reading, and devotional materials.",
                textAlign: TextAlign.center,
                style: TextStyle(height: 1.5),
              ),
            ],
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
}
