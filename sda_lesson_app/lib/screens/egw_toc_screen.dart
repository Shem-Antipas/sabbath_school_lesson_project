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
  final EgwApiService _apiService = EgwApiService();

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
  Widget buildResults(BuildContext context) => _buildAsyncResults(context);

  @override
  Widget buildSuggestions(BuildContext context) =>
      _buildTocSuggestions(context);

  String _normalizeSearchText(String input) {
    return input
        .toLowerCase()
        .replaceAll('\u00A0', ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  int _countMatches(String text, String rawQuery) {
    final haystack = _normalizeSearchText(text);
    final normalizedQuery = _normalizeSearchText(rawQuery);
    if (haystack.isEmpty || normalizedQuery.isEmpty) return 0;

    final tokens = normalizedQuery
        .split(' ')
        .where((t) => t.isNotEmpty)
        .toList();
    if (tokens.isEmpty) return 0;

    final pattern = tokens.map(RegExp.escape).join(r'\s+');
    return RegExp(pattern, caseSensitive: false).allMatches(haystack).length;
  }

  Widget _buildTocSuggestions(BuildContext context) {
    if (query.isEmpty) {
      return const Center(
        child: Text("Search chapter title, number, or keywords..."),
      );
    }

    final normalizedQuery = _normalizeSearchText(query);
    final List<Map<String, dynamic>> suggestions = [];

    for (int i = 0; i < chapters.length; i++) {
      final chapter = chapters[i];
      final title = (chapter['title'] ?? "Chapter ${i + 1}").toString();
      final number =
          (chapter['chapter_number'] ??
                  chapter['chapter'] ??
                  chapter['id'] ??
                  (i + 1))
              .toString();

      final haystack = _normalizeSearchText("$title $number");
      final tocMatches = _countMatches(haystack, normalizedQuery);
      if (tocMatches <= 0) continue;

      suggestions.add({
        'chapterIndex': i,
        'chapterTitle': title,
        'chapterNumber': number,
        'matchedIn': 'TOC',
        'matchCount': tocMatches,
      });
    }

    if (suggestions.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.search_off, size: 36, color: Colors.grey.shade500),
              const SizedBox(height: 12),
              const Text(
                "No title matches yet.",
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 6),
              const Text(
                "Try searching chapter keywords to find where this phrase appears in the book.",
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 14),
              FilledButton.icon(
                onPressed: () => showResults(context),
                icon: const Icon(Icons.manage_search),
                label: const Text("Search in chapter keywords"),
              ),
            ],
          ),
        ),
      );
    }

    return ListView.builder(
      itemCount: suggestions.length,
      itemBuilder: (context, index) {
        return _buildResultTile(context, suggestions[index]);
      },
    );
  }

  Widget _buildAsyncResults(BuildContext context) {
    final q = query.trim();
    if (q.isEmpty) {
      return const Center(
        child: Text("Type a word or phrase to search this book."),
      );
    }

    return FutureBuilder<List<Map<String, dynamic>>>(
      future: _searchBook(q),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) {
          return Center(child: Text("Search failed: ${snapshot.error}"));
        }
        final results = snapshot.data ?? const <Map<String, dynamic>>[];
        if (results.isEmpty) {
          return const Center(
            child: Text("No matches found in TOC or chapter keywords."),
          );
        }
        return ListView.builder(
          itemCount: results.length,
          itemBuilder: (context, index) {
            return _buildResultTile(context, results[index]);
          },
        );
      },
    );
  }

  Widget _buildResultTile(BuildContext context, Map<String, dynamic> result) {
    final String matchedIn = (result['matchedIn'] ?? 'TOC').toString();
    final int matchCount = (result['matchCount'] as int?) ?? 1;
    return ListTile(
      title: Text(
        result['chapterTitle']?.toString() ?? 'Chapter',
        style: const TextStyle(fontWeight: FontWeight.bold),
      ),
      subtitle: Text("Chapter ${result['chapterNumber']} • $matchedIn"),
      trailing: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: Colors.blue.withOpacity(0.12),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Text(
          "${matchCount}x",
          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12),
        ),
      ),
      onTap: () {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (context) => EGWBookDetailScreen(
              bookMeta: bookMeta,
              initialChapterIndex: result['chapterIndex'] as int,
              searchQuery: query.trim(),
            ),
          ),
        );
      },
    );
  }

  Future<List<Map<String, dynamic>>> _searchBook(String rawQuery) async {
    final String normalizedQuery = _normalizeSearchText(rawQuery);
    if (normalizedQuery.isEmpty) return <Map<String, dynamic>>[];

    final Map<int, Map<String, dynamic>> byChapter =
        <int, Map<String, dynamic>>{};

    for (int i = 0; i < chapters.length; i++) {
      final chapter = chapters[i];
      final title = (chapter['title'] ?? "Chapter ${i + 1}").toString();
      final number =
          (chapter['chapter_number'] ??
                  chapter['chapter'] ??
                  chapter['id'] ??
                  (i + 1))
              .toString();
      final haystack = _normalizeSearchText("$title $number");
      final tocMatches = _countMatches(haystack, normalizedQuery);
      if (tocMatches <= 0) continue;
      byChapter[i] = {
        'chapterIndex': i,
        'chapterTitle': title,
        'chapterNumber': number,
        'matchedIn': 'TOC',
        'matchCount': tocMatches,
      };
    }

    final Box cacheBox = await Hive.openBox('devotionals_cache');
    for (int i = 0; i < chapters.length; i++) {
      final chapter = chapters[i];
      final title = (chapter['title'] ?? "Chapter ${i + 1}").toString();
      final number =
          (chapter['chapter_number'] ??
                  chapter['chapter'] ??
                  chapter['id'] ??
                  (i + 1))
              .toString();

      String content = '';
      if (bookMeta.filePath.isNotEmpty) {
        content = (chapter['content'] ?? '').toString();
      } else {
        final int apiChapterNum = _extractApiChapterNumber(chapter, i + 1);
        final String cacheKey = 'egw_${bookMeta.id}_chap_$apiChapterNum';
        final dynamic cachedChapter = cacheBox.get(cacheKey);
        if (cachedChapter is Map) {
          content = (cachedChapter['content'] ?? '').toString();
        }

        if (content.trim().isEmpty) {
          try {
            content = await _apiService
                .fetchChapterContent(bookMeta.id, apiChapterNum)
                .timeout(const Duration(seconds: 10));
            if (content.trim().isNotEmpty) {
              await cacheBox.put(cacheKey, {
                'title': title,
                'content': content,
              });
            }
          } catch (_) {
            // Keep search responsive even when one chapter fetch fails.
            continue;
          }
        }
      }

      final keywordMatches = _countMatches(content, normalizedQuery);
      if (keywordMatches > 0) {
        final existing = byChapter[i];
        if (existing != null) {
          existing['matchCount'] =
              ((existing['matchCount'] as int?) ?? 0) + keywordMatches;
          final matchedIn = (existing['matchedIn'] ?? '').toString();
          if (!matchedIn.contains('Keyword')) {
            existing['matchedIn'] = '$matchedIn + Keyword';
          }
        } else {
          byChapter[i] = {
            'chapterIndex': i,
            'chapterTitle': title,
            'chapterNumber': number,
            'matchedIn': 'Keyword',
            'matchCount': keywordMatches,
          };
        }
      }
    }

    final results = byChapter.values.toList()
      ..sort((a, b) {
        final left = (a['chapterIndex'] as int?) ?? 0;
        final right = (b['chapterIndex'] as int?) ?? 0;
        return left.compareTo(right);
      });
    return results;
  }

  int _extractApiChapterNumber(dynamic chapter, int fallback) {
    if (chapter is! Map) return fallback;
    final row = Map<String, dynamic>.from(chapter);
    int number = fallback;

    if (row['id'] != null) {
      number = int.tryParse(row['id'].toString()) ?? number;
    } else if (row['para_id'] != null) {
      final String pId = row['para_id'].toString();
      if (pId.contains('.')) {
        number = int.tryParse(pId.split('.').last) ?? number;
      } else {
        number = int.tryParse(pId) ?? number;
      }
    } else if (row['chapter_id'] != null) {
      number = int.tryParse(row['chapter_id'].toString()) ?? number;
    } else if (row['chapter'] != null) {
      number = int.tryParse(row['chapter'].toString()) ?? number;
    } else if (row['chapter_number'] != null) {
      number = int.tryParse(row['chapter_number'].toString()) ?? number;
    } else if (row['number'] != null) {
      number = int.tryParse(row['number'].toString()) ?? number;
    }

    return number;
  }
}
