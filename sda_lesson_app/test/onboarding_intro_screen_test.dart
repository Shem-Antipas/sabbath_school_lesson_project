import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sda_lesson_app/screens/onboarding_intro_screen.dart';

void main() {
  Future<void> reachFinalPage(WidgetTester tester) async {
    for (var i = 0; i < 3; i++) {
      await tester.tap(find.byIcon(Icons.arrow_forward_rounded));
      await tester.pumpAndSettle();
    }
  }

  testWidgets('presents the four-stage onboarding journey', (tester) async {
    var started = false;
    await tester.pumpWidget(
      MaterialApp(
        home: OnboardingIntroScreen(onGetStarted: () => started = true),
      ),
    );

    expect(
      find.image(const AssetImage('assets/logo_splash_safe.png')),
      findsOneWidget,
    );

    await tester.tap(find.byIcon(Icons.arrow_forward_rounded));
    await tester.pumpAndSettle();
    expect(find.text('Anytime,'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.arrow_forward_rounded));
    await tester.pumpAndSettle();
    expect(find.text('In Faith'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.arrow_forward_rounded));
    await tester.pumpAndSettle();
    expect(find.text('The Journey'), findsOneWidget);

    await tester.tap(find.text('Get Started'));
    expect(started, isTrue);
  });

  testWidgets('final-page Sign In opens the shared login screen', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(home: OnboardingIntroScreen(onGetStarted: () {})),
    );

    await reachFinalPage(tester);
    await tester.tap(find.text('Sign In'));
    await tester.pumpAndSettle();

    expect(find.text('Welcome back'), findsOneWidget);
    expect(find.text('Continue with Google'), findsOneWidget);
  });

  testWidgets('renders every page without overflow on a compact phone', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 667);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(home: OnboardingIntroScreen(onGetStarted: () {})),
    );
    expect(tester.takeException(), isNull);

    for (var i = 0; i < 3; i++) {
      await tester.tap(find.byIcon(Icons.arrow_forward_rounded));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }

    expect(find.text('Get Started'), findsOneWidget);
    expect(find.text('Sign In'), findsOneWidget);
  });
}
