import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../theme/app_colors.dart';
import '../theme/app_transitions.dart';
import 'alive_in_jesus_screen.dart';
import 'all_highlights_screen.dart';
import 'bible_screen.dart';
import 'devotionals_library_screen.dart';
import 'egw_library_screen.dart';
import 'home_screen.dart';
import 'hymnal_screen.dart';
import 'mission_quarterly_library_screen.dart';

class LibraryHubScreen extends StatelessWidget {
  const LibraryHubScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final appColors = theme.extension<AppColors>();
    final isDark = theme.brightness == Brightness.dark;
    final background = appColors!.background;
    final foreground = theme.colorScheme.onSurface;

    final cards = [
      _LibraryCardData(
        title: 'EGW Books',
        subtitle: 'Spirit of Prophecy library',
        icon: Icons.library_books_rounded,
        imageAsset: 'assets/Images/egw.png',
        gradient: const [Color(0xFF3B2C24), Color(0xFF9D7049)],
        destination: const EGWLibraryScreen(),
      ),
      _LibraryCardData(
        title: 'Bible',
        subtitle: 'Translations, chapters, and highlights',
        icon: Icons.auto_stories_rounded,
        imageAsset: 'assets/Images/bible.png',
        gradient: [appColors.surface, appColors.accent],
        destination: const BibleScreen(),
      ),
      _LibraryCardData(
        title: 'Lessons Archive',
        subtitle: 'Adult, easy reading, and study materials',
        icon: Icons.menu_book_rounded,
        imageAsset: 'assets/Images/lesson.png',
        gradient: [appColors.accent.withValues(alpha: 0.35), appColors.accent],
        destination: const HomeScreen(),
      ),
      _LibraryCardData(
        title: 'Devotionals',
        subtitle: 'Daily readings and saved books',
        icon: Icons.local_florist_rounded,
        imageAsset: 'assets/Images/devotionals/ag_cover.png',
        gradient: const [Color(0xFF5C2E46), Color(0xFFCE7F5C)],
        destination: const DevotionalsLibraryScreen(),
      ),
      _LibraryCardData(
        title: 'Hymns',
        subtitle: 'English, Swahili, and Dholuo hymns',
        icon: Icons.music_note_rounded,
        imageAsset: 'assets/Images/hymns.png',
        gradient: const [Color(0xFF76313A), Color(0xFFD99045)],
        destination: const HymnalScreen(),
      ),
      _LibraryCardData(
        title: 'Kids & Youth',
        subtitle: 'Alive in Jesus and youth resources',
        icon: Icons.child_care_rounded,
        imageAsset: 'assets/Images/kids-&-youth.png',
        gradient: const [Color(0xFF274060), Color(0xFF78C6A3)],
        destination: const AliveInJesusScreen(),
      ),
      _LibraryCardData(
        title: 'Mission Stories',
        subtitle: 'Adult, youth, and children mission',
        icon: Icons.public_rounded,
        imageAsset: 'assets/Images/mission-stories.png',
        gradient: const [Color(0xFF0F4C5C), Color(0xFF00A896)],
        destination: const MissionQuarterlyLibraryScreen(),
      ),
      _LibraryCardData(
        title: 'Highlights',
        subtitle: 'Saved notes from every resource',
        icon: Icons.highlight_alt_rounded,
        imageAsset: 'assets/Images/sc_cover.png',
        gradient: [appColors.surface, appColors.accent],
        destination: const AllHighlightsScreen(),
      ),
    ];

    return Scaffold(
      backgroundColor: background,
      body: CustomScrollView(
        physics: const BouncingScrollPhysics(),
        slivers: [
          SliverAppBar(
            pinned: true,
            expandedHeight: 150,
            elevation: 0,
            backgroundColor: background,
            foregroundColor: foreground,
            flexibleSpace: FlexibleSpaceBar(
              titlePadding: const EdgeInsetsDirectional.only(
                start: 24,
                bottom: 18,
              ),
              title: Text(
                'Library',
                style: GoogleFonts.poppins(fontWeight: FontWeight.w700),
              ),
              background: _LibraryHeader(isDark: isDark),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 120),
            sliver: SliverGrid.builder(
              itemCount: cards.length,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                mainAxisSpacing: 16,
                crossAxisSpacing: 16,
                childAspectRatio: 0.92,
              ),
              itemBuilder: (context, index) => _LibraryTile(data: cards[index]),
            ),
          ),
        ],
      ),
    );
  }
}

class _LibraryCardData {
  final String title;
  final String subtitle;
  final IconData icon;
  final String imageAsset;
  final List<Color> gradient;
  final Widget destination;

  const _LibraryCardData({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.imageAsset,
    required this.gradient,
    required this.destination,
  });
}

class _LibraryTile extends StatelessWidget {
  final _LibraryCardData data;

  const _LibraryTile({required this.data});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    return StaggeredListItem(
      index: data.title.length,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(28),
          onTap: () {
            Navigator.push(
              context,
              AppTransitions.slideUp(data.destination),
            );
          },
          child: Ink(
            decoration: BoxDecoration(
              color: isDark
                  ? Colors.white.withValues(alpha: 0.07)
                  : Colors.white.withValues(alpha: 0.92),
              borderRadius: BorderRadius.circular(28),
              border: Border.all(
                color: Colors.white.withValues(alpha: isDark ? 0.09 : 0.55),
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDark ? 0.24 : 0.08),
                  blurRadius: 24,
                  offset: const Offset(0, 12),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(28),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Image.asset(
                    data.imageAsset,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: data.gradient,
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                      ),
                    ),
                  ),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          data.gradient.first.withValues(alpha: 0.2),
                          data.gradient.last.withValues(alpha: 0.84),
                        ],
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                      ),
                    ),
                  ),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          Colors.transparent,
                          Colors.black.withValues(alpha: 0.72),
                        ],
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        stops: const [0.42, 1.0],
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: 48,
                          height: 48,
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.28),
                            borderRadius: BorderRadius.circular(17),
                          ),
                          child: Icon(data.icon, color: Colors.white),
                        ),
                        const Spacer(),
                        Text(
                          data.title,
                          style: GoogleFonts.poppins(
                            color: Colors.white,
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          data.subtitle,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.poppins(
                            fontSize: 12,
                            height: 1.35,
                            color: Colors.white.withValues(alpha: 0.78),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _LibraryHeader extends StatelessWidget {
  final bool isDark;

  const _LibraryHeader({required this.isDark});

  @override
  Widget build(BuildContext context) {
    final appColors = Theme.of(context).extension<AppColors>();
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: isDark
              ? [appColors!.background, appColors.surface]
              : const [Color(0xFFF6F8FC), Color(0xFFE9EFFB)],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ),
      ),
      child: Stack(
        children: [
          Positioned(
            left: 24,
            right: 24,
            bottom: 56,
            child: Text(
              'Search, save, and return to your study resources.',
              style: GoogleFonts.poppins(
                fontSize: 13,
                color: Theme.of(
                  context,
                ).colorScheme.onSurface.withValues(alpha: 0.62),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
