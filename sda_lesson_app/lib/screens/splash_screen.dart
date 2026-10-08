import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../services/app_resume_state_service.dart';
import 'main_navigation.dart';
import 'onboarding_intro_screen.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _logoScale;
  late final Animation<double> _logoOpacity;
  late final Animation<double> _logoSlideY;
  late final Animation<double> _brandOpacity;
  String _versionLabel = 'v2.0.0';

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1800),
    );
    _logoScale = Tween<double>(begin: 0.92, end: 1.0).animate(
      CurvedAnimation(
        parent: _controller,
        curve: const Interval(0.1, 0.75, curve: Curves.easeOutBack),
      ),
    );
    _logoOpacity = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.0, 0.45, curve: Curves.easeOut),
    );
    _logoSlideY = Tween<double>(begin: 18.0, end: 0.0).animate(
      CurvedAnimation(
        parent: _controller,
        curve: const Interval(0.05, 0.6, curve: Curves.easeOutCubic),
      ),
    );
    _brandOpacity = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.55, 1.0, curve: Curves.easeIn),
    );
    _controller.forward();
    _loadVersionLabel();
    _navigateToHome();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    precacheImage(const AssetImage('assets/logo_splash_safe.png'), context);
    precacheImage(const AssetImage('assets/branding.png'), context);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _navigateToHome() async {
    // Load the resume state first — it is a fast local read and tells us
    // whether this launch is a background-kill restart. Those skip the
    // branding delay so returning to the app feels instant.
    final resumeState = await AppResumeStateService.loadForLaunch();
    final pausedAgo = resumeState.pausedAgo;
    final isQuickResume =
        pausedAgo != null && pausedAgo <= AppResumeStateService.quickResumeWindow;

    await Future.delayed(
      Duration(milliseconds: isQuickResume ? 350 : 2600),
    );
    if (!mounted) return;

    final prefs = await SharedPreferences.getInstance();
    final onboardingDone = prefs.getBool('onboarding_completed') ?? false;

    if (!mounted) return;

    if (!onboardingDone) {
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (context) => OnboardingIntroScreen(
            onGetStarted: () async {
              await prefs.setBool('onboarding_completed', true);
              if (!context.mounted) return;
              Navigator.pushReplacement(
                context,
                MaterialPageRoute(
                  builder: (_) => MainNavigation(
                    initialIndex: resumeState.tabIndex,
                    initialLessonIndex: resumeState.reader?.lessonIndex,
                    initialLessonTitle: resumeState.reader?.lessonTitle,
                    initialResumeResource: resumeState.resource,
                  ),
                ),
              );
            },
          ),
        ),
      );
      return;
    }

    Navigator.pushReplacement(
      context,
      MaterialPageRoute(
        builder: (context) => MainNavigation(
          initialIndex: resumeState.tabIndex,
          initialLessonIndex: resumeState.reader?.lessonIndex,
          initialLessonTitle: resumeState.reader?.lessonTitle,
          initialResumeResource: resumeState.resource,
        ),
      ),
    );
  }

  Future<void> _loadVersionLabel() async {
    try {
      final info = await PackageInfo.fromPlatform();
      if (!mounted) return;
      setState(() => _versionLabel = 'v${info.version}');
    } catch (_) {
      // Keep fallback label.
    }
  }

  @override
  Widget build(BuildContext context) {
    final brandWidth = (MediaQuery.of(context).size.width * 0.24)
        .clamp(88.0, 112.0)
        .toDouble();

    return Scaffold(
      backgroundColor: const Color(0xFF06275C),
      body: Stack(
        fit: StackFit.expand,
        children: [
          Center(
            child: AnimatedBuilder(
              animation: _controller,
              builder: (context, _) {
                return Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Opacity(
                      opacity: _logoOpacity.value,
                      child: Transform.translate(
                        offset: Offset(0, _logoSlideY.value),
                        child: Transform.scale(
                          scale: _logoScale.value,
                          child: Image.asset(
                            'assets/logo_splash_safe.png',
                            width: 240,
                            height: 240,
                            fit: BoxFit.contain,
                            errorBuilder: (c, e, s) => const Icon(
                              Icons.apps,
                              size: 92,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 30),
                    const CircularProgressIndicator(
                      color: Colors.white,
                      strokeWidth: 3,
                    ),
                  ],
                );
              },
            ),
          ),

          Align(
            alignment: Alignment.bottomCenter,
            child: FadeTransition(
              opacity: _brandOpacity,
              child: SafeArea(
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 30.0),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text(
                        "Powered by",
                        style: TextStyle(
                          color: Colors.white70,
                          fontSize: 10,
                          letterSpacing: 0.9,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Image.asset(
                        'assets/branding.png',
                        width: brandWidth,
                        fit: BoxFit.contain,
                        errorBuilder: (c, e, s) => const Text(
                          "INKWELL CREATIONS",
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                            fontSize: 10,
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        _versionLabel,
                        style: const TextStyle(
                          color: Colors.white24,
                          fontSize: 9,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
