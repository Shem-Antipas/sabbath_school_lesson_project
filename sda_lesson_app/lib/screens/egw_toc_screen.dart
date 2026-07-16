import 'dart:convert';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hive_flutter/hive_flutter.dart';
import '../models/book_meta.dart';
import '../services/egw_api_service.dart'; // ✅ Import API Service
import 'egw_book_detail_screen.dart';
import '../widgets/app_ui.dart';
import '../theme/app_colors.dart';
import '../widgets/skeleton_loader.dart';
import '../utils/search_highlight_helper.dart';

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
    final appColors = Theme.of(context).extension<AppColors>();
    final textColor = isDark ? Colors.white : Colors.black87;
    final iconColor = isDark ? Colors.white70 : Colors.grey;
    final avatarBgColor = isDark
        ? Colors.grey[800]
        : appColors!.accent.withValues(alpha: 0.1);
    final avatarTextColor = isDark ? Colors.white : appColors!.accent;

    final bool canSearch = !_isLoading && _chapters.isNotEmpty;

    return Scaffold(
      appBar: buildStandardAppBar(
        context: context,
        title: Text(widget.bookMeta.title),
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
          ? const AppSkeletonLoader(layout: SkeletonLayout.list, itemCount: 8)
          : _chapters.isEmpty
          ? AppEmptyState(
              icon: Icons.menu_book_outlined,
              title: "No Chapters Found",
              subtitle:
                  "No table of contents is cached for ${widget.bookMeta.title}.",
              ctaLabel: "Retry",
              onPressed: _loadChapters,
            )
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

// --- SEARCH DELEGATE ---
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

  Map<String, dynamic> _parseHtmlContent(String rawHtml) {
    String processed = rawHtml
        .replaceAll(
          RegExp(r'<sup[^>]*>.*?<\/sup>', caseSensitive: false, dotAll: true),
          '',
        )
        .replaceAll(RegExp(r'<\/h[1-6]>', caseSensitive: false), '\n\n')
        .replaceAll(RegExp(r'<h[1-6][^>]*>', caseSensitive: false), '')
        .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
        .replaceAll(RegExp(r'<\/p>', caseSensitive: false), '\n\n')
        .replaceAll(RegExp(r'<\/div>', caseSensitive: false), '\n\n')
        .replaceAll(RegExp(r'\n\s*\n'), '\n\n');

    processed = processed
        .replaceAll(RegExp(r'<b>', caseSensitive: false), '[[[BOLD]]]')
        .replaceAll(RegExp(r'<\/b>', caseSensitive: false), '[[[END_BOLD]]]')
        .replaceAll(RegExp(r'<[^>]*>'), '')
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&amp;', '&')
        .replaceAll('&quot;', '"')
        .replaceAll('&#8217;', "'")
        .replaceAll('&#8220;', '"')
        .replaceAll('&#8221;', '"')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('[[[BOLD]]]', '<b>')
        .replaceAll('[[[END_BOLD]]]', '</b>');

    final boldRanges = <_SearchRangeStyle>[];
    final cleanBuffer = StringBuffer();
    final boldExp = RegExp(r'<b>(.*?)</b>', dotAll: true);
    String remaining = processed;

    while (remaining.isNotEmpty) {
      final match = boldExp.firstMatch(remaining);
      if (match == null) {
        cleanBuffer.write(remaining);
        break;
      }
      cleanBuffer.write(remaining.substring(0, match.start));
      final start = cleanBuffer.length;
      cleanBuffer.write(match.group(1) ?? '');
      final end = cleanBuffer.length;
      boldRanges.add(_SearchRangeStyle(start: start, end: end));
      remaining = remaining.substring(match.end);
    }

    return {'text': cleanBuffer.toString().trim(), 'boldRanges': boldRanges};
  }

  void _addResult(
    List<Map<String, dynamic>> list,
    String text,
    int localIndex,
    String chapterTitle,
    String rawQuery,
    int chapterIndex,
    String chapterNumber,
    String matchedIn, {
    int? chapterId,
    bool allowKeywordFallback = true,
  }) {
    final matchCount = SearchHighlightHelper.countMatches(
      text,
      rawQuery,
      allowKeywordFallback: allowKeywordFallback,
    );
    if (matchCount <= 0) return;

    final matchIndex =
        SearchHighlightHelper.firstRange(
          text,
          rawQuery,
          allowKeywordFallback: allowKeywordFallback,
        )?.start ??
        0;
    final start = (matchIndex - 20).clamp(0, text.length);
    final end = (matchIndex + rawQuery.length + 50).clamp(0, text.length);
    final snippet = "...${text.substring(start, end).replaceAll('\n', ' ')}...";

    list.add({
      'chapterIndex': chapterIndex,
      'chapterTitle': chapterTitle,
      'chapterNumber': chapterNumber,
      if (chapterId != null) 'chapterId': chapterId,
      'localIndex': localIndex,
      'matchCount': matchCount,
      'matchedIn': matchedIn,
      'snippet': snippet,
    });
  }

  List<Map<String, dynamic>> _mergeResultsByChapter(
    List<Map<String, dynamic>> rawResults,
  ) {
    final merged = <int, Map<String, dynamic>>{};
    for (final item in rawResults) {
      final chapterIndex = (item['chapterIndex'] as int?) ?? 0;
      final existing = merged[chapterIndex];
      if (existing == null) {
        merged[chapterIndex] = Map<String, dynamic>.from(item);
        continue;
      }

      existing['matchCount'] =
          ((existing['matchCount'] as int?) ?? 0) +
          ((item['matchCount'] as int?) ?? 0);

      final currentLocal = (existing['localIndex'] as int?) ?? 0;
      final incomingLocal = (item['localIndex'] as int?) ?? currentLocal;
      if (incomingLocal < currentLocal) {
        existing['localIndex'] = incomingLocal;
        existing['snippet'] = item['snippet'];
      }

      final tags = <String>{
        ...(existing['matchedIn']?.toString().split(' + ') ?? const []),
        ...(item['matchedIn']?.toString().split(' + ') ?? const []),
      }..removeWhere((tag) => tag.trim().isEmpty);
      existing['matchedIn'] = tags.join(' + ');

      existing['chapterId'] ??= item['chapterId'];
    }

    return merged.values.toList()..sort((a, b) {
      final left = (a['chapterIndex'] as int?) ?? 0;
      final right = (b['chapterIndex'] as int?) ?? 0;
      return left.compareTo(right);
    });
  }

  Widget _buildTocSuggestions(BuildContext context) {
    if (query.isEmpty) {
      return const AppEmptyState(
        icon: Icons.manage_search_rounded,
        title: "Search This Book",
        subtitle: "Type chapter title, number, or any keyword.",
      );
    }

    final List<Map<String, dynamic>> suggestions = [];
    final allowKeywordFallback = !query.trim().contains(RegExp(r'\s+'));

    for (int i = 0; i < chapters.length; i++) {
      final chapter = chapters[i];
      final title = (chapter['title'] ?? "Chapter ${i + 1}").toString();
      final number =
          (chapter['chapter_number'] ??
                  chapter['chapter'] ??
                  chapter['id'] ??
                  (i + 1))
              .toString();

      final haystack = "$title $number";
      final tocMatches = SearchHighlightHelper.countMatches(
        haystack,
        query,
        allowKeywordFallback: allowKeywordFallback,
      );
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
      return AppEmptyState(
        icon: Icons.search_off_rounded,
        title: "No Title Matches Yet",
        subtitle:
            "This phrase wasn't found in chapter titles. Search chapter keywords instead.",
        ctaLabel: "Search in chapter keywords",
        onPressed: () => showResults(context),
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
      return const AppEmptyState(
        icon: Icons.manage_search_rounded,
        title: "Search This Book",
        subtitle: "Type a word or phrase to scan chapters for matches.",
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
          return const AppEmptyState(
            icon: Icons.find_in_page_outlined,
            title: "No Matches Found",
            subtitle: "No result found in TOC titles or chapter keywords.",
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
    final String snippet = (result['snippet'] ?? '').toString();
    return ListTile(
      title: Text(
        result['chapterTitle']?.toString() ?? 'Chapter',
        style: const TextStyle(fontWeight: FontWeight.bold),
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text("Chapter ${result['chapterNumber']} • $matchedIn"),
          if (snippet.isNotEmpty)
            Text(snippet, maxLines: 2, overflow: TextOverflow.ellipsis),
        ],
      ),
      trailing: AppMatchBadge(count: matchCount),
      isThreeLine: snippet.isNotEmpty,
      onTap: () {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (context) => EGWBookDetailScreen(
              bookMeta: bookMeta,
              initialChapterIndex: result['chapterIndex'] as int,
              initialChapterId: result['chapterId'] as int?,
              initialIndex: (result['localIndex'] as int?) ?? 0,
              searchQuery: query.trim(),
            ),
          ),
        );
      },
    );
  }

  Future<bool> _hasNetworkConnection() async {
    final List<ConnectivityResult> results = await Connectivity()
        .checkConnectivity();
    return !results.contains(ConnectivityResult.none);
  }

  List<Map<String, dynamic>> _searchTocOnly(String rawQuery) {
    final rawResults = <Map<String, dynamic>>[];
    final allowKeywordFallback = !rawQuery.trim().contains(RegExp(r'\s+'));

    for (int i = 0; i < chapters.length; i++) {
      final chapter = chapters[i];
      final title = (chapter['title'] ?? "Chapter ${i + 1}").toString();
      final number =
          (chapter['chapter_number'] ??
                  chapter['chapter'] ??
                  chapter['id'] ??
                  (i + 1))
              .toString();
      final chapterId = _extractApiChapterNumber(chapter, i + 1);

      _addResult(
        rawResults,
        "$title $number",
        0,
        title,
        rawQuery,
        i,
        number,
        'TOC',
        chapterId: chapterId,
        allowKeywordFallback: allowKeywordFallback,
      );
    }

    return rawResults;
  }

  Future<List<Map<String, dynamic>>> _searchOnlineBook(String rawQuery) async {
    final rawResults = await _apiService.searchLibrary(
      query: rawQuery,
      limit: 100,
    );
    if (rawResults.isEmpty) return <Map<String, dynamic>>[];

    final searchResults = <Map<String, dynamic>>[];
    for (final raw in rawResults) {
      if (!_onlineResultBelongsToBook(raw)) continue;

      final snippet = _stripSearchMarkup(
        (raw['snippet'] ?? raw['content'] ?? '').toString(),
      );
      if (snippet.trim().isEmpty) continue;

      final refcode = (raw['refcode_short'] ?? '').toString().trim();
      final chapterId = _extractChapterIdFromSearchResult(raw);
      final chapterIndex = chapterId == null
          ? 0
          : _chapterIndexForChapterId(chapterId);
      final chapterTitle = _chapterTitleForIndex(
        chapterIndex,
        fallback: refcode.isNotEmpty ? refcode : bookMeta.title,
      );
      final chapterNumber = _chapterNumberForIndex(
        chapterIndex,
        fallback: chapterId?.toString() ?? '${chapterIndex + 1}',
      );
      final matchCount = SearchHighlightHelper.countMatches(snippet, rawQuery);

      searchResults.add({
        'chapterIndex': chapterIndex,
        'chapterTitle': chapterTitle,
        'chapterNumber': chapterNumber,
        if (chapterId != null) 'chapterId': chapterId,
        'localIndex': 0,
        'matchCount': matchCount <= 0 ? 1 : matchCount,
        'matchedIn': refcode.isNotEmpty
            ? 'Online Search • $refcode'
            : 'Online Search',
        'snippet': snippet,
      });
    }

    return searchResults;
  }

  bool _onlineResultBelongsToBook(Map<String, dynamic> raw) {
    final pubCode = (raw['pub_code'] ?? '').toString().toUpperCase().trim();
    final pubName = _normalizeSearchText((raw['pub_name'] ?? '').toString());
    final paraId = (raw['para_id'] ?? '').toString();
    final paraBookId = paraId.contains('.') ? paraId.split('.').first : '';

    if (paraBookId.isNotEmpty && paraBookId == bookMeta.id) return true;
    if (pubCode.isNotEmpty &&
        bookMeta.tags.any((tag) => tag.toUpperCase() == pubCode)) {
      return true;
    }
    return pubName.isNotEmpty &&
        _normalizeSearchText(bookMeta.title) == pubName;
  }

  int? _extractChapterIdFromSearchResult(Map<String, dynamic> raw) {
    final paraId = (raw['para_id'] ?? '').toString();
    if (paraId.contains('.')) {
      return int.tryParse(paraId.split('.').last);
    }
    if (paraId.isNotEmpty) return int.tryParse(paraId);
    for (final key in const ['chapter_id', 'chapter', 'id', 'puborder']) {
      final value = raw[key];
      if (value == null) continue;
      final parsed = int.tryParse(value.toString());
      if (parsed != null && parsed > 0) return parsed;
    }
    return null;
  }

  int _chapterIndexForChapterId(int chapterId) {
    var bestIndex = 0;
    var bestChapterId = 0;
    for (int i = 0; i < chapters.length; i++) {
      final resolved = _extractApiChapterNumber(chapters[i], i + 1);
      if (resolved == chapterId) return i;
      if (resolved > 0 && resolved <= chapterId && resolved > bestChapterId) {
        bestChapterId = resolved;
        bestIndex = i;
      }
    }
    return bestIndex;
  }

  String _chapterTitleForIndex(int chapterIndex, {required String fallback}) {
    if (chapterIndex < 0 || chapterIndex >= chapters.length) return fallback;
    final chapter = chapters[chapterIndex];
    if (chapter is! Map) return fallback;
    final title = (chapter['title'] ?? '').toString().trim();
    return title.isEmpty ? fallback : title;
  }

  String _chapterNumberForIndex(int chapterIndex, {required String fallback}) {
    if (chapterIndex < 0 || chapterIndex >= chapters.length) return fallback;
    final chapter = chapters[chapterIndex];
    if (chapter is! Map) return fallback;
    final number =
        (chapter['chapter_number'] ??
                chapter['chapter'] ??
                chapter['id'] ??
                chapter['number'] ??
                fallback)
            .toString();
    return number.trim().isEmpty ? fallback : number;
  }

  String _stripSearchMarkup(String value) {
    return value
        .replaceAll(RegExp(r'</?mark>', caseSensitive: false), '')
        .replaceAll(RegExp(r'<[^>]*>'), '')
        .replaceAll('&nbsp;', ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  Future<List<Map<String, dynamic>>> _searchBook(String rawQuery) async {
    final String normalizedQuery = _normalizeSearchText(rawQuery);
    if (normalizedQuery.isEmpty) return <Map<String, dynamic>>[];

    if (bookMeta.filePath.isEmpty && await _hasNetworkConnection()) {
      final rawResults = _searchTocOnly(rawQuery);
      rawResults.addAll(await _searchOnlineBook(rawQuery));
      return _mergeResultsByChapter(rawResults);
    }

    final sources = <_ChapterSearchSource>[];
    var hasPhraseMatchInBook = false;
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
      final int chapterId = _extractApiChapterNumber(chapter, i + 1);

      String content = '';
      if (bookMeta.filePath.isNotEmpty) {
        content = (chapter['content'] ?? '').toString();
      } else {
        final String cacheKey = 'egw_${bookMeta.id}_chap_$chapterId';
        final dynamic cachedChapter = cacheBox.get(cacheKey);
        if (cachedChapter is Map) {
          content = (cachedChapter['content'] ?? '').toString();
        }

        if (content.trim().isEmpty) {
          try {
            content = await _apiService
                .fetchChapterContent(bookMeta.id, chapterId)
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

      final parsed = _parseHtmlContent(content);
      final fullCleanText = (parsed['text'] ?? '').toString();
      final fullBoldRanges =
          (parsed['boldRanges'] as List?)?.cast<_SearchRangeStyle>() ??
          const <_SearchRangeStyle>[];
      final tocHaystack = "$title $number";

      hasPhraseMatchInBook =
          hasPhraseMatchInBook ||
          SearchHighlightHelper.hasPhraseMatch(tocHaystack, rawQuery) ||
          SearchHighlightHelper.hasPhraseMatch(fullCleanText, rawQuery);

      sources.add(
        _ChapterSearchSource(
          chapterIndex: i,
          chapterId: chapterId,
          title: title,
          number: number,
          tocHaystack: tocHaystack,
          cleanText: fullCleanText,
          boldRanges: fullBoldRanges,
        ),
      );
    }

    final rawResults = <Map<String, dynamic>>[];
    final allowKeywordFallback = !hasPhraseMatchInBook;

    for (final source in sources) {
      final title = source.title;
      final number = source.number;
      final chapterId = source.chapterId;

      _addResult(
        rawResults,
        source.tocHaystack,
        0,
        title,
        rawQuery,
        source.chapterIndex,
        number,
        'TOC',
        chapterId: chapterId,
        allowKeywordFallback: allowKeywordFallback,
      );

      final hardParagraphs = source.cleanText.split('\n\n');
      var currentGlobalOffset = 0;
      var localItemIndex = 1;

      for (final paragraph in hardParagraphs) {
        if (paragraph.trim().isEmpty) {
          currentGlobalOffset += paragraph.length + 2;
          continue;
        }

        final chunkStart = currentGlobalOffset;
        final chunkEnd = chunkStart + paragraph.length;

        final splitPoints = <int>[];
        for (final range in source.boldRanges) {
          if (range.start > chunkStart && range.start < chunkEnd) {
            splitPoints.add(range.start - chunkStart);
          }
        }
        splitPoints.sort();

        final boldSplitChunks = <String>[];
        var previousSplit = 0;
        for (final point in splitPoints) {
          boldSplitChunks.add(paragraph.substring(previousSplit, point).trim());
          previousSplit = point;
        }
        boldSplitChunks.add(paragraph.substring(previousSplit).trim());

        for (final chunk in boldSplitChunks) {
          if (chunk.isEmpty) continue;

          final sentenceSplit = RegExp(r'(?<=[.?!])\s+');
          final sentences = chunk.split(sentenceSplit);

          if (sentences.length <= 8) {
            _addResult(
              rawResults,
              chunk,
              localItemIndex,
              title,
              rawQuery,
              source.chapterIndex,
              number,
              'Keyword',
              chapterId: chapterId,
              allowKeywordFallback: allowKeywordFallback,
            );
            localItemIndex++;
          } else {
            final buffer = StringBuffer();
            var sentenceCount = 0;
            for (final sentence in sentences) {
              buffer.write(sentence.trim());
              buffer.write(' ');
              sentenceCount++;

              if (sentenceCount >= 8 || buffer.length > 800) {
                _addResult(
                  rawResults,
                  buffer.toString().trim(),
                  localItemIndex,
                  title,
                  rawQuery,
                  source.chapterIndex,
                  number,
                  'Keyword',
                  chapterId: chapterId,
                  allowKeywordFallback: allowKeywordFallback,
                );
                localItemIndex++;
                buffer.clear();
                sentenceCount = 0;
              }
            }

            if (buffer.isNotEmpty) {
              _addResult(
                rawResults,
                buffer.toString().trim(),
                localItemIndex,
                title,
                rawQuery,
                source.chapterIndex,
                number,
                'Keyword',
                chapterId: chapterId,
                allowKeywordFallback: allowKeywordFallback,
              );
              localItemIndex++;
            }
          }
        }
        currentGlobalOffset += paragraph.length + 2;
      }
    }

    return _mergeResultsByChapter(rawResults);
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

class _SearchRangeStyle {
  final int start;
  final int end;

  const _SearchRangeStyle({required this.start, required this.end});
}

class _ChapterSearchSource {
  final int chapterIndex;
  final int chapterId;
  final String title;
  final String number;
  final String tocHaystack;
  final String cleanText;
  final List<_SearchRangeStyle> boldRanges;

  const _ChapterSearchSource({
    required this.chapterIndex,
    required this.chapterId,
    required this.title,
    required this.number,
    required this.tocHaystack,
    required this.cleanText,
    required this.boldRanges,
  });
}
