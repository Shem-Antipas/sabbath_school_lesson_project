import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../providers/hymnal_provider.dart';
import '../theme/app_colors.dart';
import 'hymn_detail_screen.dart';
import '../services/analytics_service.dart';

class _HymnTopicRange {
  final String title;
  final int start;
  final int end;

  const _HymnTopicRange(this.title, this.start, this.end);
}

class HymnalScreen extends ConsumerWidget {
  const HymnalScreen({super.key});

  static const List<String> _topicOrder = <String>[
    'Sabbath Hymns',
    'Adoration and Praise',
    'Morning Worship',
    'Evening Worship',
    'Opening of Worship',
    'Holy Trinity',
    'God the Father',
    'Jesus Christ',
    'Holy Spirit',
    'Holy Scripture',
    'Gospel Invitation',
    'Repentance/Forgiveness',
    'Christian Gratitude',
    'Christian Prayer',
    'Christian Life',
    'The Sabbath',
    'The Sanctuary',
    'Baptism',
    "Lord's Supper",
    'The Second Coming',
    'General',
  ];

  static const List<_HymnTopicRange> _englishTopicRanges = <_HymnTopicRange>[
    _HymnTopicRange('Worship', 1, 69),
    _HymnTopicRange('Trinity', 70, 73),
    _HymnTopicRange('God the Father', 74, 114),
    _HymnTopicRange('Jesus Christ', 115, 256),
    _HymnTopicRange('Holy Spirit', 257, 270),
    _HymnTopicRange('Holy Scripture', 271, 278),
    _HymnTopicRange('Gospel', 279, 343),
    _HymnTopicRange('Christian Church', 344, 379),
    _HymnTopicRange('Doctrines', 380, 437),
    _HymnTopicRange('Early Advent', 438, 454),
    _HymnTopicRange('Christian Life', 455, 649),
    _HymnTopicRange('Christian Home', 650, 659),
    _HymnTopicRange('Sentences and Responses', 660, 695),
  ];

  bool _isSabbathHymn(Hymn hymn) {
    final topic = hymn.topic.toLowerCase();
    final title = hymn.title.toLowerCase();
    final lyrics = hymn.lyrics.toLowerCase();
    return topic.contains('sabbath') ||
        title.contains('sabbath') ||
        title.contains('sabato') ||
        lyrics.contains('sabbath') ||
        lyrics.contains('sabato');
  }

  Map<String, List<Hymn>> _groupHymnsByTopic(List<Hymn> hymns) {
    final groups = <String, List<Hymn>>{};
    for (final hymn in hymns) {
      final topic = hymn.topic.trim().isEmpty ? 'General' : hymn.topic.trim();
      groups.putIfAbsent(topic, () => <Hymn>[]).add(hymn);
    }

    final sabbath = hymns.where(_isSabbathHymn).toList()
      ..sort((a, b) => a.id.compareTo(b.id));

    if (sabbath.isNotEmpty) {
      final sabbathIds = sabbath.map((h) => h.id).toSet();
      groups.update(
        'The Sabbath',
        (list) => list.where((h) => !sabbathIds.contains(h.id)).toList(),
        ifAbsent: () => <Hymn>[],
      );
      groups.removeWhere((key, value) => value.isEmpty);
      groups['Sabbath Hymns'] = sabbath;
    }

    for (final entry in groups.entries) {
      entry.value.sort((a, b) => a.id.compareTo(b.id));
    }

    final ordered = <String, List<Hymn>>{};
    for (final topic in _topicOrder) {
      if (groups.containsKey(topic) && groups[topic]!.isNotEmpty) {
        ordered[topic] = groups[topic]!;
      }
    }

    final extras =
        groups.keys.where((topic) => !ordered.containsKey(topic)).toList()
          ..sort();
    for (final topic in extras) {
      if (groups[topic]!.isNotEmpty) {
        ordered[topic] = groups[topic]!;
      }
    }
    return ordered;
  }

  Map<String, List<Hymn>> _groupEnglishHymnsByRange(List<Hymn> hymns) {
    final Map<String, List<Hymn>> grouped = <String, List<Hymn>>{};

    for (final range in _englishTopicRanges) {
      final bucket =
          hymns.where((h) => h.id >= range.start && h.id <= range.end).toList()
            ..sort((a, b) => a.id.compareTo(b.id));
      if (bucket.isNotEmpty) {
        grouped[range.title] = bucket;
      }
    }

    return grouped;
  }

  String _cleanTitle(String rawTitle) {
    return rawTitle.replaceFirst(RegExp(r'^[\d\.\s\-\–]+'), '').trim();
  }

  // --- FIXED JUMP TO NUMBER DIALOG ---
  void _showJumpToDialog(
    BuildContext context,
    WidgetRef ref,
    List<Hymn> allHymns,
  ) {
    String input = "";

    // Theme Logic for Dialog
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final appColors = Theme.of(context).extension<AppColors>();
    final dialogBg = isDark ? const Color(0xFF1E1E1E) : Colors.white;
    final textColor = isDark ? Colors.white : Colors.black;
    final displayColor = isDark ? Colors.white : appColors?.accent;
    final btnBg = isDark ? Colors.grey[800] : Colors.grey[200];

    showDialog(
      context: context,
      builder: (dialogContext) {
        // Renamed to differentiate contexts
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              backgroundColor: dialogBg,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
              ),
              title: Text(
                "Go to Hymn",
                textAlign: TextAlign.center,
                style: TextStyle(color: textColor),
              ),
              content: SizedBox(
                width: MediaQuery.of(context).size.width * 0.7,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      input.isEmpty ? "- - -" : input,
                      style: TextStyle(
                        fontSize: 40,
                        fontWeight: FontWeight.bold,
                        color: displayColor,
                      ),
                    ),
                    const SizedBox(height: 20),
                    SizedBox(
                      height: 280,
                      child: GridView.builder(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        gridDelegate:
                            const SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: 3,
                              mainAxisSpacing: 8,
                              crossAxisSpacing: 8,
                              childAspectRatio: 1.3,
                            ),
                        itemCount: 12,
                        itemBuilder: (context, index) {
                          String label = "";
                          if (index < 9) label = "${index + 1}";
                          if (index == 9) label = "C";
                          if (index == 10) label = "0";
                          if (index == 11) label = "GO";

                          final isGoBtn = label == "GO";

                          return ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              padding: EdgeInsets.zero,
                              backgroundColor: isGoBtn
                                  ? appColors?.accent
                                  : btnBg,
                              foregroundColor: isGoBtn
                                  ? Colors.white
                                  : textColor,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                              elevation: 0,
                            ),
                            onPressed: () {
                              // --- LOGIC SPLIT START ---
                              if (label == "GO") {
                                // 1. NAVIGATION LOGIC (NO setState)
                                if (input.isNotEmpty) {
                                  // Find the hymn safely
                                  try {
                                    final target = allHymns.firstWhere(
                                      (h) => h.id.toString() == input,
                                    );

                                    // Close Dialog
                                    Navigator.pop(dialogContext);

                                    // Navigate to Detail Screen
                                    Navigator.push(
                                      dialogContext, // Use outer context reference
                                      MaterialPageRoute(
                                        builder: (context) => HymnDetailScreen(
                                          initialHymn: target,
                                          allHymns: allHymns,
                                        ),
                                      ),
                                    );
                                  } catch (e) {
                                    // Not found logic (Visual feedback inside dialog)
                                    setDialogState(() {
                                      input = ""; // Clear input to show error
                                    });
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(
                                        content: Text("Hymn not found"),
                                        duration: Duration(seconds: 1),
                                      ),
                                    );
                                  }
                                }
                              } else {
                                // 2. TYPING LOGIC (NEEDS setState)
                                setDialogState(() {
                                  if (label == "C") {
                                    input = "";
                                  } else {
                                    if (input.length < 3) input += label;
                                  }
                                });
                              }
                              // --- LOGIC SPLIT END ---
                            },
                            child: Text(
                              label,
                              style: const TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final filteredHymnsAsync = ref.watch(filteredHymnsProvider);
    final currentLanguage = ref.watch(hymnLanguageProvider);
    final sortMode = ref.watch(hymnSortModeProvider);

    ref.listen(hymnLanguageProvider, (previous, next) {
      ref.read(hymnTopicFilterProvider.notifier).state = 'All';
      ref.read(hymnSearchProvider.notifier).state = '';
      if (next != HymnLanguage.english) {
        ref.read(audioProvider.notifier).stop();
      }
    });

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final appColors = Theme.of(context).extension<AppColors>();

    // Theme Colors
    final backgroundColor = isDark
        ? const Color(0xFF121212)
        : const Color(0xFFF7F4F2);
    const appBarTextColor = Colors.white;

    return Scaffold(
      backgroundColor: backgroundColor,
      endDrawer: _buildLanguageDrawer(context, ref, isDark, currentLanguage),
      appBar: AppBar(
        backgroundColor: appColors?.accent,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.chevron_left, color: Colors.white),
          onPressed: () => Navigator.pop(context),
        ),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              "Hymnal",
              style: TextStyle(
                color: appBarTextColor,
                fontWeight: FontWeight.bold,
              ),
            ),
            Text(
              currentLanguage.label,
              style: TextStyle(
                color: appBarTextColor.withValues(alpha: 0.7),
                fontSize: 12,
              ),
            ),
          ],
        ),
        actions: [
          Builder(
            builder: (context) => GestureDetector(
              onTap: () => Scaffold.of(context).openEndDrawer(),
              child: Container(
                margin: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: Colors.white30),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.language, color: Colors.white, size: 18),
                    const SizedBox(width: 6),
                    Text(
                      currentLanguage.label,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 12,
                      ),
                    ),
                    const SizedBox(width: 2),
                    const Icon(
                      Icons.expand_more,
                      color: Colors.white70,
                      size: 16,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
      body: filteredHymnsAsync.when(
        data: (hymns) => Column(
          children: [
            _buildHeader(context, ref, hymns, isDark),
            _buildCategoryTabs(ref, isDark),
            if (sortMode == 'Topics' && currentLanguage == HymnLanguage.english)
              _buildEnglishTopicScroller(context, ref, isDark, hymns),
            Expanded(child: _buildMainList(context, ref, hymns, isDark)),
          ],
        ),
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (err, _) => Center(child: Text("Error: $err")),
      ),
    );
  }

  Widget _buildLanguageDrawer(
    BuildContext context,
    WidgetRef ref,
    bool isDark,
    HymnLanguage currentLanguage,
  ) {
    final appColors = Theme.of(context).extension<AppColors>();
    final drawerBg = isDark ? const Color(0xFF1E1E1E) : Colors.white;
    final textColor = isDark ? Colors.white : Colors.black87;
    final searchBg = isDark ? Colors.grey[800]! : Colors.grey[100]!;

    return Drawer(
      backgroundColor: drawerBg,
      width: 280,
      child: SafeArea(
        child: _LanguageDrawerBody(
          currentLanguage: currentLanguage,
          isDark: isDark,
          accentColor: appColors?.accent,
          textColor: textColor,
          searchBg: searchBg,
          ref: ref,
        ),
      ),
    );
  }

  Widget _buildHeader(
    BuildContext context,
    WidgetRef ref,
    List<Hymn> hymns,
    bool isDark,
  ) {
    final appColors = Theme.of(context).extension<AppColors>();
    final currentLanguage = ref.watch(hymnLanguageProvider);
    return Container(
      color: appColors?.accent,
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              key: ValueKey('hymn-search-${currentLanguage.name}'),
              style: TextStyle(color: isDark ? Colors.white : Colors.black),
              onChanged: (val) =>
                  ref.read(hymnSearchProvider.notifier).state = val,
              decoration: InputDecoration(
                hintText: "Search number, title, or lyrics",
                hintStyle: TextStyle(
                  color: isDark ? Colors.grey[400] : Colors.grey[600],
                ),
                prefixIcon: const Icon(Icons.search, color: Colors.grey),
                filled: true,
                fillColor: isDark ? Colors.grey[900] : Colors.white,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          IconButton(
            onPressed: () => _showJumpToDialog(context, ref, hymns),
            icon: const Icon(Icons.dialpad, color: Colors.white),
          ),
        ],
      ),
    );
  }

  Widget _buildCategoryTabs(WidgetRef ref, bool isDark) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(
          children: [
            _filterChip(ref, "Numerical", isDark),
            _filterChip(ref, "Alphabet", isDark),
            _filterChip(ref, "Topics", isDark),
            _filterChip(ref, "Favourites", isDark),
          ],
        ),
      ),
    );
  }

  Widget _filterChip(WidgetRef ref, String label, bool isDark) {
    final currentMode = ref.watch(hymnSortModeProvider);
    final isSelected = currentMode == label;

    final selectedBg = isDark ? Colors.grey[800] : const Color(0xFFEDE7E3);
    final textColor = isDark ? Colors.white : Colors.black;
    final unselectedColor = isDark ? Colors.grey[500] : Colors.grey[600];

    return GestureDetector(
      onTap: () {
        ref.read(hymnSortModeProvider.notifier).state = label;
        if (label != 'Topics') {
          ref.read(hymnTopicFilterProvider.notifier).state = 'All';
        }
      },
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 4),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
        decoration: BoxDecoration(
          color: isSelected ? selectedBg : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontWeight: FontWeight.bold,
            color: isSelected ? textColor : unselectedColor,
          ),
        ),
      ),
    );
  }

  Widget _buildEnglishTopicScroller(
    BuildContext context,
    WidgetRef ref,
    bool isDark,
    List<Hymn> hymns,
  ) {
    final appColors = Theme.of(context).extension<AppColors>();
    final grouped = _groupEnglishHymnsByRange(hymns);
    final selected = ref.watch(hymnTopicFilterProvider);
    final topics = grouped.keys.toList();

    if (topics.isEmpty) return const SizedBox.shrink();

    Widget topicChip(String label, int count) {
      final isSelected = selected == label;
      return GestureDetector(
        onTap: () => ref.read(hymnTopicFilterProvider.notifier).state = label,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          margin: const EdgeInsets.only(right: 8),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(
            color: isSelected
                ? (appColors?.accent ?? const Color(0xFF082A5C))
                : (isDark ? const Color(0xFF252525) : Colors.white),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: isSelected
                  ? (appColors?.accent ?? const Color(0xFF082A5C))
                  : (isDark ? Colors.white10 : Colors.black12),
            ),
          ),
          child: Text(
            "$label ($count)",
            style: TextStyle(
              color: isSelected
                  ? Colors.white
                  : (isDark ? Colors.white70 : Colors.black87),
              fontWeight: FontWeight.w600,
              fontSize: 12,
            ),
          ),
        ),
      );
    }

    return Container(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 10),
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1C1C1C) : const Color(0xFFF3F1EF),
        borderRadius: BorderRadius.circular(14),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.25 : 0.08),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            topicChip('All', hymns.length),
            ...topics.map((topic) => topicChip(topic, grouped[topic]!.length)),
          ],
        ),
      ),
    );
  }

  Widget _buildMainList(
    BuildContext context,
    WidgetRef ref,
    List<Hymn> hymns,
    bool isDark,
  ) {
    final sortMode = ref.watch(hymnSortModeProvider);
    final currentLanguage = ref.watch(hymnLanguageProvider);
    final selectedTopic = ref.watch(hymnTopicFilterProvider);

    if (sortMode != 'Topics') {
      return ListView.builder(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: hymns.length,
        itemBuilder: (context, index) =>
            _buildHymnCard(context, hymns[index], hymns, isDark, ref),
      );
    }

    Map<String, List<Hymn>> grouped = currentLanguage == HymnLanguage.english
        ? _groupEnglishHymnsByRange(hymns)
        : _groupHymnsByTopic(hymns);

    if (selectedTopic != 'All' && grouped.containsKey(selectedTopic)) {
      final one = <String, List<Hymn>>{};
      one[selectedTopic] = grouped[selectedTopic]!;
      grouped = one;
    }

    final topics = grouped.keys.toList();

    return CustomScrollView(
      slivers: topics.map((topic) {
        final topicHymns = grouped[topic]!;
        return SliverMainAxisGroup(
          slivers: [
            SliverPersistentHeader(
              pinned: true,
              delegate: _StickyTopicHeaderDelegate(
                title: topic,
                isDark: isDark,
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              sliver: SliverList(
                delegate: SliverChildBuilderDelegate(
                  (context, index) => _buildHymnCard(
                    context,
                    topicHymns[index],
                    topicHymns,
                    isDark,
                    ref,
                  ),
                  childCount: topicHymns.length,
                ),
              ),
            ),
          ],
        );
      }).toList(),
    );
  }

  Widget _buildHymnCard(
    BuildContext context,
    Hymn hymn,
    List<Hymn> allHymns,
    bool isDark,
    WidgetRef ref,
  ) {
    final appColors = Theme.of(context).extension<AppColors>();
    final cardBg = isDark ? const Color(0xFF1E1E1E) : Colors.white;
    final textColor = isDark ? Colors.white : Colors.black;
    final avatarBg = isDark ? Colors.grey[800] : const Color(0xFFF7F4F2);
    final numberColor = isDark ? Colors.white : appColors?.accent;
    final currentLanguage = ref.watch(hymnLanguageProvider);
    final collections = ref.watch(hymnCollectionsProvider).valueOrNull;
    final isFavourite =
        collections?.values.any((ids) => ids.contains(hymn.id)) ?? false;

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDark ? Colors.white10 : Colors.black.withValues(alpha: 0.05),
        ),
      ),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        leading: CircleAvatar(
          backgroundColor: avatarBg,
          child: Text(
            "${hymn.id}",
            style: TextStyle(color: numberColor, fontWeight: FontWeight.bold),
          ),
        ),
        title: Text(
          _cleanTitle(hymn.title),
          style: TextStyle(
            fontWeight: FontWeight.w600,
            color: textColor,
            fontSize: 16,
          ),
        ),
        trailing: SizedBox(
          width: 104,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              IconButton(
                tooltip: isFavourite
                    ? 'Remove from favourites'
                    : 'Add to favourites',
                icon: Icon(
                  isFavourite
                      ? Icons.bookmark_rounded
                      : Icons.bookmark_border_rounded,
                  color: isFavourite ? appColors?.accent : Colors.grey,
                ),
                onPressed: () async {
                  await toggleHymnInCollection(
                    language: currentLanguage,
                    hymnId: hymn.id,
                  );
                  ref.read(hymnCollectionsRefreshProvider.notifier).state++;
                },
              ),
              IconButton(
                icon: const Icon(Icons.play_arrow_rounded, color: Colors.grey),
                onPressed: () async {
                  bool success = await ref
                      .read(audioProvider.notifier)
                      .playHymn(hymn);
                  if (!success && context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          "Audio for Hymn ${hymn.id} is unavailable.",
                        ),
                        backgroundColor: Colors.redAccent,
                        duration: const Duration(seconds: 2),
                      ),
                    );
                  }
                },
              ),
            ],
          ),
        ),
        onTap: () {
          AnalyticsService().logSelectHymn(
            hymnId: hymn.id,
            hymnTitle: hymn.title,
          );

          // 1. Read the base provider (Change 'hymnalProvider' if your base provider has a different name)
          final fullListState = ref.read(allHymnsProvider);

          // 2. Safely extract the data to fix the 'Object?' error.
          // If it's null (still loading), we fallback to 'allHymns' so the app doesn't crash.
          final List<Hymn> fullHymns = fullListState.value ?? allHymns;

          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (context) => HymnDetailScreen(
                initialHymn: hymn,
                // 3. ✅ Pass the FULL book to the detail screen!
                allHymns: fullHymns,
              ),
            ),
          );
        },
      ),
    );
  }
}

class _StickyTopicHeaderDelegate extends SliverPersistentHeaderDelegate {
  final String title;
  final bool isDark;
  _StickyTopicHeaderDelegate({required this.title, required this.isDark});

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    final appColors = Theme.of(context).extension<AppColors>();
    return Container(
      height: 40,
      color: isDark ? const Color(0xFF121212) : const Color(0xFFF7F4F2),
      alignment: Alignment.centerLeft,
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Text(
        title.toUpperCase(),
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w700,
          color: isDark ? Colors.white70 : appColors?.accent,
          letterSpacing: 1.1,
        ),
      ),
    );
  }

  @override
  double get maxExtent => 40;
  @override
  double get minExtent => 40;
  @override
  bool shouldRebuild(covariant _StickyTopicHeaderDelegate oldDelegate) =>
      oldDelegate.title != title || oldDelegate.isDark != isDark;
}

class _LanguageDrawerBody extends StatefulWidget {
  final HymnLanguage currentLanguage;
  final bool isDark;
  final Color? accentColor;
  final Color textColor;
  final Color searchBg;
  final WidgetRef ref;

  const _LanguageDrawerBody({
    required this.currentLanguage,
    required this.isDark,
    required this.accentColor,
    required this.textColor,
    required this.searchBg,
    required this.ref,
  });

  @override
  State<_LanguageDrawerBody> createState() => _LanguageDrawerBodyState();
}

class _LanguageDrawerBodyState extends State<_LanguageDrawerBody> {
  String _searchQuery = '';

  @override
  Widget build(BuildContext context) {
    final sorted = [...HymnLanguage.values]
      ..sort((a, b) => a.label.compareTo(b.label));
    final filtered = _searchQuery.isEmpty
        ? sorted
        : sorted
              .where((l) =>
                  l.label.toLowerCase().contains(_searchQuery.toLowerCase()))
              .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
          decoration: BoxDecoration(color: widget.accentColor),
          child: const Text(
            "Select Language",
            style: TextStyle(
              color: Colors.white,
              fontSize: 18,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: TextField(
            onChanged: (val) => setState(() => _searchQuery = val),
            style: TextStyle(color: widget.textColor, fontSize: 14),
            decoration: InputDecoration(
              hintText: "Search languages...",
              hintStyle: TextStyle(
                color: widget.isDark ? Colors.grey[500] : Colors.grey[400],
                fontSize: 14,
              ),
              prefixIcon: const Icon(Icons.search, size: 20),
              prefixIconColor: Colors.grey,
              filled: true,
              fillColor: widget.searchBg,
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide.none,
              ),
            ),
          ),
        ),
        const SizedBox(height: 4),
        Expanded(
          child: ListView.builder(
            itemCount: filtered.length,
            itemBuilder: (context, index) {
              final lang = filtered[index];
              final isSelected = lang == widget.currentLanguage;
              return ListTile(
                leading: Icon(
                  isSelected
                      ? Icons.radio_button_checked
                      : Icons.radio_button_unchecked,
                  color: isSelected ? widget.accentColor : Colors.grey,
                ),
                title: Text(
                  lang.label,
                  style: TextStyle(
                    fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                    color: widget.textColor,
                    fontSize: 16,
                  ),
                ),
                trailing: isSelected
                    ? Icon(Icons.check, color: widget.accentColor)
                    : null,
                onTap: () {
                  widget.ref.read(hymnLanguageProvider.notifier).state = lang;
                  Navigator.pop(context);
                },
              );
            },
          ),
        ),
      ],
    );
  }
}
