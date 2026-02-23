import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../providers/data_providers.dart';
import 'lesson_list_screen.dart';
import 'package:sda_lesson_app/widgets/connection_error_card.dart';
import 'package:sda_lesson_app/widgets/skeleton_loader.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  final Color royalBlue = const Color(0xFF142042);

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
    final backgroundColor = isDark ? const Color(0xFF121212) : Colors.white;
    final appBarColor = isDark ? const Color(0xFF0F1B3D) : royalBlue;
    final activeLangColor = isDark ? Colors.lightBlueAccent : royalBlue;
    final popupBgColor = isDark ? const Color(0xFF1F1F1F) : Colors.white;

    return Scaffold(
      backgroundColor: backgroundColor,
      appBar: AppBar(
        title: _isSearching
            ? TextField(
                controller: _searchController,
                autofocus: true,
                style: const TextStyle(color: Colors.white),
                decoration: const InputDecoration(
                  hintText: "Search lessons...",
                  hintStyle: TextStyle(color: Colors.white70),
                  border: InputBorder.none,
                ),
                onChanged: (value) =>
                    setState(() => _searchQuery = value.toLowerCase()),
              )
            : const Text(
                "Sabbath School",
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 0.5,
                ),
              ),
        centerTitle: true,
        elevation: 0,
        backgroundColor: appBarColor,
        iconTheme: const IconThemeData(color: Colors.white),
        automaticallyImplyLeading: false,
        actions: [
          // ✅ NEW: Language Switcher
          if (!_isSearching)
            PopupMenuButton<String>(
              icon: const Icon(Icons.language, color: Colors.white),
              tooltip: "Change Language",
              color: popupBgColor,
              onSelected: (String value) {
                // This updates the provider, triggering a full app refresh!
                ref.read(languageProvider.notifier).state = value;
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
            final title = q.title.toString().toLowerCase();
            return title.contains(_searchQuery);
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
            return Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.search_off, size: 60, color: Colors.grey[400]),
                  const SizedBox(height: 10),
                  const Text(
                    "No lessons found",
                    style: TextStyle(color: Colors.grey),
                  ),
                ],
              ),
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
  final isDark = Theme.of(context).brightness == Brightness.dark;
  final headerColor = isDark ? Colors.blue[200] : const Color(0xFF142042);

  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 15),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              title.toUpperCase(),
              style: TextStyle(
                fontSize: 18, // Slightly larger for the main section
                fontWeight: FontWeight.bold,
                color: headerColor,
                letterSpacing: 1.2,
              ),
            ),
            // "See All" only shows if there are actually more than 6 lessons
            if (items.length > 6)
              TextButton(
                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => SectionViewScreen(
                        title: title,
                        items: items,
                        appBarColor: isDark
                            ? const Color(0xFF0F1B3D)
                            : const Color(0xFF142042),
                      ),
                    ),
                  );
                },
                child: const Row(
                  children: [
                    Text("See All"),
                    Icon(Icons.chevron_right, size: 20),
                  ],
                ),
              ),
          ],
        ),
      ),

      GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 24),
        // Limit to 6 items to keep the "Library" feel, or more if you want to fill the whole page
        itemCount: items.length > 6 ? 6 : items.length,
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
          crossAxisSpacing: 20,
          mainAxisSpacing: 25,
          childAspectRatio: 0.65, // Adjust for Swahili title length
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
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final headerColor = isDark ? Colors.blue[200] : const Color(0xFF142042);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 10),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                title.toUpperCase(),
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: headerColor,
                  letterSpacing: 1.0,
                ),
              ),
              if (items.length > 5)
                InkWell(
                  onTap: () {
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
                  },
                  child: Padding(
                    padding: const EdgeInsets.all(4.0),
                    child: Row(
                      children: [
                        Text(
                          "See All",
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: isDark ? Colors.grey[400] : seeAllColor,
                          ),
                        ),
                        Icon(
                          Icons.chevron_right,
                          size: 18,
                          color: isDark ? Colors.grey[400] : seeAllColor,
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
        SizedBox(
          height: 260,
          child: ListView.separated(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            scrollDirection: Axis.horizontal,
            itemCount: items.length > 5 ? 5 : items.length,
            separatorBuilder: (_, __) => const SizedBox(width: 16),
            itemBuilder: (context, index) {
              return SizedBox(
                width: 160,
                child: QuarterlyCard(item: items[index]),
              );
            },
          ),
        ),
        const SizedBox(height: 20),
      ],
    );
  }
}

class SectionViewScreen extends StatelessWidget {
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
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(title),
        backgroundColor: appBarColor,
        iconTheme: const IconThemeData(color: Colors.white),
        titleTextStyle: const TextStyle(color: Colors.white, fontSize: 20),
      ),
      body: GridView.builder(
        padding: const EdgeInsets.all(16),
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 200,
          childAspectRatio: 0.7,
          crossAxisSpacing: 16,
          mainAxisSpacing: 16,
        ),
        itemCount: items.length,
        itemBuilder: (context, index) => QuarterlyCard(item: items[index]),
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

    return GestureDetector(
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
        children: [
          Expanded(
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.1),
                    blurRadius: 8,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: CachedNetworkImage(
                  imageUrl: item.fullCoverUrl,
                  fit: BoxFit.cover,
                  width: double.infinity,
                  placeholder: (context, url) =>
                      Container(color: Colors.grey[300]),
                  errorWidget: (context, url, error) =>
                      const Icon(Icons.broken_image),
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            item.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: 15,
              color: titleColor,
              height: 1.2,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            item.humanDate,
            style: TextStyle(color: subtitleColor, fontSize: 12),
          ),
        ],
      ),
    );
  }
}
