import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'all_highlights_screen.dart';
import 'donate_screen.dart';
import '../services/sync_service.dart';
import '../theme/app_theme.dart';
import '../widgets/connection_error_card.dart';
import '../widgets/reading_streak_card.dart';

class ProfileScreen extends StatefulWidget {
  final bool showCloseButton;
  final bool popOnSignOut;

  const ProfileScreen({
    super.key,
    this.showCloseButton = true,
    this.popOnSignOut = true,
  });

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final ImagePicker _picker = ImagePicker();
  final TextEditingController _nameController = TextEditingController();

  User? _currentUser;
  File? _localImageFile;
  bool _isLoading = false;

  @override
  void initState() {
    super.initState();
    _currentUser = FirebaseAuth.instance.currentUser;
    _nameController.text = _currentUser?.displayName ?? '';
    _loadLocalImage();
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _loadLocalImage() async {
    final user = _currentUser;
    if (user == null) return;

    final prefs = await SharedPreferences.getInstance();
    final path = prefs.getString('profile_pic_${user.uid}');
    if (path == null) return;

    final file = File(path);
    if (await file.exists() && mounted) {
      setState(() => _localImageFile = file);
    }
  }

  Future<void> _pickAndSaveImage() async {
    final user = _currentUser;
    if (user == null) return;

    try {
      final pickedFile = await _picker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 60,
        maxWidth: 900,
      );
      if (pickedFile == null) return;

      setState(() => _isLoading = true);
      final directory = await getApplicationDocumentsDirectory();
      final newPath = '${directory.path}/profile_${user.uid}.jpg';
      final savedImage = await File(pickedFile.path).copy(newPath);

      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('profile_pic_${user.uid}', newPath);

      if (!mounted) return;
      setState(() => _localImageFile = savedImage);
      _showSnack('Profile picture updated.', success: true);
    } catch (e) {
      if (mounted) _showSnack('Could not update picture: $e');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _updateName(String newName) async {
    final trimmedName = newName.trim();
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      _showSnack('Please sign in again to update your profile name.');
      return;
    }
    if (trimmedName.isEmpty) {
      _showSnack('Display name cannot be empty.');
      return;
    }
    if ((user.displayName ?? '').trim() == trimmedName) {
      return;
    }

    setState(() => _isLoading = true);
    try {
      await user.updateDisplayName(trimmedName);
      await user.reload();
      final refreshedUser = FirebaseAuth.instance.currentUser;
      if (!mounted) return;
      setState(() {
        _currentUser = refreshedUser;
        _nameController.text = refreshedUser?.displayName ?? trimmedName;
      });
      _showSnack('Name updated successfully.', success: true);
    } catch (e) {
      if (mounted) _showSnack('Could not update name: $e');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _showEditNameSheet() {
    final controller = TextEditingController(text: _displayName);
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (context) {
        final theme = Theme.of(context);
        final isDark = theme.brightness == Brightness.dark;
        final bottom = MediaQuery.of(context).viewInsets.bottom;
        return Container(
          margin: const EdgeInsets.all(10),
          padding: EdgeInsets.fromLTRB(22, 8, 22, bottom + 22),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF151922) : Colors.white,
            borderRadius: BorderRadius.circular(30),
            border: Border.all(
              color: theme.colorScheme.primary.withValues(alpha: 0.12),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.45 : 0.12),
                blurRadius: 34,
                offset: const Offset(0, 18),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 46,
                  height: 5,
                  margin: const EdgeInsets.only(bottom: 18),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.onSurface.withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
              ),
              Text(
                'Edit your name',
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'This name appears in your profile and greeting.',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: controller,
                autofocus: true,
                textInputAction: TextInputAction.done,
                decoration: InputDecoration(
                  labelText: 'Display name',
                  prefixIcon: const Icon(Icons.person_outline_rounded),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
                onSubmitted: (value) {
                  Navigator.pop(context);
                  _updateName(value);
                },
              ),
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                height: 52,
                child: FilledButton.icon(
                  onPressed: () {
                    Navigator.pop(context);
                    _updateName(controller.text);
                  },
                  icon: const Icon(Icons.check_rounded),
                  label: const Text('Save changes'),
                ),
              ),
            ],
          ),
        );
      },
    ).whenComplete(controller.dispose);
  }

  Future<void> _sendVerificationEmail() async {
    final user = _currentUser;
    if (user == null) return;
    try {
      await user.sendEmailVerification();
      if (mounted) _showSnack('Verification email sent.', success: true);
    } catch (e) {
      if (mounted) _showSnack('Could not send verification email: $e');
    }
  }

  Future<void> _sendPasswordResetEmail() async {
    final email = _currentUser?.email?.trim();
    if (email == null || email.isEmpty) {
      _showSnack('No email address is linked to this account.');
      return;
    }

    try {
      await FirebaseAuth.instance.sendPasswordResetEmail(email: email);
      if (mounted) {
        _showSnack('Password reset link sent to $email.', success: true);
      }
    } catch (e) {
      if (mounted) _showSnack('Could not send password reset link: $e');
    }
  }

  Future<void> _signOut() async {
    final confirmed = await showModernActionDialog<bool>(
      context: context,
      title: 'Sign out?',
      message:
          'Your local downloads stay on this device. Synced highlights remain available when you sign in again.',
      icon: Icons.logout_rounded,
      type: ModernFeedbackType.warning,
      primaryLabel: 'Sign out',
      secondaryLabel: 'Stay signed in',
      primaryValue: true,
      secondaryValue: false,
      destructive: true,
    );

    if (confirmed != true) return;
    await SyncService.flushBeforeLogout();
    await FirebaseAuth.instance.signOut();
    if (!mounted) return;
    if (widget.popOnSignOut) {
      Navigator.pop(context, true);
    } else {
      setState(() {
        _currentUser = null;
        _localImageFile = null;
        _nameController.clear();
      });
    }
    showModernSnack(
      context,
      'Signed out successfully.',
      type: ModernFeedbackType.success,
    );
  }

  void _showSnack(String message, {bool success = false}) {
    showModernSnack(
      context,
      message,
      type: success ? ModernFeedbackType.success : ModernFeedbackType.error,
    );
  }

  String get _displayName {
    final user = _currentUser;
    final typedName = _nameController.text.trim();
    if (typedName.isNotEmpty) return typedName;
    if ((user?.displayName ?? '').trim().isNotEmpty) {
      return user!.displayName!.trim();
    }
    final email = user?.email ?? '';
    if (email.contains('@')) return email.split('@').first;
    return 'Friend';
  }

  ImageProvider? get _avatarImage {
    final photoUrl = _currentUser?.photoURL;
    if (_localImageFile != null) return FileImage(_localImageFile!);
    if (photoUrl != null && photoUrl.isNotEmpty) return NetworkImage(photoUrl);
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final user = _currentUser;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final muted = theme.textTheme.bodyMedium?.color?.withValues(alpha: 0.68);

    return Scaffold(
      backgroundColor: isDark ? AppTokens.brandNavy : const Color(0xFFF7F8FC),
      appBar: AppBar(
        centerTitle: false,
        title: const Text('My Profile'),
        backgroundColor: isDark
            ? AppTokens.brandSurfaceDark
            : AppTokens.brandBlue,
        foregroundColor: Colors.white,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        leading: widget.showCloseButton
            ? IconButton(
                icon: const Icon(Icons.close_rounded),
                onPressed: () => Navigator.pop(context),
              )
            : null,
      ),
      body: user == null
          ? const Center(child: Text('Not logged in'))
          : Stack(
              children: [
                ListView(
                  padding: const EdgeInsets.fromLTRB(20, 20, 20, 96),
                  children: [
                    Container(
                      padding: const EdgeInsets.all(24),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(32),
                        gradient: LinearGradient(
                          colors: isDark
                              ? [
                                  const Color(0xFF142033),
                                  const Color(0xFF0B2F66),
                                ]
                              : [
                                  const Color(0xFFFFFFFF),
                                  const Color(0xFFEAF1FF),
                                ],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        border: Border.all(
                          color: colorScheme.primary.withValues(alpha: 0.14),
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: colorScheme.primary.withValues(
                              alpha: isDark ? 0.22 : 0.10,
                            ),
                            blurRadius: 34,
                            offset: const Offset(0, 18),
                          ),
                        ],
                      ),
                      child: Column(
                        children: [
                          Stack(
                            clipBehavior: Clip.none,
                            children: [
                              CircleAvatar(
                                radius: 52,
                                backgroundColor: Colors.white.withValues(
                                  alpha: 0.14,
                                ),
                                backgroundImage: _avatarImage,
                                child: _avatarImage == null
                                    ? Text(
                                        _displayName.characters.first
                                            .toUpperCase(),
                                        style: TextStyle(
                                          fontSize: 34,
                                          fontWeight: FontWeight.w900,
                                          color: isDark
                                              ? Colors.white
                                              : colorScheme.primary,
                                        ),
                                      )
                                    : null,
                              ),
                              Positioned(
                                right: -4,
                                bottom: -4,
                                child: Material(
                                  color: colorScheme.primary,
                                  shape: const CircleBorder(),
                                  child: InkWell(
                                    customBorder: const CircleBorder(),
                                    onTap: _pickAndSaveImage,
                                    child: const Padding(
                                      padding: EdgeInsets.all(10),
                                      child: Icon(
                                        Icons.camera_alt_rounded,
                                        color: Colors.white,
                                        size: 20,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 18),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Flexible(
                                child: Text(
                                  _displayName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.headlineSmall
                                      ?.copyWith(fontWeight: FontWeight.w900),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Icon(
                                user.emailVerified
                                    ? Icons.verified_rounded
                                    : Icons.error_outline_rounded,
                                color: user.emailVerified
                                    ? AppTokens.interactiveBlue(
                                        Theme.of(context).brightness,
                                      )
                                    : Colors.orange,
                              ),
                              IconButton(
                                tooltip: 'Edit name',
                                onPressed: _showEditNameSheet,
                                icon: const Icon(Icons.edit_rounded),
                              ),
                            ],
                          ),
                          Text(
                            user.email ?? 'No email address',
                            style: theme.textTheme.bodyLarge?.copyWith(
                              color: muted,
                            ),
                          ),
                          const SizedBox(height: 18),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              color: isDark
                                  ? Colors.white.withValues(alpha: 0.08)
                                  : colorScheme.primary.withValues(alpha: 0.08),
                              borderRadius: BorderRadius.circular(18),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Flexible(
                                  child: Text(
                                    'Growing daily in faith.',
                                    textAlign: TextAlign.center,
                                    style: theme.textTheme.labelLarge?.copyWith(
                                      fontWeight: FontWeight.w800,
                                      color: isDark
                                          ? const Color(0xFFDBEAFE)
                                          : colorScheme.primary,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 18),
                    const ReadingStreakCard(),
                    const SizedBox(height: 18),
                    _ProfileInfoCard(
                      icon: Icons.highlight_alt_rounded,
                      title: 'My highlights',
                      subtitle:
                          'Open your saved highlights from lessons, Bible, EGW books, and devotionals.',
                      trailing: const _StatusPill(label: 'View'),
                      onTap: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => const AllHighlightsScreen(),
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: 12),
                    _ProfileInfoCard(
                      icon: Icons.volunteer_activism_rounded,
                      title: 'Support ministry',
                      subtitle:
                          'Partner with Advent Study Hub so more people can study, worship, and grow.',
                      trailing: const _StatusPill(label: 'Donate'),
                      onTap: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => const DonateScreen(),
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: 12),
                    _ProfileInfoCard(
                      icon: user.emailVerified
                          ? Icons.mark_email_read_rounded
                          : Icons.mark_email_unread_rounded,
                      title: user.emailVerified
                          ? 'Email verified'
                          : 'Verify your email',
                      subtitle: user.emailVerified
                          ? 'Your account email is verified.'
                          : 'Verification keeps your account easier to recover.',
                      trailing: user.emailVerified
                          ? const _StatusPill(label: 'Verified')
                          : TextButton(
                              onPressed: _sendVerificationEmail,
                              child: const Text('Send'),
                            ),
                      onTap: user.emailVerified ? null : _sendVerificationEmail,
                    ),
                    const SizedBox(height: 12),
                    _ProfileInfoCard(
                      icon: Icons.security_rounded,
                      title: 'Security settings',
                      subtitle:
                          'Send a password reset link and keep your account protected.',
                      trailing: const _StatusPill(label: 'Manage'),
                      onTap: _sendPasswordResetEmail,
                    ),
                    const SizedBox(height: 24),
                    _SignOutCard(onTap: _signOut),
                    const SizedBox(height: 10),
                    Text(
                      'Downloads remain on this device. Synced highlights will be restored when you sign in again.',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
                if (_isLoading)
                  Positioned.fill(
                    child: ColoredBox(
                      color: Colors.black.withValues(alpha: 0.18),
                      child: const Center(child: CircularProgressIndicator()),
                    ),
                  ),
              ],
            ),
    );
  }
}

class _ProfileInfoCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;

  const _ProfileInfoCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.trailing,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(26),
        child: Ink(
          padding: const EdgeInsets.all(17),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: isDark
                  ? [
                      Colors.white.withValues(alpha: 0.075),
                      Colors.white.withValues(alpha: 0.035),
                    ]
                  : [Colors.white, const Color(0xFFF4F7FF)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(26),
            border: Border.all(
              color: colorScheme.primary.withValues(
                alpha: isDark ? 0.12 : 0.10,
              ),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.20 : 0.055),
                blurRadius: 24,
                offset: const Offset(0, 14),
              ),
            ],
          ),
          child: Row(
            children: [
              Container(
                width: 50,
                height: 50,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      colorScheme.primary.withValues(alpha: 0.22),
                      AppTokens.accentCyan.withValues(
                        alpha: isDark ? 0.16 : 0.10,
                      ),
                    ],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Icon(icon, color: colorScheme.primary),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      subtitle,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.textTheme.bodySmall?.color?.withValues(
                          alpha: 0.68,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (trailing != null) ...[const SizedBox(width: 10), trailing!],
              if (onTap != null) ...[
                const SizedBox(width: 4),
                Icon(
                  Icons.chevron_right_rounded,
                  color: theme.colorScheme.onSurface.withValues(alpha: 0.6),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _SignOutCard extends StatelessWidget {
  final VoidCallback onTap;

  const _SignOutCard({required this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final danger = isDark ? const Color(0xFFFFB4AB) : const Color(0xFFB42318);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(24),
        child: Ink(
          height: 58,
          decoration: BoxDecoration(
            color: isDark
                ? danger.withValues(alpha: 0.12)
                : const Color(0xFFFFEDEA),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: danger.withValues(alpha: 0.22)),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.logout_rounded, color: danger),
              const SizedBox(width: 10),
              Text(
                'Sign Out',
                style: theme.textTheme.titleSmall?.copyWith(
                  color: danger,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StatusPill extends StatelessWidget {
  final String label;

  const _StatusPill({required this.label});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: colorScheme.primary.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: colorScheme.primary,
          fontWeight: FontWeight.w800,
          fontSize: 12,
        ),
      ),
    );
  }
}
