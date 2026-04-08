import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hive_flutter/hive_flutter.dart';
import '../models/book_meta.dart';
import '../services/egw_api_service.dart'; // ✅ Import API Service
import 'egw_book_detail_screen.dart';

class EGWTableOfContentsScreen extends StatefulWidget {
  final BookMeta bookMeta;

  const EGWTableOfContentsScreen({super.key, required this.bookMeta});

  @override
  State<EGWTableOfContentsScreen> createState() =>
      _EGWTableOfContentsScreenState();
}

class _EGWTableOfContentsScreenState extends State<EGWTableOfContentsScreen> {
  final EgwApiService _apiService = EgwApiService(); // ✅ API Service Instance
  List<dynamic> _chapters = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadChapters();
  }

  /// 📥 Load Chapters (Hybrid: Local vs API)
  Future<void> _loadChapters() async {
    setState(() => _isLoading = true);

    try {
      if (widget.bookMeta.filePath.isNotEmpty) {
        // A. LOCAL BOOK: Load from Assets
        final String response = await rootBundle.loadString(
          widget.bookMeta.filePath,
        );
        final Map<String, dynamic> data = json.decode(response);
        if (mounted) {
          setState(() {
            _chapters = data['chapters'];
            _isLoading = false;
          });
        }
      } else {
        // B. API BOOK: Fetch from Web
        final Box cacheBox = await Hive.openBox('devotionals_cache');
        final String tocKey = 'egw_toc_list_${widget.bookMeta.id}';
        List<dynamic> toc = [];

        if (cacheBox.containsKey(tocKey)) {
          final dynamic cached = cacheBox.get(tocKey);
          if (cached is String) {
            final decoded = jsonDecode(cached);
            if (decoded is List) toc = decoded;
          } else if (cached is List) {
            toc = cached;
          }
        }

        if (toc.isEmpty) {
          try {
            toc = await _apiService.fetchTableOfContents(widget.bookMeta.id);
            if (toc.isNotEmpty) {
              await cacheBox.put(tocKey, jsonEncode(toc));
            }
          } catch (e) {
            debugPrint(
              "⚠️ TOC network fetch failed. Using offline fallback. $e",
            );
          }
        }

        if (toc.isEmpty) {
          toc = _buildOfflineTocFromChapterCache(cacheBox);
        }

        if (mounted) {
          setState(() {
            _chapters = toc;
            _isLoading = false;
          });
        }
      }
    } catch (e) {
      debugPrint("Error loading TOC: $e");
      if (mounted) setState(() => _isLoading = false);
    }
  }

  List<Map<String, dynamic>> _buildOfflineTocFromChapterCache(Box cacheBox) {
    final String prefix = 'egw_${widget.bookMeta.id}_chap_';
    final List<Map<String, dynamic>> rows = [];
    final Set<int> seenChapterIds = <int>{};

    for (final dynamic key in cacheBox.keys) {
      final String keyStr = key.toString();
      if (!keyStr.startsWith(prefix)) continue;

      final int? chapterId = int.tryParse(keyStr.substring(prefix.length));
      if (chapterId == null ||
          chapterId <= 0 ||
          seenChapterIds.contains(chapterId)) {
        continue;
      }
      seenChapterIds.add(chapterId);

      String title = "Chapter $chapterId";
      final dynamic cachedChapter = cacheBox.get(keyStr);
      if (cachedChapter is Map) {
        final map = Map<String, dynamic>.from(cachedChapter);
        final cachedTitle = (map['title'] ?? '').toString().trim();
        if (cachedTitle.isNotEmpty) {
          title = cachedTitle;
        }
      }

      rows.add({
        'id': chapterId.toString(),
        'chapter_number': chapterId,
        'title': title,
      });
    }

    rows.sort((a, b) {
      final int left = int.tryParse((a['id'] ?? '').toString()) ?? 0;
      final int right = int.tryParse((b['id'] ?? '').toString()) ?? 0;
      return left.compareTo(right);
    });
    return rows;
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final appBarColor = isDark ? Colors.grey[900] : const Color(0xFF06275C);
    final textColor = isDark ? Colors.white : Colors.black87;
    final iconColor = isDark ? Colors.white70 : Colors.grey;
    final avatarBgColor = isDark
        ? Colors.grey[800]
        : const Color(0xFF06275C).withOpacity(0.1);
    final avatarTextColor = isDark ? Colors.white : const Color(0xFF06275C);

    final bool canSearch = !_isLoading && _chapters.isNotEmpty;

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.bookMeta.title),
        backgroundColor: appBarColor,
        foregroundColor: Colors.white,
        actions: [
          if (canSearch)
            IconButton(
              icon: const Icon(Icons.search),
              tooltip: "Search in this book",
              onPressed: () {
                showSearch(
                  context: context,
                  delegate: EGWBookSearchDelegate(
                    bookMeta: widget.bookMeta,
                    chapters: _chapters,
                  ),
                );
              },
            ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : ListView.builder(
              itemCount: _chapters.length,
              itemBuilder: (context, index) {
                final chapter = _chapters[index];

                // Handle API vs Local key differences
                final String title = chapter['title'] ?? "Chapter ${index + 1}";
                final String number =
                    "${chapter['chapter_number'] ?? chapter['chapter'] ?? (index + 1)}";

                return Column(
                  children: [
                    ListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 5,
                      ),
                      leading: CircleAvatar(
                        backgroundColor: avatarBgColor,
                        child: Text(
                          number,
                          style: TextStyle(
                            color: avatarTextColor,
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                          ),
                        ),
                      ),
                      title: Text(
                        title,
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          color: textColor,
                        ),
                      ),
                      trailing: Icon(
                        Icons.arrow_forward_ios,
                        size: 14,
                        color: iconColor,
                      ),
                      onTap: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (context) => EGWBookDetailScreen(
                              bookMeta: widget.bookMeta,
                              initialChapterIndex: index,
                            ),
                          ),
                        );
                      },
                    ),
                    Divider(
                      height: 1,
                      indent: 70,
                      color: isDark ? Colors.grey[800] : Colors.grey[300],
                    ),
                  ],
                );
              },
            ),
    );
  }
}

// --- SEARCH DELEGATE (Local Books Only) ---
class EGWBookSearchDelegate extends SearchDelegate {
  final BookMeta bookMeta;
  final List<dynamic> chapters;

  EGWBookSearchDelegate({required this.bookMeta, required this.chapters});

  @override
  List<Widget>? buildActions(BuildContext context) => [
    IconButton(icon: const Icon(Icons.clear), onPressed: () => query = ''),
  ];

  @override
  Widget? buildLeading(BuildContext context) => IconButton(
    icon: const Icon(Icons.arrow_back),
    onPressed: () => close(context, null),
  );

  @override
  Widget buildResults(BuildContext context) => _buildSearchResults(context);

  @override
  Widget buildSuggestions(BuildContext context) => _buildSearchResults(context);

  Widget _buildSearchResults(BuildContext context) {
    if (query.isEmpty) {
      return const Center(child: Text("Search inside this book..."));
    }

    final lowerQuery = query.toLowerCase();
    final List<Map<String, dynamic>> results = [];

    for (int i = 0; i < chapters.length; i++) {
      final chapter = chapters[i];
      final title = (chapter['title'] ?? "Chapter ${i + 1}").toString();
      final number =
          (chapter['chapter_number'] ??
                  chapter['chapter'] ??
                  chapter['id'] ??
                  (i + 1))
              .toString();

      final haystack = "$title $number".toLowerCase();
      if (!haystack.contains(lowerQuery)) continue;

      results.add({
        'chapterIndex': i,
        'chapterTitle': title,
        'chapterNumber': number,
      });
    }

    if (results.isEmpty) {
      return const Center(child: Text("No matches found."));
    }

    return ListView.builder(
      itemCount: results.length,
      itemBuilder: (context, index) {
        final result = results[index];
        return ListTile(
          title: Text(
            result['chapterTitle'],
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
          subtitle: Text("Chapter ${result['chapterNumber']}"),
          onTap: () {
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (context) => EGWBookDetailScreen(
                  bookMeta: bookMeta,
                  initialChapterIndex: result['chapterIndex'] as int,
                ),
              ),
            );
          },
        );
      },
    );
  }
}
