import 'package:flutter/material.dart';

import 'login_screen.dart';

class OnboardingIntroScreen extends StatefulWidget {
  final VoidCallback onGetStarted;

  const OnboardingIntroScreen({super.key, required this.onGetStarted});

  @override
  State<OnboardingIntroScreen> createState() => _OnboardingIntroScreenState();
}

class _OnboardingIntroScreenState extends State<OnboardingIntroScreen> {
  static const _pageCount = 4;
  final PageController _controller = PageController();
  int _page = 0;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _next() {
    if (_page >= _pageCount - 1) {
      widget.onGetStarted();
      return;
    }
    _controller.nextPage(
      duration: const Duration(milliseconds: 420),
      curve: Curves.easeOutCubic,
    );
  }

  Future<void> _signIn() async {
    final signedIn = await Navigator.of(
      context,
    ).push<bool>(MaterialPageRoute(builder: (_) => const LoginScreen()));
    if (!mounted || signedIn != true) return;
    widget.onGetStarted();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF020B16),
      body: PageView(
        controller: _controller,
        onPageChanged: (index) => setState(() => _page = index),
        children: [
          _WelcomePage(page: _page, onSkip: widget.onGetStarted, onNext: _next),
          _FeaturePage(
            backgroundAsset: 'assets/onboarding/study-bible.jpg',
            icon: Icons.menu_book_rounded,
            title: const [
              _TitlePart('Study', false),
              _TitlePart('Anytime,', true),
              _TitlePart('Anywhere', true),
            ],
            description:
                'Access Sabbath School lessons, Bible reading, devotionals, hymns and a growing library of study resources.',
            page: _page,
            onSkip: widget.onGetStarted,
            onNext: _next,
          ),
          _FeaturePage(
            backgroundAsset: 'assets/onboarding/grow-mobile.jpg',
            icon: Icons.bar_chart_rounded,
            title: const [
              _TitlePart('Grow', false),
              _TitlePart('In Faith', true),
            ],
            description:
                'Build a daily rhythm with devotionals, study guides, reminders, highlights and tools that help faith take root.',
            page: _page,
            onSkip: widget.onGetStarted,
            onNext: _next,
          ),
          _FinalPage(
            page: _page,
            onGetStarted: widget.onGetStarted,
            onSignIn: _signIn,
          ),
        ],
      ),
    );
  }
}

class _WelcomePage extends StatelessWidget {
  final int page;
  final VoidCallback onSkip;
  final VoidCallback onNext;

  const _WelcomePage({
    required this.page,
    required this.onSkip,
    required this.onNext,
  });

  @override
  Widget build(BuildContext context) {
    return _PhotoPage(
      backgroundAsset: 'assets/onboarding/welcome-mountains.jpg',
      child: LayoutBuilder(
        builder: (context, constraints) {
          final compact = constraints.maxHeight < 680;
          return Padding(
            padding: EdgeInsets.fromLTRB(28, compact ? 22 : 42, 28, 20),
            child: Column(
              children: [
                const Spacer(flex: 2),
                Semantics(
                  header: true,
                  label: 'Advent Study Hub',
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _LogoBadge(compact: compact),
                      SizedBox(height: compact ? 14 : 18),
                      Text(
                        'Advent',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: compact ? 42 : 50,
                          height: 0.94,
                          fontWeight: FontWeight.w900,
                          letterSpacing: -1.2,
                        ),
                      ),
                      Text(
                        'Study Hub',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: _gold,
                          fontSize: compact ? 31 : 37,
                          height: 0.95,
                          fontWeight: FontWeight.w900,
                          letterSpacing: -0.8,
                        ),
                      ),
                    ],
                  ),
                ),
                const Spacer(flex: 3),
                const Text(
                  'STUDY   •   GROW   •   SHARE',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.6,
                  ),
                ),
                const SizedBox(height: 12),
                const Text(
                  'Your companion for deeper Bible study and a closer walk with Christ.',
                  textAlign: TextAlign.center,
                  style: _bodyStyle,
                ),
                SizedBox(height: compact ? 18 : 28),
                _PageNavigation(page: page, onSkip: onSkip, onNext: onNext),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _LogoBadge extends StatelessWidget {
  final bool compact;

  const _LogoBadge({required this.compact});

  @override
  Widget build(BuildContext context) {
    final size = compact ? 92.0 : 108.0;
    return Container(
      width: size,
      height: size,
      padding: EdgeInsets.all(compact ? 10 : 12),
      decoration: BoxDecoration(
        color: const Color(0xFF06275C),
        borderRadius: BorderRadius.circular(compact ? 23 : 27),
        border: Border.all(color: const Color(0x55FFFFFF), width: 1.2),
        boxShadow: const [
          BoxShadow(
            color: Color(0x77000000),
            blurRadius: 22,
            offset: Offset(0, 10),
          ),
        ],
      ),
      child: Image.asset(
        'assets/logo_splash_safe.png',
        fit: BoxFit.contain,
        filterQuality: FilterQuality.high,
      ),
    );
  }
}

class _FeaturePage extends StatelessWidget {
  final String backgroundAsset;
  final IconData icon;
  final List<_TitlePart> title;
  final String description;
  final int page;
  final VoidCallback onSkip;
  final VoidCallback onNext;

  const _FeaturePage({
    required this.backgroundAsset,
    required this.icon,
    required this.title,
    required this.description,
    required this.page,
    required this.onSkip,
    required this.onNext,
  });

  @override
  Widget build(BuildContext context) {
    return _PhotoPage(
      backgroundAsset: backgroundAsset,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final compact = constraints.maxHeight < 680;
          return Padding(
            padding: EdgeInsets.fromLTRB(28, 20, 28, compact ? 16 : 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Spacer(flex: 5),
                _GlassIcon(icon: icon, compact: compact),
                SizedBox(height: compact ? 12 : 18),
                _OnboardingTitle(parts: title, compact: compact),
                const SizedBox(height: 14),
                Text(description, style: _bodyStyle),
                SizedBox(height: compact ? 18 : 26),
                _PageNavigation(page: page, onSkip: onSkip, onNext: onNext),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _FinalPage extends StatelessWidget {
  final int page;
  final VoidCallback onGetStarted;
  final Future<void> Function() onSignIn;

  const _FinalPage({
    required this.page,
    required this.onGetStarted,
    required this.onSignIn,
  });

  @override
  Widget build(BuildContext context) {
    return _PhotoPage(
      backgroundAsset: 'assets/onboarding/share-community.jpg',
      child: LayoutBuilder(
        builder: (context, constraints) {
          final compact = constraints.maxHeight < 700;
          return Padding(
            padding: EdgeInsets.fromLTRB(28, 20, 28, compact ? 14 : 22),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Spacer(flex: 5),
                _GlassIcon(icon: Icons.groups_rounded, compact: compact),
                SizedBox(height: compact ? 10 : 16),
                _OnboardingTitle(
                  compact: compact,
                  parts: const [
                    _TitlePart('Share', false),
                    _TitlePart('The Journey', true),
                  ],
                ),
                const SizedBox(height: 12),
                const Text(
                  'Connect your study across devices and keep your highlights, notes and progress close wherever you go.',
                  style: _bodyStyle,
                ),
                SizedBox(height: compact ? 16 : 24),
                _FilledActionButton(
                  label: 'Get Started',
                  onPressed: onGetStarted,
                ),
                const SizedBox(height: 10),
                _OutlinedActionButton(label: 'Sign In', onPressed: onSignIn),
                const SizedBox(height: 14),
                Row(
                  children: [
                    _PageDots(page: page),
                    const SizedBox(width: 12),
                    const Expanded(
                      child: Text(
                        'Explore Bible study resources',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.end,
                        style: TextStyle(
                          color: Color(0xFFCED7E2),
                          fontSize: 11,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _PhotoPage extends StatelessWidget {
  final String backgroundAsset;
  final Widget child;

  const _PhotoPage({required this.backgroundAsset, required this.child});

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        Image.asset(
          backgroundAsset,
          fit: BoxFit.cover,
          filterQuality: FilterQuality.medium,
          errorBuilder: (_, _, _) => const ColoredBox(color: Color(0xFF061528)),
        ),
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              stops: [0, 0.38, 0.68, 1],
              colors: [
                Color(0x22020B16),
                Color(0x18020B16),
                Color(0xB8020B16),
                Color(0xFF020B16),
              ],
            ),
          ),
        ),
        SafeArea(child: child),
      ],
    );
  }
}

class _OnboardingTitle extends StatelessWidget {
  final List<_TitlePart> parts;
  final bool compact;

  const _OnboardingTitle({required this.parts, required this.compact});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      header: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: parts
            .map(
              (part) => Text(
                part.text,
                style: TextStyle(
                  color: part.highlighted ? _gold : Colors.white,
                  fontSize: compact ? 30 : 36,
                  height: 1.02,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.8,
                ),
              ),
            )
            .toList(),
      ),
    );
  }
}

class _GlassIcon extends StatelessWidget {
  final IconData icon;
  final bool compact;

  const _GlassIcon({required this.icon, required this.compact});

  @override
  Widget build(BuildContext context) {
    final size = compact ? 54.0 : 64.0;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: const Color(0xCC08213A),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xAA8EB1CF), width: 1.2),
        boxShadow: const [
          BoxShadow(
            color: Color(0x55000000),
            blurRadius: 18,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: Icon(icon, color: Colors.white, size: compact ? 28 : 32),
    );
  }
}

class _PageNavigation extends StatelessWidget {
  final int page;
  final VoidCallback onSkip;
  final VoidCallback onNext;

  const _PageNavigation({
    required this.page,
    required this.onSkip,
    required this.onNext,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        TextButton(
          onPressed: onSkip,
          style: TextButton.styleFrom(
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: 0, vertical: 12),
          ),
          child: const Text('Skip', style: TextStyle(fontSize: 14)),
        ),
        const Spacer(),
        _PageDots(page: page),
        const Spacer(),
        Semantics(
          button: true,
          label: 'Next onboarding page',
          child: InkWell(
            onTap: onNext,
            borderRadius: BorderRadius.circular(999),
            child: Ink(
              width: 58,
              height: 58,
              decoration: const BoxDecoration(
                color: _gold,
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: Color(0x55FF9F1A),
                    blurRadius: 20,
                    offset: Offset(0, 8),
                  ),
                ],
              ),
              child: const Icon(
                Icons.arrow_forward_rounded,
                color: Color(0xFF04101D),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _PageDots extends StatelessWidget {
  final int page;

  const _PageDots({required this.page});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Page ${page + 1} of 4',
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: List.generate(4, (index) {
          final active = index == page;
          return AnimatedContainer(
            duration: const Duration(milliseconds: 240),
            margin: const EdgeInsets.symmetric(horizontal: 4),
            width: active ? 10 : 8,
            height: active ? 10 : 8,
            decoration: BoxDecoration(
              color: active ? _gold : const Color(0x668B9BAA),
              shape: BoxShape.circle,
              border: active
                  ? null
                  : Border.all(color: const Color(0x998B9BAA), width: 1),
            ),
          );
        }),
      ),
    );
  }
}

class _FilledActionButton extends StatelessWidget {
  final String label;
  final VoidCallback onPressed;

  const _FilledActionButton({required this.label, required this.onPressed});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      height: 54,
      child: FilledButton(
        onPressed: onPressed,
        style: FilledButton.styleFrom(
          backgroundColor: _gold,
          foregroundColor: const Color(0xFF04101D),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(28),
          ),
          textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
        child: Text(label),
      ),
    );
  }
}

class _OutlinedActionButton extends StatelessWidget {
  final String label;
  final Future<void> Function() onPressed;

  const _OutlinedActionButton({required this.label, required this.onPressed});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      height: 52,
      child: OutlinedButton(
        onPressed: onPressed,
        style: OutlinedButton.styleFrom(
          foregroundColor: Colors.white,
          side: const BorderSide(color: Color(0xFFD6E0EA)),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(27),
          ),
          textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
        ),
        child: Text(label),
      ),
    );
  }
}

class _TitlePart {
  final String text;
  final bool highlighted;

  const _TitlePart(this.text, this.highlighted);
}

const _gold = Color(0xFFFFA51F);

const _bodyStyle = TextStyle(
  color: Color(0xFFE4EAF0),
  fontSize: 15,
  height: 1.45,
  fontWeight: FontWeight.w400,
);
