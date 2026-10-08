import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:sda_lesson_app/services/google_auth_service.dart';

void main() {
  test('reports a canceled Google flow without calling it a failure', () {
    const error = GoogleSignInException(
      code: GoogleSignInExceptionCode.canceled,
    );

    expect(
      GoogleAuthService.messageFor(error),
      contains('Google Sign-In was cancelled'),
    );
  });

  test('reports config-shaped Google cancellations clearly', () {
    const error = GoogleSignInException(
      code: GoogleSignInExceptionCode.canceled,
      description: '16: Cannot find a matching credential.',
    );

    expect(
      GoogleAuthService.messageFor(error),
      contains('not configured for this app build'),
    );
  });

  test('reports OAuth client configuration errors clearly', () {
    const error = GoogleSignInException(
      code: GoogleSignInExceptionCode.clientConfigurationError,
    );

    expect(
      GoogleAuthService.messageFor(error),
      contains('signing SHA fingerprints'),
    );
  });
}
