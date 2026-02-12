import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

class DonateScreen extends StatelessWidget {
  const DonateScreen({super.key});

  final String paystackUrl = 'https://paystack.shop/pay/adventstudyhub';

  @override
  Widget build(BuildContext context) {
    // ✅ CUSTOM THEME COLORS (Deep Purple & Gold)
    // We override the system theme here to ensure the branding pops.
    const Color brandPurple = Color.fromARGB(255, 2, 4, 86); 
    const Color brandGold = Color(0xFF7D2D3B);
    
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final Color bgColor = isDark ? const Color(0xFF121212) : const Color(0xFFF5F5F7);
    final Color cardColor = isDark ? const Color(0xFF1E1E1E) : Colors.white;
    final Color textColor = isDark ? Colors.white : const Color(0xFF2D2D2D);

    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        title: const Text(
          "Support the Ministry", 
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)
        ),
        centerTitle: true,
        backgroundColor: const Color.fromARGB(255, 2, 4, 86),
        foregroundColor: Colors.white, // Forces white text/icons on AppBar
        elevation: 0,
      ),
      body: SingleChildScrollView(
        child: Column(
          children: [
            // --- HERO SECTION ---
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(24, 10, 24, 40),
              decoration: const BoxDecoration(
                color: Color.fromARGB(255, 2, 4, 86),
                borderRadius: BorderRadius.only(
                  bottomLeft: Radius.circular(30),
                  bottomRight: Radius.circular(30),
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black26,
                    blurRadius: 10,
                    offset: Offset(0, 5),
                  )
                ],
              ),
              child: Column(
                children: [
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.1),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.volunteer_activism, size: 48, color: Color.fromARGB(255, 250, 250, 250)),
                  ),
                  const SizedBox(height: 20),
                  const Text(
                    "Partner With Us",
                    style: TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                      fontFamily: 'Serif', // Adds a touch of elegance
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    "Your generous donations help us maintain the app, develop new features, and spread the gospel to more people.",
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 15,
                      color: Colors.white70,
                      height: 1.5,
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 30),

            // --- DONATION OPTIONS ---
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Column(
                children: [
                  _buildOptionCard(
                    context,
                    title: "Monthly Support",
                    subtitle: "Sustain the ministry with a recurring gift.",
                    buttonText: "DONATE MONTHLY",
                    isPrimary: true,
                    brandColor: const Color.fromARGB(255, 251, 251, 251),
                    accentColor: const Color(0xFF7D2D3B),
                    cardColor: cardColor,
                    textColor: textColor,
                    onTap: () => _openPaystackDonation(context),
                  ),

                  const SizedBox(height: 20),

                  _buildOptionCard(
                    context,
                    title: "One-Time Gift",
                    subtitle: "Make a single contribution today.",
                    buttonText: "DONATE ONCE",
                    isPrimary: false,
                    brandColor: const Color.fromARGB(255, 2, 4, 86),
                    accentColor: const Color(0xFF7D2D3B), // A complementary accent for the secondary card
                    cardColor: cardColor,
                    textColor: textColor,
                    onTap: () => _openPaystackDonation(context),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 40),

            // --- FOOTER ---
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.lock_outline_rounded, size: 16, color: textColor.withOpacity(0.5)),
                const SizedBox(width: 8),
                Text(
                  "Secure Payment via Paystack",
                  style: TextStyle(
                    color: textColor.withOpacity(0.5), 
                    fontSize: 13, 
                    fontWeight: FontWeight.w500
                  ),
                ),
              ],
            ),
            const SizedBox(height: 40),
          ],
        ),
      ),
    );
  }

  Widget _buildOptionCard(
    BuildContext context, {
    required String title,
    required String subtitle,
    required String buttonText,
    required bool isPrimary,
    required Color brandColor,
    required Color accentColor,
    required Color cardColor,
    required Color textColor,
    required VoidCallback onTap,
  }) {
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(20),
        border: isPrimary 
            ? Border.all(color: accentColor, width: 2) // Gold border for primary
            : null,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.05),
            blurRadius: 15,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: textColor,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      subtitle,
                      style: TextStyle(fontSize: 13, color: textColor.withOpacity(0.6)),
                    ),
                  ],
                ),
              ),
              if (isPrimary)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: accentColor.withOpacity(0.2),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: accentColor),
                  ),
                  child: Text(
                    "POPULAR", 
                    style: TextStyle(
                      fontSize: 10, 
                      fontWeight: FontWeight.bold, 
                      color: Colors.orange[800] // Darker gold for text readability
                    ),
                  ),
                )
            ],
          ),
          const SizedBox(height: 24),
          SizedBox(
            width: double.infinity,
            height: 50,
            child: ElevatedButton(
              onPressed: onTap,
              style: ElevatedButton.styleFrom(
                // Logic: 
                // Primary Card = Gold Button with Purple Text
                // Secondary Card = Purple Button with White Text
                backgroundColor: isPrimary ? accentColor : brandColor,
                foregroundColor: isPrimary ? brandColor : Colors.white,
                elevation: 2,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              child: Text(
                buttonText,
                style: const TextStyle(fontWeight: FontWeight.bold, letterSpacing: 1.0, fontSize: 14),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _openPaystackDonation(BuildContext context) async {
    final Uri url = Uri.parse(paystackUrl);
    try {
      if (await canLaunchUrl(url)) {
        await launchUrl(url, mode: LaunchMode.externalApplication);
      } else {
        throw 'Could not open donation page';
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text("Error: $e"), backgroundColor: Colors.red),
        );
      }
    }
  }
}