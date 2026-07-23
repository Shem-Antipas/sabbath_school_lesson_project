import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import 'login_screen.dart';
import 'register_screen.dart';

/// Informational onboarding flow: introduces the app and its features.
/// Contains no sign-in/registration logic itself — account creation is a
/// quiet footnote on the final screen, not the point of the flow.
class OnboardingIntroScreen extends StatefulWidget {
  final VoidCallback onGetStarted;

  const OnboardingIntroScreen({super.key, required this.onGetStarted});

  @override
  State<OnboardingIntroScreen> createState() => _OnboardingIntroScreenState();
}

class _Feature {
  final IconData? icon;
  final String label;
  final String? imageAsset;
  const _Feature(this.icon, this.label, {this.imageAsset});
}

const _features = <_Feature>[
  _Feature(Icons.auto_stories_rounded, 'Sabbath School Lessons',
      imageAsset: 'assets/Images/lesson.png'),
  _Feature(Icons.local_library_rounded, 'EGW Library',
      imageAsset: 'assets/Images/egw.png'),
  _Feature(Icons.wb_twilight_rounded, 'Devotionals',
      imageAsset: 'assets/Images/devotionals/ag_cover.png'),
  _Feature(Icons.music_note_rounded, 'Hymnal',
      imageAsset: 'assets/Images/hymns.png'),
  _Feature(Icons.menu_book_rounded, 'Bible',
      imageAsset: 'assets/Images/bible.png'),
  _Feature(Icons.public_rounded, 'Mission Stories',
      imageAsset: 'assets/Images/mission-stories.png'),
  _Feature(Icons.groups_rounded, 'Children & Youth',
      imageAsset: 'assets/Images/kids-&-youth.png'),
  _Feature(Icons.bookmark_rounded, 'Highlights & Streaks',
      imageAsset: 'assets/Images/ah_cover.png'),
];

/// On dark backgrounds the deep navy accent (#06275C) vanishes.
/// Use white for accent text/icons so the UI stays readable.
Color _accentFor(BuildContext context) {
  final appColors = Theme.of(context).extension<AppColors>();
  final bg = appColors?.background ?? Theme.of(context).scaffoldBackgroundColor;
  return ThemeData.estimateBrightnessForColor(bg) == Brightness.dark
      ? Colors.white
      : (appColors?.accent ?? Theme.of(context).colorScheme.primary);
}

/// Buttons stay deep blue in dark mode.
Color _buttonAccentFor(BuildContext context) {
  final appColors = Theme.of(context).extension<AppColors>();
  return appColors?.accent ?? Theme.of(context).colorScheme.primary;
}

class _OnboardingIntroScreenState extends State<OnboardingIntroScreen> {
  final PageController _controller = PageController();
  int _page = 0;

  static const _pageCount = 4;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _next() {
    if (_page == _pageCount - 1) return;
    _controller.nextPage(
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOutCubic,
    );
  }

  void _back() {
    if (_page == 0) return;
    _controller.previousPage(
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final appColors = Theme.of(context).extension<AppColors>();
    final accent = _accentFor(context);

    return Scaffold(
      backgroundColor: appColors?.background,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  _page > 0
                      ? _TextNavButton(
                          label: 'Back',
                          leadingIcon: Icons.arrow_back_ios_new_rounded,
                          onTap: _back,
                          accent: accent,
                        )
                      : const SizedBox(width: 60),
                  if (_page < _pageCount - 1)
                    _TextNavButton(
                        label: 'Skip', onTap: widget.onGetStarted, accent: accent)
                  else
                    const SizedBox(width: 60),
                ],
              ),
            ),
            Expanded(
              child: PageView(
                controller: _controller,
                onPageChanged: (i) => setState(() => _page = i),
                children: [
                  const _WelcomeSlide(),
                  const _FeatureGridSlide(),
                  const _OfflineSlide(),
                  _GetStartedSlide(
                    onGetStarted: widget.onGetStarted,
                    onCreateAccount: () {
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => const RegisterScreen(),
                        ),
                      );
                    },
                    onSignIn: () {
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => const LoginScreen(),
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
              child: Column(
                children: [
                  _Dots(count: _pageCount, index: _page, accent: accent),
                  const SizedBox(height: 16),
                  if (_page < _pageCount - 1)
                    _PrimaryButton(
                        label: 'Next',
                        onTap: _next,
                        accent: _buttonAccentFor(context)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ─────────────────────────── shared pieces ────────────────────────────

class _TextNavButton extends StatelessWidget {
  final String label;
  final IconData? leadingIcon;
  final VoidCallback onTap;
  final Color accent;

  const _TextNavButton({
    required this.label,
    required this.onTap,
    required this.accent,
    this.leadingIcon,
  });

  @override
  Widget build(BuildContext context) {
    return TextButton(
      onPressed: onTap,
      style: TextButton.styleFrom(
        foregroundColor: accent,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (leadingIcon != null) ...[
            Icon(leadingIcon, size: 14),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
          ),
        ],
      ),
    );
  }
}

class _Dots extends StatelessWidget {
  final int count;
  final int index;
  final Color accent;
  const _Dots({required this.count, required this.index, required this.accent});

  @override
  Widget build(BuildContext context) {
    final appColors = Theme.of(context).extension<AppColors>();
    final inactive = appColors?.border ?? Colors.grey.shade300;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: List.generate(count, (i) {
        final active = i == index;
        return AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          margin: const EdgeInsets.symmetric(horizontal: 3),
          width: active ? 20 : 6,
          height: 6,
          decoration: BoxDecoration(
            color: active ? accent : inactive,
            borderRadius: BorderRadius.circular(999),
          ),
        );
      }),
    );
  }
}

class _PrimaryButton extends StatelessWidget {
  final String label;
  final VoidCallback onTap;
  final Color accent;
  const _PrimaryButton({
    required this.label,
    required this.onTap,
    required this.accent,
  });

  @override
  Widget build(BuildContext context) {
    final appColors = Theme.of(context).extension<AppColors>();
    return SizedBox(
      width: double.infinity,
      child: ElevatedButton(
        onPressed: onTap,
        style: ElevatedButton.styleFrom(
          backgroundColor: accent,
          foregroundColor: appColors?.onAccent ?? Colors.white,
          padding: const EdgeInsets.symmetric(vertical: 16),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
          ),
          elevation: 0,
        ),
        child: Text(
          label,
          style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600),
        ),
      ),
    );
  }
}

// ─────────────────────────── screen 1: welcome ────────────────────────

class _WelcomeSlide extends StatelessWidget {
  const _WelcomeSlide();

  @override
  Widget build(BuildContext context) {
    final appColors = Theme.of(context).extension<AppColors>();
    final textPrimary =
        appColors?.textPrimary ?? Theme.of(context).colorScheme.onSurface;
    final textSecondary = appColors?.textSecondary ?? Colors.grey;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 28),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            padding: Theme.of(context).brightness == Brightness.dark
                ? EdgeInsets.zero
                : const EdgeInsets.all(10),
            decoration: Theme.of(context).brightness == Brightness.dark
                ? null
                : BoxDecoration(
                    color: appColors?.accent ?? const Color(0xFF06275C),
                    borderRadius: BorderRadius.circular(24),
                  ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: Image.asset(
                'assets/logo.png',
                width: 88,
                height: 88,
                fit: BoxFit.cover,
              ),
            ),
          ),
          const SizedBox(height: 22),
          Text(
            'Advent Study Hub',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 25,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.2,
              color: textPrimary,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            'Sabbath School lessons, the Bible, hymns and more — '
            'in one place, wherever you study.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 14,
              height: 1.65,
              color: textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────── screen 2: feature grid ────────────────────

class _FeatureHeroBanner extends StatelessWidget {
  final Color accent;
  const _FeatureHeroBanner({required this.accent});

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: Image.asset(
        'assets/Images/bible.png',
        width: double.infinity,
        height: 140,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => Container(
          width: double.infinity,
          height: 140,
          decoration: BoxDecoration(
            color: accent.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Icon(Icons.auto_stories_rounded, size: 48, color: accent),
        ),
      ),
    );
  }
}

class _FeatureGridSlide extends StatelessWidget {
  const _FeatureGridSlide();

  @override
  Widget build(BuildContext context) {
    final appColors = Theme.of(context).extension<AppColors>();
    final textPrimary =
        appColors?.textPrimary ?? Theme.of(context).colorScheme.onSurface;
    final surface =
        appColors?.surface ?? Theme.of(context).colorScheme.surface;
    final border =
        appColors?.border ?? Theme.of(context).colorScheme.outlineVariant;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = _accentFor(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _FeatureHeroBanner(accent: accent),
        Padding(
          padding: const EdgeInsets.fromLTRB(22, 10, 22, 0),
          child: Text(
            'EVERYTHING YOU NEED',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.4,
              color: accent,
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(22, 8, 22, 0),
          child: Text(
            'One app for your whole study week',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.w700,
              height: 1.28,
              letterSpacing: -0.1,
              color: textPrimary,
            ),
          ),
        ),
        const SizedBox(height: 10),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 22),
            child: GridView.builder(
              physics: const NeverScrollableScrollPhysics(),
              itemCount: _features.length,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                mainAxisSpacing: 7,
                crossAxisSpacing: 7,
                childAspectRatio: 1.65,
              ),
              itemBuilder: (context, i) {
                final f = _features[i];
                final hasImage = f.imageAsset != null;
                final iconColor = isDark ? Colors.white : accent;
                return Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: border.withValues(alpha: 0.65),
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(
                          alpha: isDark ? 0.22 : 0.05,
                        ),
                        blurRadius: 12,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(15),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        if (hasImage)
                          Image.asset(
                            f.imageAsset!,
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) => Container(
                              color: surface,
                              child: Icon(f.icon, color: iconColor),
                            ),
                          )
                        else
                          Container(color: surface),
                        Container(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                Colors.transparent,
                                Colors.black.withValues(alpha: 0.55),
                              ],
                            ),
                          ),
                        ),
                        Positioned(
                          left: 10,
                          top: 8,
                          child: Container(
                            padding: const EdgeInsets.all(5),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.2),
                              borderRadius: BorderRadius.circular(7),
                            ),
                            child: Icon(f.icon, size: 13, color: Colors.white),
                          ),
                        ),
                        Positioned(
                          left: 10,
                          bottom: 8,
                          right: 10,
                          child: Text(
                            f.label,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              height: 1.25,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}

// ─────────────────────────── screen 3: offline ─────────────────────────

class _OfflineSlide extends StatelessWidget {
  const _OfflineSlide();

  @override
  Widget build(BuildContext context) {
    final appColors = Theme.of(context).extension<AppColors>();
    final textPrimary =
        appColors?.textPrimary ?? Theme.of(context).colorScheme.onSurface;
    final textSecondary = appColors?.textSecondary ?? Colors.grey;
    final accent = _accentFor(context);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 28),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          _AccentMark(
            accent: accent,
            size: 120,
            icon: Icons.download_rounded,
          ),
          const SizedBox(height: 30),
          Text(
            'STUDY ANYWHERE',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.4,
              color: accent,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            'Download once,\nstudy offline',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w700,
              height: 1.28,
              letterSpacing: -0.2,
              color: textPrimary,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'Save lessons, EGW books, devotionals and hymns to '
            'read with no signal — and keep a daily reading '
            'streak going as you go.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 14,
              height: 1.6,
              color: textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────── screen 4: get started ─────────────────────

class _GetStartedSlide extends StatelessWidget {
  final VoidCallback onGetStarted;
  final VoidCallback onCreateAccount;
  final VoidCallback onSignIn;

  const _GetStartedSlide({
    required this.onGetStarted,
    required this.onCreateAccount,
    required this.onSignIn,
  });

  @override
  Widget build(BuildContext context) {
    final appColors = Theme.of(context).extension<AppColors>();
    final textPrimary =
        appColors?.textPrimary ?? Theme.of(context).colorScheme.onSurface;
    final textSecondary = appColors?.textSecondary ?? Colors.grey;
    final border =
        appColors?.border ?? Theme.of(context).colorScheme.outlineVariant;
    final accent = _accentFor(context);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 28),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          _AccentMark(
            accent: accent,
            size: 72,
            icon: Icons.import_contacts_rounded,
          ),
          const SizedBox(height: 20),
          Text(
            'Ready to dive in?',
            style: TextStyle(
              fontSize: 23,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.2,
              color: textPrimary,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            "Jump straight into today's lesson.",
            style: TextStyle(fontSize: 14, color: textSecondary),
          ),
          const SizedBox(height: 30),
          _PrimaryButton(
              label: 'Get Started',
              onTap: onGetStarted,
              accent: _buttonAccentFor(context)),
          const SizedBox(height: 18),
          Container(
            padding: const EdgeInsets.only(top: 16),
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: border)),
            ),
            child: Column(
              children: [
                Text(
                  'Want your highlights and streak saved across devices?',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: textSecondary,
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    _FootnoteLink(
                      label: 'Create free account',
                      onTap: onCreateAccount,
                      accent: accent,
                    ),
                    Text(
                      '  ·  ',
                      style: TextStyle(color: textSecondary, fontSize: 12),
                    ),
                    _FootnoteLink(
                      label: 'Sign in',
                      onTap: onSignIn,
                      accent: accent,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _FootnoteLink extends StatelessWidget {
  final String label;
  final VoidCallback onTap;
  final Color accent;
  const _FootnoteLink({
    required this.label,
    required this.onTap,
    required this.accent,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Text(
        label,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: accent,
        ),
      ),
    );
  }
}

// ─────────────────────────── shared accent mark ────────────────────────

class _AccentMark extends StatelessWidget {
  final Color accent;
  final double size;
  final IconData icon;

  const _AccentMark({
    required this.accent,
    required this.size,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            accent.withValues(alpha: 0.22),
            accent.withValues(alpha: 0.10),
          ],
        ),
        borderRadius: BorderRadius.circular(size * 0.27),
        border: Border.all(color: accent.withValues(alpha: 0.28)),
        boxShadow: [
          BoxShadow(
            color: accent.withValues(alpha: 0.28),
            blurRadius: size * 0.26,
            offset: Offset(0, size * 0.12),
          ),
        ],
      ),
      child: Icon(icon, size: size * 0.42, color: accent),
    );
  }
}
