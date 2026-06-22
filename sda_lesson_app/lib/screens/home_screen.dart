import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../providers/data_providers.dart';
import 'lesson_list_screen.dart';
import 'package:sda_lesson_app/widgets/connection_error_card.dart';
import 'package:sda_lesson_app/widgets/skeleton_loader.dart';
import 'package:sda_lesson_app/widgets/app_ui.dart';
import 'package:sda_lesson_app/theme/app_theme.dart';
import 'package:sda_lesson_app/utils/search_highlight_helper.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  // --- SEARCH STATE ---
  bool _isSearching = false;
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = "";

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final asyncQuarterlies = ref.watch(quarterlyListProvider);
    // ✅ Watch the current language to update UI if needed
    final currentLang = ref.watch(languageProvider);

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final backgroundColor = Theme.of(context).scaffoldBackgroundColor;
    final appBarColor =
        Theme.of(context).appBarTheme.backgroundColor ?? AppTokens.brandBlue;
    final appBarIsDark =
        ThemeData.estimateBrightnessForColor(appBarColor) == Brightness.dark;
    final appBarForeground = appBarIsDark ? Colors.white : Colors.black;
    final appBarSearchFill = appBarIsDark
        ? Colors.white.withValues(alpha: 0.14)
        : Theme.of(context).colorScheme.surfaceContainerHighest;
    final appBarSearchTextColor = appBarIsDark
        ? Colors.white
        : Theme.of(context).colorScheme.onSurface;
    final activeLangColor = AppTokens.interactiveBlue(
      Theme.of(context).brightness,
    );
    final popupBgColor = isDark ? const Color(0xFF1F1F1F) : Colors.white;

    return Scaffold(
      backgroundColor: backgroundColor,
      appBar: buildStandardAppBar(
        context: context,
        backgroundColor: appBarColor,
        foregroundColor: appBarForeground,
        title: _isSearching
            ? TextField(
                controller: _searchController,
                autofocus: true,
                cursorColor: appBarSearchTextColor,
                style: TextStyle(color: appBarSearchTextColor),
                decoration: InputDecoration(
                  hintText: "Search lessons...",
                  hintStyle: TextStyle(
                    color: appBarSearchTextColor.withValues(alpha: 0.72),
                  ),
                  filled: true,
                  fillColor: appBarSearchFill,
                  border: InputBorder.none,
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                ),
                onChanged: (value) =>
                    setState(() => _searchQuery = value.toLowerCase()),
              )
            : Text(
                "Sabbath School",
                style: TextStyle(
                  color: appBarForeground,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 0.5,
                ),
              ),
        actions: [
          // ✅ NEW: Language Switcher
          if (!_isSearching)
            PopupMenuButton<String>(
              icon: Icon(Icons.language, color: appBarForeground),
              tooltip: "Change Language",
              color: popupBgColor,
              onSelected: (String value) {
                // This updates the provider, triggering a full app refresh!
                ref.read(languageProvider.notifier).state = value;
                SharedPreferences.getInstance().then((prefs) {
                  prefs.setString('app_language', value);
                });
              },
              itemBuilder: (BuildContext context) => <PopupMenuEntry<String>>[
                PopupMenuItem<String>(
                  value: 'en',
                  child: Row(
                    children: [
                      const Text(
                        "🇺🇸 ",
                        style: TextStyle(fontSize: 20),
                      ), // Flag Emoji
                      const SizedBox(width: 8),
                      Text(
                        "English",
                        style: TextStyle(
                          fontWeight: currentLang == 'en'
                              ? FontWeight.bold
                              : FontWeight.normal,
                          color: currentLang == 'en' ? activeLangColor : null,
                        ),
                      ),
                      if (currentLang == 'en') ...[
                        const Spacer(),
                        Icon(Icons.check, size: 18, color: activeLangColor),
                      ],
                    ],
                  ),
                ),
                PopupMenuItem<String>(
                  value: 'sw',
                  child: Row(
                    children: [
                      const Text(
                        "🇹🇿 ",
                        style: TextStyle(fontSize: 20),
                      ), // Flag Emoji
                      const SizedBox(width: 8),
                      Text(
                        "Swahili",
                        style: TextStyle(
                          fontWeight: currentLang == 'sw'
                              ? FontWeight.bold
                              : FontWeight.normal,
                          color: currentLang == 'sw' ? activeLangColor : null,
                        ),
                      ),
                      if (currentLang == 'sw') ...[
                        const Spacer(),
                        Icon(Icons.check, size: 18, color: activeLangColor),
                      ],
                    ],
                  ),
                ),
              ],
            ),

          IconButton(
            tooltip: _isSearching ? "Close Search" : "Search Lessons",
            onPressed: () {
              setState(() {
                if (_isSearching) {
                  _isSearching = false;
                  _searchQuery = "";
                  _searchController.clear();
                } else {
                  _isSearching = true;
                }
              });
            },
            icon: Icon(_isSearching ? Icons.close : Icons.search),
          ),
        ],
      ),
      body: asyncQuarterlies.when(
        data: (quarterlies) {
          // --- 1. SEARCH FILTER ---
          var filteredList = quarterlies.where((q) {
            return _searchQuery.isEmpty ||
                SearchHighlightHelper.countMatches(q.title, _searchQuery) > 0;
          }).toList();

          // --- 2. AGGRESSIVE EXCLUSION (Hide Youth/Children) ---
          filteredList = filteredList.where((q) {
            return !_isYouthOrChildrenQuarterly(q.id, q.title, q.group);
          }).toList();

          // --- 3. CATEGORIZATION LOGIC ---

          // A. Easy Reading (Explicitly marked)
          final easyReading = filteredList.where((q) {
            final t = q.title.toString().toLowerCase();
            final id = q.id.toString().toLowerCase();
            return id.contains('er') || t.contains('easy reading');
          }).toList();

          // B. Inverse / Collegiate (Young Adult) - Keep on Home
          final inverse = filteredList.where((q) {
            final t = q.title.toString().toLowerCase();
            final id = q.id.toString().toLowerCase();
            return id.contains('cq') ||
                id.contains('in') ||
                t.contains('inverse') ||
                t.contains('collegiate');
          }).toList();

          // C. Standard Adult (Whatever is left)
          final adult = filteredList.where((q) {
            final t = q.title.toString().toLowerCase();
            final id = q.id.toString().toLowerCase();

            bool isEasy = id.contains('er') || t.contains('easy reading');
            bool isInverse =
                id.contains('cq') ||
                id.contains('in') ||
                t.contains('inverse') ||
                t.contains('collegiate');

            return !isEasy && !isInverse;
          }).toList();

          // --- 4. BUILD UI ---
          if (filteredList.isEmpty) {
            return const AppEmptyState(
              icon: Icons.search_off_rounded,
              title: "No Lessons Found",
              subtitle:
                  "Try another keyword or switch language to see available quarterlies.",
            );
          }

          return ListView(
            padding: const EdgeInsets.only(top: 20, bottom: 50),
            children: [
              if (currentLang == 'sw') ...[
                if (adult.isNotEmpty)
                  _buildSwahiliGrid(context, "Standard Adult", adult),
                // Note: easyReading and inverse are skipped as they don't exist in Swahili
              ] else ...[
                if (adult.isNotEmpty)
                  _QuarterlySection(
                    title: "Standard Adult",
                    items: adult,
                    seeAllColor: appBarColor,
                  ),
                if (easyReading.isNotEmpty)
                  _QuarterlySection(
                    title: "Easy Reading",
                    items: easyReading,
                    seeAllColor: appBarColor,
                  ),
                if (inverse.isNotEmpty)
                  _QuarterlySection(
                    title: "Inverse & Young Adult",
                    items: inverse,
                    seeAllColor: appBarColor,
                  ),
              ],
            ],
          );
        },
        error: (err, stack) => Center(
          child: ConnectionErrorCard(
            onRetry: () => ref.refresh(quarterlyListProvider),
          ),
        ),
        loading: () =>
            const AppSkeletonLoader(layout: SkeletonLayout.cards, itemCount: 6),
      ),
    );
  }

  bool _isYouthOrChildrenQuarterly(
    String idRaw,
    String titleRaw,
    String groupRaw,
  ) {
    final id = idRaw.toLowerCase();
    final title = titleRaw.toLowerCase();
    final group = groupRaw.toLowerCase();

    if (group.contains('alive-in-jesus') ||
        id.contains('zaij') ||
        id.contains('aij')) {
      return true;
    }

    const bannedKeywords = [
      'beginner',
      'babies',
      'baby',
      'baby steps',
      'growing with jesus',
      'parent book',
      'handouts',
      'kindergarten',
      'primary',
      'junior',
      'powerpoints',
      'cornerstone',
      'real time faith',
      'rtf',
      'alive in jesus',
      'alive-in-jesus',
      'yaq',
      'colliding kingdoms',
      'teacher guide',
    ];

    for (final k in bannedKeywords) {
      if (id.contains(k) || title.contains(k)) return true;
    }

    return id.contains('-bg') ||
        id.contains('-bb') ||
        id.contains('-kd') ||
        id.contains('-pr') ||
        id.contains('-jr') ||
        id.contains('-pp') ||
        id.contains('-rt') ||
        id.contains('-cc');
  }
}

Widget _buildSwahiliGrid(
  BuildContext context,
  String title,
  List<dynamic> items,
) {
  final appBarColor =
      Theme.of(context).appBarTheme.backgroundColor ?? AppTokens.brandBlue;

  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      AppSectionHeader(
        title: title,
        onSeeAll: items.length > 6
            ? () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => SectionViewScreen(
                      title: title,
                      items: items,
                      appBarColor: appBarColor,
                    ),
                  ),
                );
              }
            : null,
      ),

      GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: AppTokens.spaceLg),
        // Limit to 6 items to keep the "Library" feel, or more if you want to fill the whole page
        itemCount: items.length > 6 ? 6 : items.length,
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
          crossAxisSpacing: AppTokens.spaceMd,
          mainAxisSpacing: AppTokens.spaceLg,
          childAspectRatio: AppGridSpecs.contentCardAspectRatio,
        ),
        itemBuilder: (context, index) {
          return QuarterlyCard(item: items[index]);
        },
      ),
    ],
  );
}
// --- HELPER WIDGETS ---

class _QuarterlySection extends StatelessWidget {
  final String title;
  final List<dynamic> items;
  final Color seeAllColor;

  const _QuarterlySection({
    required this.title,
    required this.items,
    required this.seeAllColor,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppSectionHeader(
          title: title,
          onSeeAll: items.length > 5
              ? () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => SectionViewScreen(
                        title: title,
                        items: items,
                        appBarColor: seeAllColor,
                      ),
                    ),
                  );
                }
              : null,
        ),
        SizedBox(
          height: 252,
          child: ListView.separated(
            padding: const EdgeInsets.symmetric(horizontal: AppTokens.spaceLg),
            scrollDirection: Axis.horizontal,
            itemCount: items.length > 5 ? 5 : items.length,
            separatorBuilder: (_, __) =>
                const SizedBox(width: AppTokens.spaceMd),
            itemBuilder: (context, index) {
              return SizedBox(
                width: 168,
                child: QuarterlyCard(item: items[index]),
              );
            },
          ),
        ),
        const SizedBox(height: AppTokens.spaceXs),
      ],
    );
  }
}

class SectionViewScreen extends StatefulWidget {
  final String title;
  final List<dynamic> items;
  final Color appBarColor;

  const SectionViewScreen({
    super.key,
    required this.title,
    required this.items,
    required this.appBarColor,
  });

  @override
  State<SectionViewScreen> createState() => _SectionViewScreenState();
}

class _SectionViewScreenState extends State<SectionViewScreen> {
  final TextEditingController _searchController = TextEditingController();
  bool _isSearching = false;
  String _query = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<dynamic> get _filteredItems {
    if (_query.isEmpty) return widget.items;
    return widget.items.where((item) {
      final haystack = '${item.title} ${item.humanDate} ${item.group ?? ''}'
          .toLowerCase();
      return SearchHighlightHelper.countMatches(haystack, _query) > 0;
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final appBarIsDark =
        ThemeData.estimateBrightnessForColor(widget.appBarColor) ==
        Brightness.dark;
    final foreground = appBarIsDark ? Colors.white : Colors.black;
    final searchFill = appBarIsDark
        ? Colors.white.withValues(alpha: 0.14)
        : colorScheme.surfaceContainerHighest;
    final searchTextColor = appBarIsDark ? Colors.white : colorScheme.onSurface;
    final items = _filteredItems;

    return Scaffold(
      appBar: buildStandardAppBar(
        context: context,
        title: _isSearching
            ? TextField(
                controller: _searchController,
                autofocus: true,
                cursorColor: searchTextColor,
                style: TextStyle(color: searchTextColor),
                decoration: InputDecoration(
                  hintText: 'Search ${widget.title}...',
                  hintStyle: TextStyle(
                    color: searchTextColor.withValues(alpha: 0.72),
                  ),
                  filled: true,
                  fillColor: searchFill,
                  border: InputBorder.none,
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                ),
                onChanged: (value) =>
                    setState(() => _query = value.trim().toLowerCase()),
              )
            : Text(widget.title),
        backgroundColor: widget.appBarColor,
        foregroundColor: foreground,
        actions: [
          IconButton(
            tooltip: _isSearching ? 'Close search' : 'Search',
            icon: Icon(_isSearching ? Icons.close_rounded : Icons.search),
            onPressed: () {
              setState(() {
                if (_isSearching) {
                  _searchController.clear();
                  _query = '';
                }
                _isSearching = !_isSearching;
              });
            },
          ),
        ],
      ),
      body: items.isEmpty
          ? const AppEmptyState(
              icon: Icons.search_off_rounded,
              title: 'No Matches',
              subtitle: 'No lessons matched your search.',
            )
          : GridView.builder(
              padding: const EdgeInsets.all(AppTokens.spaceMd),
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 200,
                childAspectRatio: AppGridSpecs.contentCardAspectRatio,
                crossAxisSpacing: AppTokens.spaceMd,
                mainAxisSpacing: AppTokens.spaceMd,
              ),
              itemCount: items.length,
              itemBuilder: (context, index) =>
                  QuarterlyCard(item: items[index]),
            ),
    );
  }
}

class QuarterlyCard extends StatelessWidget {
  final dynamic item;

  const QuarterlyCard({super.key, required this.item});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final titleColor = isDark ? Colors.white : Colors.black87;
    final subtitleColor = isDark ? Colors.grey[400] : Colors.grey[600];
    const borderRadius = BorderRadius.all(Radius.circular(AppTokens.radiusMd));

    return Semantics(
      button: true,
      label: "Open ${item.title}",
      child: GestureDetector(
        onTap: () {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (context) => LessonListScreen(
                quarterlyId: item.id,
                quarterlyTitle: item.title,
              ),
            ),
          );
        },
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: double.infinity,
              height: 192,
              child: Container(
                width: double.infinity,
                decoration: BoxDecoration(
                  borderRadius: borderRadius,
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(
                        alpha: isDark ? 0.26 : 0.09,
                      ),
                      blurRadius: 10,
                      offset: const Offset(0, 5),
                    ),
                  ],
                ),
                child: AppNetworkCoverImage(
                  imageUrl: item.fullCoverUrl,
                  fit: BoxFit.cover,
                  alignment: Alignment.centerLeft,
                  borderRadius: borderRadius,
                  fallback: Container(
                    color: isDark ? Colors.grey[900] : Colors.grey[200],
                    child: const Center(child: Icon(Icons.broken_image)),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              item.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 15,
                color: titleColor,
                height: 1.08,
              ),
            ),
            const SizedBox(height: 1),
            Text(
              item.humanDate,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: subtitleColor, fontSize: 12, height: 1.1),
            ),
          ],
        ),
      ),
    );
  }
}
