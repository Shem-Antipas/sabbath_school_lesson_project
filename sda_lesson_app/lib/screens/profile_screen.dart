import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'all_highlights_screen.dart';
import 'donate_screen.dart';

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
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (context) {
        final bottom = MediaQuery.of(context).viewInsets.bottom;
        return Padding(
          padding: EdgeInsets.fromLTRB(24, 8, 24, bottom + 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Edit display name',
                style: Theme.of(
                  context,
                ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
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
                height: 50,
                child: FilledButton(
                  onPressed: () {
                    Navigator.pop(context);
                    _updateName(controller.text);
                  },
                  child: const Text('Save changes'),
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

  Future<void> _signOut() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Sign out?'),
        content: const Text(
          'Your local downloads stay on this device. Synced highlights remain available when you sign in again.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton.tonalIcon(
            onPressed: () => Navigator.pop(context, true),
            icon: const Icon(Icons.logout_rounded),
            label: const Text('Sign out'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;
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
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Signed out successfully.')));
  }

  void _showSnack(String message, {bool success = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: success ? Colors.green : Colors.redAccent,
      ),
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
    final surface = isDark ? const Color(0xFF181B22) : Colors.white;
    final muted = theme.textTheme.bodyMedium?.color?.withValues(alpha: 0.68);

    return Scaffold(
      backgroundColor: isDark
          ? const Color(0xFF101216)
          : const Color(0xFFF7F8FC),
      appBar: AppBar(
        centerTitle: true,
        title: const Text('My Profile'),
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
                  padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
                  children: [
                    Container(
                      padding: const EdgeInsets.all(22),
                      decoration: BoxDecoration(
                        color: surface,
                        borderRadius: BorderRadius.circular(28),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(
                              alpha: isDark ? 0.18 : 0.06,
                            ),
                            blurRadius: 22,
                            offset: const Offset(0, 10),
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
                                backgroundColor: colorScheme.primary.withValues(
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
                                          color: colorScheme.primary,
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
                                    ? Colors.blueAccent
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
                        ],
                      ),
                    ),
                    const SizedBox(height: 18),
                    _ProfileInfoCard(
                      icon: Icons.cloud_done_rounded,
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
                          ? null
                          : TextButton(
                              onPressed: _sendVerificationEmail,
                              child: const Text('Send'),
                            ),
                    ),
                    const SizedBox(height: 12),
                    const _ProfileInfoCard(
                      icon: Icons.security_rounded,
                      title: 'Account security',
                      subtitle:
                          'Use a strong password and keep your email up to date.',
                      trailing: null,
                    ),
                    const SizedBox(height: 24),
                    SizedBox(
                      height: 54,
                      child: FilledButton.icon(
                        onPressed: _signOut,
                        style: FilledButton.styleFrom(
                          backgroundColor: Colors.redAccent,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(18),
                          ),
                        ),
                        icon: const Icon(Icons.logout_rounded),
                        label: const Text('Sign Out'),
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
        borderRadius: BorderRadius.circular(22),
        child: Ink(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF181B22) : Colors.white,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(
              color: colorScheme.outlineVariant.withValues(
                alpha: isDark ? 0.22 : 0.5,
              ),
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: colorScheme.primary.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(15),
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
