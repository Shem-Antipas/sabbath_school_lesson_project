import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';

/// Single Google/Firebase authentication path shared by login and registration.
///
/// Google Sign-In 7.x must be initialized exactly once. Firebase only needs the
/// Google ID token for authentication; additional profile/email authorization
/// scopes are not required here.
class GoogleAuthService {
  GoogleAuthService._();

  static const Duration _operationTimeout = Duration(seconds: 45);
  static const String _firebaseWebClientId =
      '118513129084-dgq1tnsgthnn8bihmvjq8gb32a166nhu.apps.googleusercontent.com';
  static Future<void>? _initialization;

  static Future<void> ensureInitialized() {
    return _initialization ??= _initialize();
  }

  static Future<void> _initialize() async {
    try {
      await GoogleSignIn.instance.initialize(
        serverClientId: _firebaseWebClientId,
      );
    } catch (_) {
      // Allow a later user action to retry a transient initialization failure.
      _initialization = null;
      rethrow;
    }
  }

  static Future<UserCredential> signIn() async {
    try {
      await ensureInitialized().timeout(_operationTimeout);

      final googleSignIn = GoogleSignIn.instance;
      if (!googleSignIn.supportsAuthenticate()) {
        throw const GoogleAuthException(
          'Google Sign-In is not available on this platform.',
        );
      }

      final account = await googleSignIn.authenticate().timeout(
        _operationTimeout,
      );
      final idToken = account.authentication.idToken;
      if (idToken == null || idToken.isEmpty) {
        throw const GoogleAuthException(
          'Google did not return a valid identity token. Please try again.',
        );
      }

      final credential = GoogleAuthProvider.credential(idToken: idToken);
      final result = await FirebaseAuth.instance
          .signInWithCredential(credential)
          .timeout(_operationTimeout);
      if (result.user == null) {
        throw const GoogleAuthException(
          'Google Sign-In completed without creating a Firebase session.',
        );
      }
      return result;
    } catch (error) {
      // Surface the raw native error in the debug console — the friendly
      // message shown to users intentionally hides these details, and they
      // are essential for diagnosing configuration failures (e.g. the
      // underlying Credential Manager / Play services error code).
      debugPrint('🔴 GoogleAuthService.signIn failed: ${_rawErrorForLog(error)}');
      rethrow;
    }
  }

  static String _rawErrorForLog(Object error) {
    if (error is GoogleSignInException) {
      return 'GoogleSignInException(code: ${error.code.name}, '
          'description: ${error.description}, details: ${error.details})';
    }
    if (error is FirebaseAuthException) {
      return 'FirebaseAuthException(code: ${error.code}, '
          'message: ${error.message})';
    }
    return '$error (${error.runtimeType})';
  }

  static String messageFor(Object error) {
    if (error is TimeoutException) {
      return 'Google Sign-In took too long. Check your connection and try again.';
    }
    if (error is GoogleAuthException) return error.message;
    if (error is GoogleSignInException) {
      final description = error.description ?? '';
      final details = error.details?.toString() ?? '';
      final diagnostic = [description, details]
          .where((part) => part.trim().isNotEmpty)
          .join(' ');
      switch (error.code) {
        case GoogleSignInExceptionCode.canceled:
          final lower = diagnostic.toLowerCase();
          if (diagnostic.contains('16:') ||
              lower.contains('configuration') ||
              lower.contains('developer_error') ||
              lower.contains('api_exception') ||
              lower.contains('cannot find') ||
              lower.contains('no credential')) {
            return 'Google Sign-In is not configured for this app build. Check the Android package name and signing SHA fingerprints in Firebase.';
          }
          return 'Google Sign-In was cancelled. If this happens after choosing an account, confirm the installed build fingerprint exists in Firebase.';
        case GoogleSignInExceptionCode.interrupted:
          return 'Google Sign-In was interrupted. Please try again.';
        case GoogleSignInExceptionCode.clientConfigurationError:
        case GoogleSignInExceptionCode.providerConfigurationError:
          return 'Google Sign-In is not configured for this app build. Check the app package name, OAuth client, and signing SHA fingerprints in Firebase.';
        case GoogleSignInExceptionCode.uiUnavailable:
          return 'Google Sign-In could not open. Please wait a moment and try again.';
        default:
          if (diagnostic.trim().isNotEmpty) {
            return 'Google Sign-In failed: $diagnostic';
          }
          return 'Google Sign-In failed. Please try again.';
      }
    }
    if (error is FirebaseAuthException) {
      switch (error.code) {
        case 'account-exists-with-different-credential':
          return 'An account already exists with this email. Sign in using its original method first.';
        case 'credential-already-in-use':
          return 'This Google account is already linked to another user.';
        case 'network-request-failed':
          return 'Network error. Check your connection and try again.';
        case 'operation-not-allowed':
          return 'Google Sign-In is not enabled for this Firebase project.';
        case 'invalid-credential':
          return 'Google returned an invalid credential. Please try again.';
        default:
          return error.message ?? 'Google Sign-In failed. Please try again.';
      }
    }

    final message = error.toString();
    if (message.contains('ApiException: 10') ||
        message.contains('DEVELOPER_ERROR')) {
      return 'Google Sign-In is not configured for this app build. Check the signing SHA fingerprints in Firebase.';
    }
    return 'Google Sign-In failed. Please try again.';
  }
}

class GoogleAuthException implements Exception {
  final String message;

  const GoogleAuthException(this.message);

  @override
  String toString() => message;
}
