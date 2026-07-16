import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../services/sync_service.dart';
import '../theme/app_theme.dart';
import '../theme/app_colors.dart';
import '../widgets/connection_error_card.dart';

class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key});

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  static const Duration _authOperationTimeout = Duration(seconds: 25);
  static bool _googleSignInInitialized = false;

  bool _isPasswordVisible = false;
  bool _isLoading = false;

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  void _showAuthSnack(
    String message, {
    ModernFeedbackType type = ModernFeedbackType.error,
  }) {
    if (!mounted) return;
    showModernSnack(
      context,
      message,
      type: type,
      duration: const Duration(seconds: 6),
    );
  }

  String _friendlyGoogleError(Object error) {
    final err = error.toString();
    if (err.contains('ApiException: 10') ||
        err.contains('com.google.android.gms.common.api: 10') ||
        err.contains('DEVELOPER_ERROR')) {
      return 'Google Sign-In is not configured for this app build. Add the app SHA fingerprints in Firebase and download a fresh google-services.json.';
    }
    if (error is TimeoutException) {
      return 'Google Sign-In took too long. Check your connection and try again.';
    }
    if (err.contains('network_error') ||
        err.contains('network') ||
        err.contains('network-request-failed')) {
      return 'Network error. Check your connection and try again.';
    }
    return 'Google Sign-In failed. Please try again.';
  }

  Future<void> _finishGoogleSuccess({
    String message = 'Signed in with Google successfully.',
  }) async {
    await SyncService.restoreOnLogin();
    if (!mounted) return;
    showModernSnack(context, message, type: ModernFeedbackType.success);
    Navigator.of(context).pop(true);
  }

  Future<void> _ensureGoogleSignInInitialized() async {
    if (!_googleSignInInitialized) {
      await GoogleSignIn.instance.initialize();
      _googleSignInInitialized = true;
    }
  }

  Future<void> _signInWithGoogle() async {
    setState(() => _isLoading = true);

    try {
      await _ensureGoogleSignInInitialized();
      final GoogleSignInAccount googleUser = await GoogleSignIn.instance
          .authenticate()
          .timeout(_authOperationTimeout);

      final GoogleSignInAuthentication googleAuth = googleUser.authentication;
      final GoogleSignInClientAuthorization? authz = await googleUser
          .authorizationClient
          .authorizationForScopes(['email', 'profile']);
      final AuthCredential credential = GoogleAuthProvider.credential(
        idToken: googleAuth.idToken,
        accessToken: authz?.accessToken,
      );

      await FirebaseAuth.instance
          .signInWithCredential(credential)
          .timeout(_authOperationTimeout);
      await _finishGoogleSuccess();
    } catch (e) {
      if (e.toString().contains('PigeonUserDetails') ||
          e.toString().contains('List<Object?>')) {
        await _finishGoogleSuccess();
        return;
      }
      _showAuthSnack(_friendlyGoogleError(e));
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _handleRegister() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _isLoading = true);

    try {
      final credential = await FirebaseAuth.instance
          .createUserWithEmailAndPassword(
            email: _emailController.text.trim(),
            password: _passwordController.text.trim(),
          )
          .timeout(_authOperationTimeout);

      if (credential.user != null) {
        await credential.user!.updateDisplayName(_nameController.text.trim());
        if (!credential.user!.emailVerified) {
          await credential.user!.sendEmailVerification();
        }
        await credential.user!.reload();
      }

      if (mounted) {
        showModernSnack(
          context,
          'Account created. Please check your email to verify.',
          type: ModernFeedbackType.success,
          duration: const Duration(seconds: 5),
        );
        Navigator.pop(context, true);
      }
    } on FirebaseAuthException catch (e) {
      String message = 'Registration failed.';
      if (e.code == 'weak-password') {
        message = 'The password provided is too weak.';
      } else if (e.code == 'email-already-in-use') {
        message = 'The account already exists for that email.';
      } else if (e.code == 'invalid-email') {
        message = 'The email address is not valid.';
      } else if (e.code == 'network-request-failed') {
        message = 'Check your internet connection and try again.';
      }
      _showAuthSnack(message);
    } on TimeoutException {
      _showAuthSnack(
        'Registration took too long. Check your connection and try again.',
      );
    } catch (e) {
      if (e.toString().contains('List<Object?>') ||
          e.toString().contains('PigeonUserDetails')) {
        if (mounted) {
          showModernSnack(
            context,
            'Account created. Please verify your email.',
            type: ModernFeedbackType.success,
          );
          Navigator.pop(context, true);
        }
      } else {
        _showAuthSnack('Error: ${e.toString()}');
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final appColors = Theme.of(context).extension<AppColors>();
    final isDark = theme.brightness == Brightness.dark;
    final textColor = isDark ? Colors.white : appColors!.accent;
    final bgGradient = isDark
        ? const [AppTokens.brandNavy, Color(0xFF0B1424), Color(0xFF101722)]
        : const [Color(0xFFF5F8FF), Colors.white, Color(0xFFEAF1FF)];

    return Scaffold(
      body: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: bgGradient,
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
          ),
        ),
        child: SafeArea(
          child: Stack(
            children: [
              Positioned(
                right: -90,
                top: -80,
                child: Container(
                  width: 220,
                  height: 220,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: AppTokens.accentCyan.withValues(alpha: 0.12),
                  ),
                ),
              ),
              SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 12, 24, 32),
                child: Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      IconButton(
                        icon: Icon(Icons.arrow_back_rounded, color: textColor),
                        onPressed: () => Navigator.pop(context),
                      ),
                      const SizedBox(height: 18),
                      Container(
                        width: 72,
                        height: 72,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(26),
                          gradient: LinearGradient(
                            colors: [appColors!.accent, AppTokens.accentCyan],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: AppTokens.accentCyan.withValues(
                                alpha: 0.22,
                              ),
                              blurRadius: 26,
                              offset: const Offset(0, 14),
                            ),
                          ],
                        ),
                        child: const Icon(
                          Icons.auto_awesome_rounded,
                          color: Colors.white,
                          size: 34,
                        ),
                      ),
                      const SizedBox(height: 26),
                      Text(
                        'Create account',
                        style: theme.textTheme.displaySmall?.copyWith(
                          color: textColor,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.8,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Save highlights, notes, and your study journey across devices.',
                        style: theme.textTheme.bodyLarge?.copyWith(
                          color: theme.colorScheme.onSurface.withValues(
                            alpha: 0.62,
                          ),
                          height: 1.45,
                        ),
                      ),
                      const SizedBox(height: 30),
                      _buildSocialButton(
                        icon: FaIcon(
                          FontAwesomeIcons.google,
                          color: Colors.red,
                          size: 20,
                        ),
                        label: 'Sign up with Google',
                        color: Colors.red,
                        onTap: _isLoading ? () {} : _signInWithGoogle,
                      ),
                      const SizedBox(height: 14),
                      _buildSocialButton(
                        icon: FaIcon(
                          FontAwesomeIcons.microsoft,
                          color: const Color(0xFF00A4EF),
                          size: 20,
                        ),
                        label: 'Sign up with Microsoft',
                        color: const Color(0xFF00A4EF),
                        onTap: () {},
                      ),
                      const SizedBox(height: 28),
                      Row(
                        children: [
                          Expanded(
                            child: Divider(
                              color: theme.colorScheme.outlineVariant,
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            child: Text(
                              'OR',
                              style: theme.textTheme.labelMedium?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          Expanded(
                            child: Divider(
                              color: theme.colorScheme.outlineVariant,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 28),
                      TextFormField(
                        controller: _nameController,
                        validator: (value) =>
                            (value == null || value.length < 2)
                            ? 'Please enter a valid name'
                            : null,
                        decoration: const InputDecoration(
                          labelText: 'Full name',
                          prefixIcon: Icon(Icons.person_outline_rounded),
                        ),
                      ),
                      const SizedBox(height: 14),
                      TextFormField(
                        controller: _emailController,
                        keyboardType: TextInputType.emailAddress,
                        validator: (value) {
                          if (value == null || value.isEmpty) {
                            return 'Please enter an email';
                          }
                          final emailRegex = RegExp(
                            r"^[a-zA-Z0-9.a-zA-Z0-9.!#\$%&'*+-/=?^_`{|}~]+@[a-zA-Z0-9]+\.[a-zA-Z]+",
                          );
                          if (!emailRegex.hasMatch(value)) {
                            return 'Enter a valid email address';
                          }
                          return null;
                        },
                        decoration: const InputDecoration(
                          labelText: 'Email',
                          prefixIcon: Icon(Icons.email_outlined),
                        ),
                      ),
                      const SizedBox(height: 14),
                      TextFormField(
                        controller: _passwordController,
                        obscureText: !_isPasswordVisible,
                        validator: (value) =>
                            (value == null || value.length < 6)
                            ? 'Password must be at least 6 chars'
                            : null,
                        decoration: InputDecoration(
                          labelText: 'Password',
                          prefixIcon: const Icon(Icons.lock_outline),
                          suffixIcon: IconButton(
                            icon: Icon(
                              _isPasswordVisible
                                  ? Icons.visibility
                                  : Icons.visibility_off,
                            ),
                            onPressed: () => setState(
                              () => _isPasswordVisible = !_isPasswordVisible,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 26),
                      SizedBox(
                        width: double.infinity,
                        height: 56,
                        child: FilledButton(
                          onPressed: _isLoading ? null : _handleRegister,
                          child: _isLoading
                              ? const SizedBox(
                                  height: 20,
                                  width: 20,
                                  child: CircularProgressIndicator(
                                    color: Colors.white,
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Text('Create Account'),
                        ),
                      ),
                      const SizedBox(height: 18),
                      Center(
                        child: TextButton(
                          onPressed: () => Navigator.pop(context),
                          child: Text.rich(
                            TextSpan(
                              text: 'Already have an account? ',
                              children: [
                                TextSpan(
                                  text: 'Log in',
                                  style: TextStyle(
                                    color: textColor,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSocialButton({
    required Widget icon,
    required String label,
    required Color color,
    required VoidCallback onTap,
  }) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Ink(
          padding: const EdgeInsets.symmetric(vertical: 15, horizontal: 16),
          decoration: BoxDecoration(
            color: isDark ? Colors.white.withValues(alpha: 0.06) : Colors.white,
            border: Border.all(
              color: theme.colorScheme.primary.withValues(
                alpha: isDark ? 0.18 : 0.10,
              ),
            ),
            borderRadius: BorderRadius.circular(20),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.12 : 0.04),
                blurRadius: 18,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              icon,
              const SizedBox(width: 12),
              Text(
                label,
                style: theme.textTheme.titleSmall?.copyWith(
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
