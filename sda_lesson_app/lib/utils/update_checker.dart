import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

class UpdateChecker {
  static const String _versionKey = 'last_viewed_version';

  // ✅ IMPORTANT: Change this string whenever you release a big update
  static const String _currentVersion = '2.0.6';

  static Future<void> checkAndShowUpdate(BuildContext context) async {
    final prefs = await SharedPreferences.getInstance();
    final lastVersion = prefs.getString(_versionKey);

    // If the version saved on the phone is different from our current version, show the popup
    if (lastVersion != _currentVersion) {
      if (context.mounted) {
        _showUpdateDialog(context);
        // Save the new version so the user doesn't see the popup again
        await prefs.setString(_versionKey, _currentVersion);
      }
    }
  }

  static void _showUpdateDialog(BuildContext context) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) {
        return AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          title: const Text(
            "What's New in Version 2.0.6",
            style: TextStyle(fontWeight: FontWeight.bold, color: Colors.teal),
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _buildFeatureItem(
                  Icons.highlight_rounded,
                  "Adult Lesson Highlights",
                  "Saved lesson highlights now jump to the highlighted passage inside the reader.",
                ),
                _buildFeatureItem(
                  Icons.picture_as_pdf_rounded,
                  "Mission Quarterly PDFs",
                  "Q3 2026 Mission Quarterly covers and TOCs are bundled for offline reading.",
                ),
                _buildFeatureItem(
                  Icons.cloud_done_rounded,
                  "Resume Behavior",
                  "The app now returns to Home after a recent-apps clear, while preserving your journey during normal app switching.",
                ),
                _buildFeatureItem(
                  Icons.sync_rounded,
                  "Cross-Device Sync",
                  "Login now waits for the cloud restore so highlights and reading progress arrive before you continue.",
                ),
                _buildFeatureItem(
                  Icons.update_rounded,
                  "Version Update",
                  "The app version has been bumped for the Play Store release.",
                ),
              ],
            ),
          ),
          actions: [
            Center(
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.teal,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                onPressed: () => Navigator.pop(context),
                child: const Text(
                  "AWESOME!",
                  style: TextStyle(color: Colors.white),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  static Widget _buildFeatureItem(
    IconData icon,
    String title,
    String description,
  ) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10.0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: Colors.teal.withOpacity(0.1),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, color: Colors.teal, size: 24),
          ),
          const SizedBox(width: 15),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  description,
                  style: TextStyle(
                    fontSize: 13,
                    color: Colors.grey[600],
                    height: 1.4,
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
