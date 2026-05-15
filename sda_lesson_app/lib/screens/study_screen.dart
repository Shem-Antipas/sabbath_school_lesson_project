import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

import '../models/quarterly.dart';
import '../providers/data_providers.dart';
import 'alive_in_jesus_screen.dart';
import 'bible_screen.dart';
import 'devotionals_library_screen.dart';
import 'egw_library_screen.dart';
import 'hymnal_screen.dart';
import 'lesson_list_screen.dart';
import 'mission_quarterly_library_screen.dart';

class StudyScreen extends ConsumerWidget {
  const StudyScreen({super.key});

  static Quarterly? _findQuarterly(
    List<Quarterly> quarterlies,
    List<String> keywords,
  ) {
    for (final quarterly in quarterlies) {
      final haystack =
          '${quarterly.title} ${quarterly.description} ${quarterly.group} ${quarterly.id}'
              .toLowerCase();
      if (keywords.any(haystack.contains)) return quarterly;
    }
    return null;
  }

  static String _quarterlySubtitle(Quarterly? quarterly, String fallback) {
    final value = quarterly?.description.trim() ?? '';
    return value.isEmpty ? fallback : value;
  }

  static Widget _quarterlyLessonDestination(
    Quarterly? quarterly,
    String fallbackTitle,
  ) {
    if (quarterly == null) return const AliveInJesusScreen();
    return LessonListScreen(
      quarterlyId: quarterly.id,
      quarterlyTitle: quarterly.title.trim().isEmpty
          ? fallbackTitle
          : quarterly.title,
    );
  }

  static double _currentLessonWeekProgress() {
    final weekday = DateTime.now().weekday;
    final sabbathBasedDay = switch (weekday) {
      DateTime.saturday => 1,
      DateTime.sunday => 2,
      DateTime.monday => 3,
      DateTime.tuesday => 4,
      DateTime.wednesday => 5,
      DateTime.thursday => 6,
      DateTime.friday => 7,
      _ => 1,
    };
    return (sabbathBasedDay / 7).clamp(0.08, 1.0);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final background = isDark
        ? const Color(0xFF07111F)
        : const Color(0xFFF5F7FC);
    final foreground = isDark ? Colors.white : const Color(0xFF111827);
    final adultQuarterlies = ref.watch(quarterlyListProvider).valueOrNull ?? [];
    final youthQuarterlies =
        ref.watch(aliveInJesusResourcesProvider).valueOrNull ?? [];
    final activeAdult = adultQuarterlies.isNotEmpty
        ? adultQuarterlies.first
        : null;
    final activeInverse = _findQuarterly(adultQuarterlies, const [
      'inverse',
      'young adult',
      'invers',
    ]);
    final cornerstone = _findQuarterly(youthQuarterlies, const [
      'cornerstone',
      'cornerstone connections',
    ]);
    final realtime = _findQuarterly(youthQuarterlies, const [
      'real time',
      'real-time',
      'realtime',
    ]);
    final weekProgress = _currentLessonWeekProgress();
    final activeAdultDestination = _quarterlyLessonDestination(
      activeAdult,
      'Sabbath School',
    );
    final activeInverseDestination = _quarterlyLessonDestination(
      activeInverse,
      'InVerse',
    );

    final journeyCards = [
      _StudyExperience(
        label: 'Sabbath School Journey',
        title: activeAdult?.title ?? 'Walk through this week\'s lesson',
        subtitle: _quarterlySubtitle(
          activeAdult,
          'Read, reflect, and open original study resources.',
        ),
        icon: Icons.menu_book_rounded,
        imageAsset: 'assets/Images/lesson.png',
        imageUrl: activeAdult?.fullCoverUrl ?? '',
        gradient: const [Color(0xFF123D64), Color(0xFF42A6B8)],
        destination: activeAdultDestination,
      ),
      _StudyExperience(
        label: 'Guided Bible Study',
        title: 'Follow Scripture references',
        subtitle: 'Search chapters, compare versions, and study deeply.',
        icon: Icons.auto_stories_rounded,
        imageAsset: 'assets/Images/bible.png',
        gradient: const [Color(0xFF102A52), Color(0xFF2A66C7)],
        destination: const BibleScreen(),
      ),
      _StudyExperience(
        label: 'InVerse',
        title: activeInverse?.title ?? 'Young Adult Bible Study',
        subtitle: _quarterlySubtitle(
          activeInverse,
          'Reflective study for young adults and small groups.',
        ),
        icon: Icons.auto_awesome_rounded,
        imageAsset: 'assets/Images/lesson.png',
        imageUrl: activeInverse?.fullCoverUrl ?? '',
        gradient: const [Color(0xFF4D2A7A), Color(0xFF4F8BFF)],
        destination: activeInverseDestination,
      ),
      _StudyExperience(
        label: 'Devotional Experience',
        title: 'Quiet daily reflection',
        subtitle: 'Open a devotional and continue your daily rhythm.',
        icon: Icons.local_florist_rounded,
        imageAsset: 'assets/Images/devotionals/ag_cover.png',
        gradient: const [Color(0xFF5C2E46), Color(0xFFCE7F5C)],
        destination: const DevotionalsLibraryScreen(),
      ),
    ];

    final recommendations = [
      _StudyExperience(
        label: 'Youth Lesson',
        title: cornerstone?.title ?? 'Cornerstone Connections',
        subtitle: _quarterlySubtitle(
          cornerstone,
          'Open the current week\'s PDF-style youth lesson.',
        ),
        icon: Icons.foundation_rounded,
        imageAsset: 'assets/Images/lesson.png',
        imageUrl: cornerstone?.fullCoverUrl ?? '',
        gradient: const [Color(0xFF743B32), Color(0xFFE19B4D)],
        destination: _quarterlyLessonDestination(
          cornerstone,
          'Cornerstone Connections',
        ),
      ),
      _StudyExperience(
        label: 'Youth Lesson',
        title: realtime?.title ?? 'Real Time Faith',
        subtitle: _quarterlySubtitle(
          realtime,
          'Open the current week\'s practical faith lesson.',
        ),
        icon: Icons.bolt_rounded,
        imageAsset: 'assets/Images/lesson.png',
        imageUrl: realtime?.fullCoverUrl ?? '',
        gradient: const [Color(0xFF0F4C5C), Color(0xFF00A896)],
        destination: _quarterlyLessonDestination(realtime, 'Real Time Faith'),
      ),
      _StudyExperience(
        label: 'Spirit of Prophecy',
        title: 'EGW Writings',
        subtitle: 'Read, search, and revisit highlights.',
        icon: Icons.library_books_rounded,
        imageAsset: 'assets/Images/egw.png',
        gradient: const [Color(0xFF49307D), Color(0xFF8D5FE8)],
        destination: const EGWLibraryScreen(),
      ),
      _StudyExperience(
        label: 'Worship',
        title: 'Hymns',
        subtitle: 'Sing, present, and listen to MIDI hymns.',
        icon: Icons.music_note_rounded,
        imageAsset: 'assets/Images/sermons.png',
        gradient: const [Color(0xFF7A2E49), Color(0xFFE08A46)],
        destination: const HymnalScreen(),
      ),
      _StudyExperience(
        label: 'Global Mission',
        title: 'Mission Stories',
        subtitle: 'Adult, youth, and children mission quarterlies.',
        icon: Icons.public_rounded,
        imageAsset: 'assets/Images/sermons.png',
        gradient: const [Color(0xFF0F4C5C), Color(0xFF00A896)],
        destination: const MissionQuarterlyLibraryScreen(),
      ),
      _StudyExperience(
        label: 'Kids & Youth',
        title: 'Alive in Jesus',
        subtitle: 'Primary, Kindergarten, Beginner, and youth lessons.',
        icon: Icons.child_care_rounded,
        imageAsset: 'assets/Images/lesson.png',
        gradient: const [Color(0xFF274060), Color(0xFF78C6A3)],
        destination: const AliveInJesusScreen(),
      ),
    ];

    return Scaffold(
      backgroundColor: background,
      body: CustomScrollView(
        physics: const BouncingScrollPhysics(),
        slivers: [
          SliverAppBar(
            pinned: true,
            elevation: 0,
            backgroundColor: background,
            foregroundColor: foreground,
            expandedHeight: 158,
            flexibleSpace: FlexibleSpaceBar(
              titlePadding: const EdgeInsetsDirectional.only(
                start: 24,
                bottom: 18,
              ),
              title: Text(
                'Study',
                style: GoogleFonts.poppins(
                  fontWeight: FontWeight.w800,
                  color: foreground,
                ),
              ),
              background: _AmbientHeader(isDark: isDark),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 120),
            sliver: SliverList(
              delegate: SliverChildListDelegate.fixed([
                _ExperienceHero(
                  data: journeyCards.first,
                  progress: weekProgress,
                ),
                const SizedBox(height: 24),
                const _SectionTitle(
                  title: 'Continue Studying',
                  subtitle: 'Pick up the thread of your current study rhythm.',
                ),
                const SizedBox(height: 12),
                _ActionCard(
                  title: activeAdult?.title ?? 'Today\'s Lesson',
                  subtitle: 'Read • Study • Reflect • Pray',
                  icon: Icons.lightbulb_rounded,
                  imageAsset: 'assets/Images/lesson.png',
                  imageUrl: activeAdult?.fullCoverUrl ?? '',
                  destination: activeAdultDestination,
                ),
                const SizedBox(height: 24),
                const _SectionTitle(
                  title: 'Guided Paths',
                  subtitle: 'Intentional ways to engage Scripture and mission.',
                ),
                const SizedBox(height: 12),
                SizedBox(
                  height: 210,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    physics: const BouncingScrollPhysics(),
                    itemCount: journeyCards.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 14),
                    itemBuilder: (context, index) =>
                        _HorizontalExperienceCard(data: journeyCards[index]),
                  ),
                ),
                const SizedBox(height: 24),
                const _SectionTitle(
                  title: 'Recommended Studies',
                  subtitle:
                      'Resources that support today\'s spiritual journey.',
                ),
                const SizedBox(height: 10),
                for (final item in recommendations) ...[
                  _RecommendationTile(data: item),
                  const SizedBox(height: 12),
                ],
              ]),
            ),
          ),
        ],
      ),
    );
  }
}

class _StudyExperience {
  final String label;
  final String title;
  final String subtitle;
  final IconData icon;
  final String imageAsset;
  final String imageUrl;
  final List<Color> gradient;
  final Widget destination;

  const _StudyExperience({
    required this.label,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.imageAsset,
    this.imageUrl = '',
    required this.gradient,
    required this.destination,
  });
}

class _AmbientHeader extends StatelessWidget {
  final bool isDark;

  const _AmbientHeader({required this.isDark});

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: isDark
                  ? const [Color(0xFF07111F), Color(0xFF102A52)]
                  : const [Color(0xFFF5F7FC), Color(0xFFE7F0FF)],
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
            ),
          ),
        ),
        Positioned(
          top: 12,
          right: -34,
          child: Container(
            width: 178,
            height: 178,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: const Color(0xFF46C7E8).withValues(alpha: 0.16),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF46C7E8).withValues(alpha: 0.22),
                  blurRadius: 80,
                ),
              ],
            ),
          ),
        ),
        Positioned(
          left: 24,
          right: 24,
          bottom: 56,
          child: Text(
            'Guided experiences for lessons, Scripture, worship, and mission.',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.poppins(
              color: Theme.of(
                context,
              ).colorScheme.onSurface.withValues(alpha: 0.62),
              fontSize: 13,
            ),
          ),
        ),
      ],
    );
  }
}

class _SectionTitle extends StatelessWidget {
  final String title;
  final String subtitle;

  const _SectionTitle({required this.title, required this.subtitle});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: GoogleFonts.poppins(
            fontSize: 19,
            fontWeight: FontWeight.w800,
            color: theme.colorScheme.onSurface,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          subtitle,
          style: GoogleFonts.poppins(
            fontSize: 12,
            color: theme.colorScheme.onSurface.withValues(alpha: 0.58),
          ),
        ),
      ],
    );
  }
}

class _ExperienceHero extends StatelessWidget {
  final _StudyExperience data;
  final double progress;

  const _ExperienceHero({required this.data, required this.progress});

  @override
  Widget build(BuildContext context) {
    return _OpenResourceInk(
      destination: data.destination,
      borderRadius: 32,
      child: Container(
        height: 252,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(32),
          boxShadow: [
            BoxShadow(
              color: data.gradient.last.withValues(alpha: 0.25),
              blurRadius: 34,
              offset: const Offset(0, 18),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(32),
          child: Stack(
            fit: StackFit.expand,
            children: [
              _StudyCoverImage(data: data),
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      Colors.black.withValues(alpha: 0.18),
                      data.gradient.first.withValues(alpha: 0.72),
                      Colors.black.withValues(alpha: 0.82),
                    ],
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(22),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        _GlassIcon(icon: data.icon),
                        const SizedBox(width: 10),
                        Text(
                          data.label,
                          style: GoogleFonts.poppins(
                            color: Colors.white.withValues(alpha: 0.78),
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                    const Spacer(),
                    Text(
                      data.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.poppins(
                        color: Colors.white,
                        fontSize: 24,
                        height: 1.08,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      data.subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.poppins(
                        color: Colors.white.withValues(alpha: 0.76),
                        fontSize: 13,
                        height: 1.35,
                      ),
                    ),
                    const SizedBox(height: 18),
                    Row(
                      children: [
                        Expanded(
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(999),
                            child: LinearProgressIndicator(
                              value: progress,
                              minHeight: 7,
                              backgroundColor: Colors.white.withValues(
                                alpha: 0.18,
                              ),
                              valueColor: const AlwaysStoppedAnimation<Color>(
                                Colors.white,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        FilledButton(
                          onPressed: () => Navigator.push(
                            context,
                            MaterialPageRoute(builder: (_) => data.destination),
                          ),
                          style: FilledButton.styleFrom(
                            backgroundColor: Colors.white,
                            foregroundColor: const Color(0xFF102A52),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 11,
                            ),
                          ),
                          child: const Text('Continue'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ActionCard extends StatelessWidget {
  final String title;
  final String subtitle;
  final IconData icon;
  final String imageAsset;
  final String imageUrl;
  final Widget destination;

  const _ActionCard({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.imageAsset,
    this.imageUrl = '',
    required this.destination,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    return _OpenResourceInk(
      destination: destination,
      borderRadius: 26,
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: isDark
              ? Colors.white.withValues(alpha: 0.075)
              : Colors.white.withValues(alpha: 0.92),
          borderRadius: BorderRadius.circular(26),
          border: Border.all(
            color: Colors.white.withValues(alpha: isDark ? 0.1 : 0.5),
          ),
        ),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(20),
              child: SizedBox(
                width: 72,
                height: 72,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    _StudyActionCoverImage(
                      imageAsset: imageAsset,
                      imageUrl: imageUrl,
                      icon: icon,
                    ),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.22),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: GoogleFonts.poppins(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    subtitle,
                    style: GoogleFonts.poppins(
                      fontSize: 12,
                      color: theme.colorScheme.onSurface.withValues(
                        alpha: 0.62,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Icon(
              Icons.arrow_forward_ios_rounded,
              size: 16,
              color: theme.colorScheme.onSurface.withValues(alpha: 0.48),
            ),
          ],
        ),
      ),
    );
  }
}

class _HorizontalExperienceCard extends StatelessWidget {
  final _StudyExperience data;

  const _HorizontalExperienceCard({required this.data});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 230,
      child: _OpenResourceInk(
        destination: data.destination,
        borderRadius: 28,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(28),
          child: Stack(
            fit: StackFit.expand,
            children: [
              _StudyCoverImage(data: data),
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      data.gradient.first.withValues(alpha: 0.38),
                      data.gradient.last.withValues(alpha: 0.88),
                    ],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _GlassIcon(icon: data.icon),
                    const Spacer(),
                    Text(
                      data.label,
                      style: GoogleFonts.poppins(
                        color: Colors.white.withValues(alpha: 0.72),
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      data.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.poppins(
                        color: Colors.white,
                        fontSize: 18,
                        height: 1.14,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RecommendationTile extends StatelessWidget {
  final _StudyExperience data;

  const _RecommendationTile({required this.data});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    return _OpenResourceInk(
      destination: data.destination,
      borderRadius: 24,
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: isDark
              ? Colors.white.withValues(alpha: 0.07)
              : Colors.white.withValues(alpha: 0.9),
          borderRadius: BorderRadius.circular(24),
          border: Border.all(
            color: Colors.white.withValues(alpha: isDark ? 0.08 : 0.48),
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 58,
              height: 58,
              decoration: BoxDecoration(
                gradient: LinearGradient(colors: data.gradient),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Icon(data.icon, color: Colors.white, size: 28),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    data.label,
                    style: GoogleFonts.poppins(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: theme.colorScheme.primary,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    data.title,
                    style: GoogleFonts.poppins(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    data.subtitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.poppins(
                      fontSize: 12,
                      color: theme.colorScheme.onSurface.withValues(
                        alpha: 0.62,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Icon(
              Icons.chevron_right_rounded,
              color: theme.colorScheme.onSurface.withValues(alpha: 0.46),
            ),
          ],
        ),
      ),
    );
  }
}

class _StudyCoverImage extends StatelessWidget {
  final _StudyExperience data;

  const _StudyCoverImage({required this.data});

  @override
  Widget build(BuildContext context) {
    final url = data.imageUrl.trim();
    if (url.startsWith('http')) {
      return Image.network(
        url,
        fit: BoxFit.cover,
        frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
          if (wasSynchronouslyLoaded || frame != null) return child;
          return DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(colors: data.gradient),
            ),
          );
        },
        errorBuilder: (_, __, ___) => _AssetOrGradientCover(data: data),
      );
    }
    return _AssetOrGradientCover(data: data);
  }
}

class _AssetOrGradientCover extends StatelessWidget {
  final _StudyExperience data;

  const _AssetOrGradientCover({required this.data});

  @override
  Widget build(BuildContext context) {
    return Image.asset(
      data.imageAsset,
      fit: BoxFit.cover,
      errorBuilder: (_, __, ___) => DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(colors: data.gradient),
        ),
      ),
    );
  }
}

class _StudyActionCoverImage extends StatelessWidget {
  final String imageAsset;
  final String imageUrl;
  final IconData icon;

  const _StudyActionCoverImage({
    required this.imageAsset,
    required this.imageUrl,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget fallback() {
      return Image.asset(
        imageAsset,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => Container(
          color: theme.colorScheme.primary.withValues(alpha: 0.14),
          child: Icon(icon, color: theme.colorScheme.primary),
        ),
      );
    }

    final url = imageUrl.trim();
    if (!url.startsWith('http')) return fallback();
    return Image.network(
      url,
      fit: BoxFit.cover,
      errorBuilder: (_, __, ___) => fallback(),
      frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
        if (wasSynchronouslyLoaded || frame != null) return child;
        return Container(
          color: theme.colorScheme.primary.withValues(alpha: 0.14),
          child: Icon(icon, color: theme.colorScheme.primary),
        );
      },
    );
  }
}

class _GlassIcon extends StatelessWidget {
  final IconData icon;

  const _GlassIcon({required this.icon});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: Colors.white.withValues(alpha: 0.18)),
      ),
      child: Icon(icon, color: Colors.white, size: 21),
    );
  }
}

class _OpenResourceInk extends StatefulWidget {
  final Widget child;
  final Widget destination;
  final double borderRadius;

  const _OpenResourceInk({
    required this.child,
    required this.destination,
    required this.borderRadius,
  });

  @override
  State<_OpenResourceInk> createState() => _OpenResourceInkState();
}

class _OpenResourceInkState extends State<_OpenResourceInk> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    return AnimatedScale(
      scale: _pressed ? 0.985 : 1,
      duration: const Duration(milliseconds: 140),
      curve: Curves.easeOut,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(widget.borderRadius),
          onTapDown: (_) => setState(() => _pressed = true),
          onTapCancel: () => setState(() => _pressed = false),
          onTapUp: (_) => setState(() => _pressed = false),
          onTap: () {
            Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => widget.destination),
            );
          },
          child: widget.child,
        ),
      ),
    );
  }
}
