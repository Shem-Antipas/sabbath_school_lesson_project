import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:hive_flutter/hive_flutter.dart';
import '../models/lesson_content.dart' as reader;
import '../models/book_meta.dart';
import '../providers/app_refresh_providers.dart';
import '../services/app_resume_state_service.dart';
import '../services/egw_api_service.dart';
import '../services/highlight_sync_service.dart';
import '../services/reading_streak_service.dart';
import '../services/resource_link_resolver.dart';
import '../services/tts_voice_service.dart';
import '../theme/app_colors.dart';
import '../utils/bible_reference_parser.dart';
import '../utils/highlight_theme.dart';
import '../utils/search_highlight_helper.dart';
import '../widgets/app_ui.dart';
import '../widgets/connection_error_card.dart';
import '../widgets/skeleton_loader.dart';
import 'reader_screen.dart' show BibleVerseSheet;

// --- DATA MODELS ---
enum ItemType { header, content, navigation }

class BookItem {
  final ItemType type;
  final String text;
  final int chapterIndex;
  final List<RangeStyle> boldRanges;

  BookItem({
    required this.type,
    required this.text,
    required this.chapterIndex,
    this.boldRanges = const [],
  });
}

class Chapter {
  final int number;
  final String title;
  final String content;

  Chapter({required this.number, required this.title, required this.content});
}

class UserHighlight {
  final int chapterIndex;
  final int itemIndex;
  final int startOffset;
  final int endOffset;
  final String colorHex;
  final String previewText;

  UserHighlight({
    required this.chapterIndex,
    required this.itemIndex,
    required this.startOffset,
    required this.endOffset,
    required this.colorHex,
    this.previewText = '',
  });

  Map<String, dynamic> toJson() => {
    'chapterIndex': chapterIndex,
    'itemIndex': itemIndex,
    'startOffset': startOffset,
    'endOffset': endOffset,
    'colorHex': colorHex,
    'previewText': previewText,
  };

  factory UserHighlight.fromJson(Map<String, dynamic> json) => UserHighlight(
    chapterIndex: json['chapterIndex'] ?? 0,
    itemIndex: json['itemIndex'],
    startOffset: json['startOffset'],
    endOffset: json['endOffset'],
    colorHex: json['colorHex'] ?? "0xFF81C784",
    previewText: (json['previewText'] ?? '').toString(),
  );
}

class RangeStyle {
  final int start;
  final int end;
  final bool isBold;
  final Color? backgroundColor;

  RangeStyle({
    required this.start,
    required this.end,
    this.isBold = false,
    this.backgroundColor,
  });
}

class _SearchHit {
  final int itemIndex;

  const _SearchHit({required this.itemIndex});
}

class _SearchHitState {
  final bool hasPhraseMatch;
  final List<_SearchHit> hits;

  const _SearchHitState({required this.hasPhraseMatch, required this.hits});
}

// --- MAIN SCREEN ---
class EGWBookDetailScreen extends StatefulWidget {
  final BookMeta bookMeta;
  final int initialChapterIndex; // 0-based index from TOC list
  final int? initialChapterId;
  final String? searchQuery;
  final int initialIndex; // Scroll Item index (for search jumps)

  const EGWBookDetailScreen({
    super.key,
    required this.bookMeta,
    this.initialChapterIndex = 0,
    this.initialChapterId,
    this.searchQuery,
    this.initialIndex = 0,
  });

  @override
  State<EGWBookDetailScreen> createState() => _EGWBookDetailScreenState();
}

class _EGWBookDetailScreenState extends State<EGWBookDetailScreen> {
  // --- STATE VARIABLES ---
  List<BookItem> _currentViewItems = [];

  // Data Sources
  List<Chapter> _localChapters = [];
  List<dynamic> _apiToc = [];

  // API Service & Cache
  final EgwApiService _apiService = EgwApiService();
  final Map<int, Chapter> _apiChapterCache = {};

  bool _isLoading = true;
  int _currentChapterIndex = 0;
  double _chapterProgress = 0.0;
  double _fontSize = 18.0;

  List<UserHighlight> _userHighlights = [];
  TextSelection? _currentSelection;
  int? _focusedItemIndex;

  final ItemScrollController _itemScrollController = ItemScrollController();
  final ItemPositionsListener _itemPositionsListener =
      ItemPositionsListener.create();

  final FlutterTts flutterTts = FlutterTts();
  bool _isSpeaking = false;
  bool _isPaused = false;
  double _speechRate = 0.5;
  bool _showAudioPlayer = false;
  List<String> _audioQueue = [];
  int _currentQueueIndex = 0;
  int _totalTextLength = 1;
  int _playedTextLength = 0;
  int _currentChunkProgress = 0;

  final ValueNotifier<bool> _playingNotifier = ValueNotifier(false);
  final ValueNotifier<double> _progressNotifier = ValueNotifier(0.0);
  bool _didInitialSearchJump = false;
  bool _searchPhraseMatchInCurrentView = false;
  List<_SearchHit> _searchHits = const <_SearchHit>[];
  int _activeSearchHitIndex = 0;
  final int _resumeSession = AppResumeStateService.claimResumeSession();

  double _currentTtsProgress() {
    if (_totalTextLength <= 0) return 0.0;
    return ((_playedTextLength + _currentChunkProgress) / _totalTextLength)
        .clamp(0.0, 1.0);
  }

  Duration _estimatedAudioDuration() {
    final words = _audioQueue
        .join(' ')
        .split(RegExp(r'\s+'))
        .where((word) => word.trim().isNotEmpty)
        .length;
    if (words == 0) return Duration.zero;
    final wordsPerMinute = (155 * (_speechRate / 0.5)).clamp(90, 280);
    return Duration(seconds: ((words / wordsPerMinute) * 60).round());
  }

  static String _formatDuration(Duration duration) {
    final minutes = duration.inMinutes.remainder(60).toString();
    final seconds = duration.inSeconds.remainder(60).toString().padLeft(2, '0');
    final hours = duration.inHours;
    return hours > 0 ? '$hours:$minutes:$seconds' : '$minutes:$seconds';
  }

  @override
  void initState() {
    super.initState();
    _currentChapterIndex = widget.initialChapterIndex;
    _recordReadingStreak(scrollIndex: widget.initialIndex);
    _initBook();
    _loadUserHighlights();
    _initTts();
    _itemPositionsListener.itemPositions.addListener(_onScrollUpdate);
  }

  @override
  void dispose() {
    _itemPositionsListener.itemPositions.removeListener(_onScrollUpdate);
    flutterTts.stop();
    _playingNotifier.dispose();
    _progressNotifier.dispose();
    unawaited(
      AppResumeStateService.clearResourceIfMatches(
        type: 'egw',
        idKey: 'bookId',
        idValue: widget.bookMeta.id,
        session: _resumeSession,
      ).catchError((_) {}),
    );
    super.dispose();
  }

  Future<void> _initBook() async {
    setState(() => _isLoading = true);
    if (widget.bookMeta.filePath.isNotEmpty) {
      await _loadLocalBookData();
    } else {
      await _initApiBook();
    }
  }

  Future<void> _loadLocalBookData() async {
    try {
      final String response = await rootBundle.loadString(
        widget.bookMeta.filePath,
      );
      final Map<String, dynamic> data = json.decode(response);
      final List<dynamic> chapterList = data['chapters'];

      List<Chapter> tempChapters = [];
      for (int i = 0; i < chapterList.length; i++) {
        final c = chapterList[i];
        tempChapters.add(
          Chapter(
            number: c['chapter_number'] ?? i + 1,
            title: c['title'],
            content: c['content'],
          ),
        );
      }
      _localChapters = tempChapters;
      final hasInitialSearchQuery =
          widget.searchQuery?.trim().isNotEmpty ?? false;

      if (widget.initialChapterIndex == 0 &&
          widget.initialIndex == 0 &&
          !hasInitialSearchQuery) {
        final prefs = await SharedPreferences.getInstance();
        _currentChapterIndex =
            prefs.getInt('last_read_chapter_${widget.bookMeta.id}') ?? 0;
      }

      await _loadChapterIntoView(
        _currentChapterIndex,
        resetScroll: widget.initialIndex == 0 || hasInitialSearchQuery,
      );

      if (widget.initialIndex > 0 && !hasInitialSearchQuery) {
        WidgetsBinding.instance.addPostFrameCallback(
          (_) => _scrollToIndex(widget.initialIndex),
        );
      }
    } catch (e) {
      debugPrint("Local Load Error: $e");
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _initApiBook() async {
    try {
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
          debugPrint("⚠️ TOC network fetch failed. Using offline fallback. $e");
        }
      }

      if (toc.isEmpty) {
        toc = _buildOfflineTocFromChapterCache(cacheBox);
      }

      if (mounted) {
        final requestedChapterId = widget.initialChapterId;
        if (requestedChapterId != null && requestedChapterId > 0) {
          final requestedIndex = _findApiTocIndexByChapterId(
            toc,
            requestedChapterId,
          );
          if (requestedIndex >= 0) {
            _currentChapterIndex = requestedIndex;
          }
        }

        setState(() {
          _apiToc = toc;
        });
      }
      final hasInitialSearchQuery =
          widget.searchQuery?.trim().isNotEmpty ?? false;
      await _loadChapterIntoView(
        _currentChapterIndex,
        resetScroll: widget.initialIndex == 0 || hasInitialSearchQuery,
      );

      if (widget.initialIndex > 0 && !hasInitialSearchQuery) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _scrollToIndex(widget.initialIndex);
        });
      }
    } catch (e) {
      debugPrint("API Init Error: $e");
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

      rows.add({'id': chapterId.toString(), 'title': title});
    }

    rows.sort((a, b) {
      final int left = int.tryParse((a['id'] ?? '').toString()) ?? 0;
      final int right = int.tryParse((b['id'] ?? '').toString()) ?? 0;
      return left.compareTo(right);
    });
    return rows;
  }

  int _extractApiChapterNumberFromTocRow(
    Map<String, dynamic> row,
    int fallback,
  ) {
    int apiChapterNum = fallback;
    if (row['id'] != null) {
      apiChapterNum = int.tryParse(row['id'].toString()) ?? apiChapterNum;
    } else if (row['para_id'] != null) {
      final pId = row['para_id'].toString();
      if (pId.contains('.')) {
        apiChapterNum = int.tryParse(pId.split('.').last) ?? apiChapterNum;
      } else {
        apiChapterNum = int.tryParse(pId) ?? apiChapterNum;
      }
    } else if (row['chapter_id'] != null) {
      apiChapterNum =
          int.tryParse(row['chapter_id'].toString()) ?? apiChapterNum;
    } else if (row['chapter'] != null) {
      apiChapterNum = int.tryParse(row['chapter'].toString()) ?? apiChapterNum;
    } else if (row['number'] != null) {
      apiChapterNum = int.tryParse(row['number'].toString()) ?? apiChapterNum;
    } else if (row['puborder'] != null) {
      apiChapterNum = int.tryParse(row['puborder'].toString()) ?? apiChapterNum;
    }
    return apiChapterNum;
  }

  int _findApiTocIndexByChapterId(List<dynamic> toc, int chapterId) {
    var bestIndex = -1;
    var bestChapterId = 0;
    for (var i = 0; i < toc.length; i++) {
      final row = toc[i];
      if (row is! Map) continue;
      final resolved = _extractApiChapterNumberFromTocRow(
        Map<String, dynamic>.from(row),
        i + 1,
      );
      if (resolved == chapterId) return i;
      if (resolved > 0 && resolved <= chapterId && resolved > bestChapterId) {
        bestChapterId = resolved;
        bestIndex = i;
      }
    }
    return bestIndex;
  }

  Future<String> _fetchApiChapterContentWithRetry(
    String bookId,
    int chapterNum,
  ) async {
    Object? lastError;
    for (int attempt = 0; attempt < 3; attempt++) {
      try {
        return await _apiService
            .fetchChapterContent(bookId, chapterNum)
            .timeout(const Duration(seconds: 20));
      } catch (e) {
        lastError = e;
        if (attempt < 2) {
          await Future.delayed(Duration(milliseconds: 500 * (attempt + 1)));
        }
      }
    }
    throw Exception("Failed to load chapter: $lastError");
  }

  // ✅ FIXED: Prioritize Database ID over Sequence Number
  Future<void> _loadChapterIntoView(
    int chapterIndex, {
    bool resetScroll = true,
  }) async {
    await _stop();
    setState(() => _isLoading = true);

    Chapter? chapter;

    // A. LOCAL SOURCE
    if (widget.bookMeta.filePath.isNotEmpty) {
      if (chapterIndex >= 0 && chapterIndex < _localChapters.length) {
        chapter = _localChapters[chapterIndex];
      }
    }
    // B. API SOURCE
    else {
      if (_apiChapterCache.containsKey(chapterIndex)) {
        chapter = _apiChapterCache[chapterIndex];
      } else {
        try {
          // Default fallback (visual index)
          int apiChapterNum = chapterIndex + 1;
          String title = "Chapter $apiChapterNum";

          if (_apiToc.isNotEmpty &&
              chapterIndex < _apiToc.length &&
              _apiToc[chapterIndex] is Map) {
            final row = Map<String, dynamic>.from(_apiToc[chapterIndex]);
            title = row['title'] ?? title;

            debugPrint("👉 TOC ROW: $row");
            apiChapterNum = _extractApiChapterNumberFromTocRow(
              row,
              apiChapterNum,
            );
          }

          final Box cacheBox = await Hive.openBox('devotionals_cache');
          final String cacheKey =
              'egw_${widget.bookMeta.id}_chap_$apiChapterNum';
          final dynamic cachedChapter = cacheBox.get(cacheKey);

          String resolvedTitle = title;
          String? content;

          if (cachedChapter is Map) {
            final map = Map<String, dynamic>.from(cachedChapter);
            final cachedContent = (map['content'] ?? '').toString().trim();
            final cachedTitle = (map['title'] ?? '').toString().trim();

            if (cachedTitle.isNotEmpty) {
              resolvedTitle = cachedTitle;
            }
            if (cachedContent.isNotEmpty) {
              content = cachedContent;
              debugPrint("📦 Loaded EGW chapter from offline cache: $cacheKey");
            }
          }

          if (content == null) {
            debugPrint("🚀 FETCHING API CHAPTER ID: $apiChapterNum");
            content = await _fetchApiChapterContentWithRetry(
              widget.bookMeta.id,
              apiChapterNum,
            );
            await cacheBox.put(cacheKey, {
              'title': resolvedTitle,
              'content': content,
            });
          }

          chapter = Chapter(
            number: apiChapterNum,
            title: resolvedTitle,
            content: content,
          );
          _apiChapterCache[chapterIndex] = chapter;
        } catch (e) {
          debugPrint("Chapter Fetch Error: $e");
        }
      }
    }

    if (chapter == null) {
      if (mounted) setState(() => _isLoading = false);
      return;
    }

    // C. PROCESS CONTENT
    await Future.delayed(const Duration(milliseconds: 50));
    List<BookItem> tempItems = [];

    tempItems.add(
      BookItem(
        type: ItemType.header,
        text: chapter.title.replaceAll(RegExp(r'<[^>]*>'), ''),
        chapterIndex: chapterIndex,
      ),
    );

    // ✅ FIXED: Robust HTML Cleaner
    var parsed = _parseHtmlContent(chapter.content);
    String fullCleanText = parsed['text'];
    List<RangeStyle> fullBoldRanges = parsed['boldRanges'];

    // Remove duplicated chapter title from body if it appears near the top.
    final String normalizedTitle = _normalizeHeading(chapter.title);
    List<String> bodyParas = fullCleanText
        .split('\n\n')
        .where((p) => p.trim().isNotEmpty)
        .toList();
    if (bodyParas.isNotEmpty && normalizedTitle.isNotEmpty) {
      final int scanLimit = bodyParas.length < 6 ? bodyParas.length : 6;
      for (int i = scanLimit - 1; i >= 0; i--) {
        final String paraNorm = _normalizeHeading(bodyParas[i]);
        final bool isDuplicate =
            paraNorm == normalizedTitle ||
            paraNorm.contains(normalizedTitle) ||
            normalizedTitle.contains(paraNorm);
        if (isDuplicate) {
          bodyParas.removeAt(i);
        }
      }
      fullCleanText = bodyParas.join('\n\n');
      // Bold offsets no longer align after paragraph removal.
      fullBoldRanges = [];
    }

    List<String> hardParagraphs = fullCleanText.split('\n\n');
    int currentGlobalOffset = 0;

    void addChunkSmart(String chunkText) {
      final String chunk = chunkText.trim();
      if (chunk.isEmpty) return;

      // If a chunk starts with a heading-like line, emit it separately and bold it.
      final List<String> lines = chunk
          .split('\n')
          .map((l) => l.trim())
          .where((l) => l.isNotEmpty)
          .toList();

      if (lines.length > 1 && _looksLikeTopicHeading(lines.first)) {
        _addContentItem(tempItems, lines.first, chapterIndex);
        final String rest = lines.sublist(1).join(' ').trim();
        if (rest.isNotEmpty) {
          addChunkSmart(rest);
        }
        return;
      }

      // Paragraph-start heading fragments ending with dash:
      // Handles "Heading- text" and "Heading—Text".
      final Match? leadingDashedHeading = RegExp(
        r"^([A-Z][A-Za-z0-9 ,;:'()]{2,90}[—-])(?=\s*[A-Z])",
      ).firstMatch(chunk);
      if (leadingDashedHeading != null) {
        final String heading = leadingDashedHeading.group(1)!.trim();
        final String plainHeading = heading
            .replaceAll(RegExp(r'[—-]\s*$'), '')
            .trim();
        final int headingWords = plainHeading.isEmpty
            ? 0
            : plainHeading.split(RegExp(r'\s+')).length;
        if (headingWords >= 2 && headingWords <= 12) {
          final bool isStructuredHead = RegExp(
            r'^\s*(section|chapter|part|book)\s+(?:\d+|[ivxlcdm]+)\b',
            caseSensitive: false,
          ).hasMatch(plainHeading);

          if (isStructuredHead) {
            final String remainder = chunk
                .substring(leadingDashedHeading.end)
                .trimLeft();
            final Match? nextHead = RegExp(
              r"^([A-Z][A-Za-z0-9 ,;:'()]{1,80})",
            ).firstMatch(remainder);
            if (nextHead != null) {
              final String combined = "$heading${nextHead.group(1)!.trim()}";
              _addContentItem(tempItems, combined, chapterIndex);
              final String rest = remainder.substring(nextHead.end).trimLeft();
              if (rest.isNotEmpty) {
                addChunkSmart(rest);
              }
              return;
            }
          }

          _addContentItem(tempItems, heading, chapterIndex);
          final String rest = chunk
              .substring(leadingDashedHeading.end)
              .trimLeft();
          if (rest.isNotEmpty) {
            addChunkSmart(rest);
          }
          return;
        }
      }

      RegExp sentenceSplit = RegExp(r'(?<=[.?!])\s+');
      List<String> sentences = chunk.split(sentenceSplit);

      if (sentences.length <= 8) {
        _addContentItem(tempItems, chunk, chapterIndex);
      } else {
        StringBuffer buffer = StringBuffer();
        int sentenceCount = 0;
        for (String s in sentences) {
          buffer.write(s.trim());
          buffer.write(" ");
          sentenceCount++;
          if (sentenceCount >= 8 || buffer.length > 800) {
            _addContentItem(tempItems, buffer.toString().trim(), chapterIndex);
            buffer.clear();
            sentenceCount = 0;
          }
        }
        if (buffer.isNotEmpty) {
          _addContentItem(tempItems, buffer.toString().trim(), chapterIndex);
        }
      }
    }

    for (String paragraph in hardParagraphs) {
      if (paragraph.trim().isEmpty) {
        currentGlobalOffset += paragraph.length + 2;
        continue;
      }

      int paraStart = currentGlobalOffset;
      int paraEnd = paraStart + paragraph.length;
      List<int> splitPoints = [];
      for (var r in fullBoldRanges) {
        if (r.start > paraStart && r.start < paraEnd) {
          splitPoints.add(r.start - paraStart);
        }
      }
      splitPoints.sort();

      List<String> boldSplitChunks = [];
      int previousSplit = 0;
      for (int point in splitPoints) {
        boldSplitChunks.add(paragraph.substring(previousSplit, point).trim());
        previousSplit = point;
      }
      boldSplitChunks.add(paragraph.substring(previousSplit).trim());

      for (String chunk in boldSplitChunks) {
        addChunkSmart(chunk);
      }
      currentGlobalOffset += paragraph.length + 2;
    }

    tempItems.add(
      BookItem(type: ItemType.navigation, text: "", chapterIndex: chapterIndex),
    );

    final searchHitState = _buildSearchHitState(tempItems);

    if (mounted) {
      setState(() {
        _currentViewItems = tempItems;
        _currentChapterIndex = chapterIndex;
        _isLoading = false;
        _chapterProgress = 0.0;
        _searchPhraseMatchInCurrentView = searchHitState.hasPhraseMatch;
        _searchHits = searchHitState.hits;
        _activeSearchHitIndex = _searchHits.isEmpty
            ? 0
            : _activeSearchHitIndex.clamp(0, _searchHits.length - 1).toInt();
      });

      if (resetScroll) {
        if (_itemScrollController.isAttached) {
          _itemScrollController.jumpTo(index: 0);
        }
      } else {
        final prefs = await SharedPreferences.getInstance();
        int savedScroll =
            prefs.getInt('last_read_scroll_${widget.bookMeta.id}') ?? 0;
        if (_itemScrollController.isAttached) {
          _itemScrollController.jumpTo(index: savedScroll);
        }
      }

      _tryJumpToInitialSearchResult(chapterIndex);
      _saveEgwResumeResource();
    }
  }

  void _saveEgwResumeResource() {
    unawaited(
      AppResumeStateService.saveResource(
        AppResumeResource(
          type: 'egw',
          tabIndex: 2,
          payload: {
            'bookId': widget.bookMeta.id,
            'title': widget.bookMeta.title,
            'author': widget.bookMeta.author,
            'coverImage': widget.bookMeta.coverImage,
            'filePath': widget.bookMeta.filePath,
            'tags': widget.bookMeta.tags,
            'chapterIndex': _currentChapterIndex,
          },
          savedAt: DateTime.now(),
        ),
        session: _resumeSession,
      ).catchError((_) {}),
    );
  }

  _SearchHitState _buildSearchHitState(List<BookItem> items) {
    final query = widget.searchQuery?.trim() ?? '';
    if (query.isEmpty) {
      return const _SearchHitState(hasPhraseMatch: false, hits: <_SearchHit>[]);
    }

    final hasPhraseMatch = items.any(
      (item) =>
          item.type != ItemType.navigation &&
          SearchHighlightHelper.hasPhraseMatch(item.text, query),
    );

    final hits = <_SearchHit>[];
    for (int i = 0; i < items.length; i++) {
      final item = items[i];
      if (item.type == ItemType.navigation) continue;
      final ranges = SearchHighlightHelper.ranges(
        item.text,
        query,
        allowKeywordFallback: !hasPhraseMatch,
      );
      for (final _ in ranges) {
        hits.add(_SearchHit(itemIndex: i));
      }
    }

    return _SearchHitState(hasPhraseMatch: hasPhraseMatch, hits: hits);
  }

  int _findItemIndexForQuery(String query) {
    if (_searchHits.isNotEmpty) return _searchHits.first.itemIndex;

    for (int i = 0; i < _currentViewItems.length; i++) {
      final item = _currentViewItems[i];
      if (item.type == ItemType.navigation) continue;
      final ranges = SearchHighlightHelper.ranges(
        item.text,
        query,
        allowKeywordFallback: !_searchPhraseMatchInCurrentView,
      );
      if (ranges.isNotEmpty) {
        return i;
      }
    }
    return -1;
  }

  void _tryJumpToInitialSearchResult(int chapterIndex) {
    if (_didInitialSearchJump) return;
    final query = widget.searchQuery?.trim() ?? '';
    if (query.isEmpty) return;
    if (widget.initialChapterId == null &&
        chapterIndex != widget.initialChapterIndex) {
      return;
    }

    int targetIndex = _findItemIndexForQuery(query);
    if (targetIndex < 0) {
      targetIndex = widget.initialIndex;
    }
    if (targetIndex < 0 || targetIndex >= _currentViewItems.length) {
      targetIndex = 0;
    }

    _didInitialSearchJump = true;
    if (_searchHits.isNotEmpty) {
      _activeSearchHitIndex = 0;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _scrollToIndex(targetIndex);
    });
  }

  void _addContentItem(List<BookItem> items, String text, int chapterIndex) {
    if (text.isEmpty) return;
    final List<RangeStyle> ranges = [];
    if (_looksLikeTopicHeading(text)) {
      ranges.add(RangeStyle(start: 0, end: text.length, isBold: true));
    }
    items.add(
      BookItem(
        type: ItemType.content,
        text: text,
        chapterIndex: chapterIndex,
        boldRanges: ranges,
      ),
    );
  }

  String _normalizeHeading(String input) {
    return input
        .toLowerCase()
        .replaceAll(RegExp(r'<[^>]*>'), '')
        .replaceAll(RegExp(r'[\s\u00A0]+'), ' ')
        .replaceAll(RegExp(r"[^a-z0-9 ]"), '')
        .trim();
  }

  bool _looksLikeTopicHeading(String text) {
    final line = text.trim();
    if (line.isEmpty) return false;
    // Treat short trailing-dash lines as headings, e.g. "The Sweetest Type of Heaven-"
    if (RegExp(r'^.{3,90}[—-]\s*$').hasMatch(line)) {
      final words = line
          .replaceAll(RegExp(r'[—-]\s*$'), '')
          .trim()
          .split(RegExp(r'\s+'));
      if (words.length >= 2 && words.length <= 12) {
        return true;
      }
    }
    if (RegExp(
      r'^\s*(chapter|section|part|book)\s+(?:\d+|[ivxlcdm]+)\b',
      caseSensitive: false,
    ).hasMatch(line)) {
      return true;
    }
    if (line.length > 120) return false;
    if (line.contains('\n')) return false;
    if (RegExp(r'[.!?]$').hasMatch(line)) return false;
    final words = line.split(RegExp(r'\s+'));
    if (words.length < 2 || words.length > 10) return false;
    return RegExp(r"^[A-Z0-9][A-Za-z0-9,;:\-' ]+$").hasMatch(line);
  }

  // ✅ FIXED: Robust HTML Cleaner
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

    processed = processed.replaceAll(
      RegExp(r'<b>', caseSensitive: false),
      '[[[BOLD]]]',
    );
    processed = processed.replaceAll(
      RegExp(r'<\/b>', caseSensitive: false),
      '[[[END_BOLD]]]',
    );

    processed = processed.replaceAll(RegExp(r'<[^>]*>'), '');

    processed = processed
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&amp;', '&')
        .replaceAll('&quot;', '"')
        .replaceAll('&#8217;', "'")
        .replaceAll('&#8220;', '"')
        .replaceAll('&#8221;', '"')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>');

    processed = processed.replaceAll('[[[BOLD]]]', '<b>');
    processed = processed.replaceAll('[[[END_BOLD]]]', '</b>');

    List<RangeStyle> boldRanges = [];
    StringBuffer cleanBuffer = StringBuffer();
    RegExp boldExp = RegExp(r'<b>(.*?)</b>', dotAll: true);
    String remaining = processed;

    while (remaining.isNotEmpty) {
      Match? match = boldExp.firstMatch(remaining);
      if (match != null) {
        cleanBuffer.write(remaining.substring(0, match.start));
        String boldContent = match.group(1) ?? "";
        int start = cleanBuffer.length;
        cleanBuffer.write(boldContent);
        int end = cleanBuffer.length;
        boldRanges.add(RangeStyle(start: start, end: end, isBold: true));
        remaining = remaining.substring(match.end);
      } else {
        cleanBuffer.write(remaining);
        break;
      }
    }

    String cleanText = cleanBuffer.toString().trim();
    return {'text': cleanText, 'boldRanges': boldRanges};
  }

  void _navigateToChapter(int index) {
    bool canNavigate = false;
    if (widget.bookMeta.filePath.isNotEmpty) {
      if (index >= 0 && index < _localChapters.length) canNavigate = true;
    } else {
      if (index >= 0 && (_apiToc.isEmpty || index < _apiToc.length)) {
        canNavigate = true;
      }
    }

    if (canNavigate) {
      _loadChapterIntoView(index);
    }
  }

  void _scrollToIndex(int index) {
    if (_itemScrollController.isAttached) {
      _itemScrollController.jumpTo(index: index);
    } else {
      Timer.periodic(const Duration(milliseconds: 50), (timer) {
        if (!mounted) {
          timer.cancel();
          return;
        }
        if (_itemScrollController.isAttached) {
          _itemScrollController.jumpTo(index: index);
          timer.cancel();
        } else if (timer.tick > 20) {
          timer.cancel();
        }
      });
    }
  }

  void _scrollToSearchHit(int hitIndex) {
    if (_searchHits.isEmpty) return;
    final resolvedIndex = hitIndex.clamp(0, _searchHits.length - 1).toInt();
    setState(() => _activeSearchHitIndex = resolvedIndex);
    final itemIndex = _searchHits[resolvedIndex].itemIndex;

    if (_itemScrollController.isAttached) {
      _itemScrollController.scrollTo(
        index: itemIndex,
        duration: const Duration(milliseconds: 360),
        curve: Curves.easeInOut,
        alignment: 0.18,
      );
      return;
    }

    _scrollToIndex(itemIndex);
  }

  void _goToNextSearchHit() {
    if (_searchHits.isEmpty) return;
    final next = (_activeSearchHitIndex + 1) % _searchHits.length;
    _scrollToSearchHit(next);
  }

  void _goToPreviousSearchHit() {
    if (_searchHits.isEmpty) return;
    final previous =
        (_activeSearchHitIndex - 1 + _searchHits.length) % _searchHits.length;
    _scrollToSearchHit(previous);
  }

  // --- TTS LOGIC ---
  Future<void> _initTts() async {
    await TtsVoiceService.configureBestVoice(flutterTts, languageCode: "en-US");
    await flutterTts.setPitch(1.0);
    await flutterTts.setSpeechRate(_speechRate);
    await flutterTts.awaitSpeakCompletion(true);

    if (Platform.isIOS) {
      await flutterTts.setIosAudioCategory(
        IosTextToSpeechAudioCategory.playback,
        [
          IosTextToSpeechAudioCategoryOptions.defaultToSpeaker,
          IosTextToSpeechAudioCategoryOptions.allowBluetooth,
          IosTextToSpeechAudioCategoryOptions.mixWithOthers,
        ],
        IosTextToSpeechAudioMode.defaultMode,
      );
    }

    flutterTts.setStartHandler(() {
      if (mounted) {
        setState(() {
          _isSpeaking = true;
          _isPaused = false;
        });
        _playingNotifier.value = true;
      }
    });

    flutterTts.setCompletionHandler(() {
      if (mounted) _onChunkComplete();
    });

    flutterTts.setErrorHandler((msg) {
      debugPrint("TTS Error: $msg");
      if (mounted) {
        setState(() {
          _isSpeaking = false;
          _isPaused = false;
        });
        _playingNotifier.value = false;
      }
    });

    flutterTts.setProgressHandler((
      String text,
      int start,
      int end,
      String word,
    ) {
      if (mounted) {
        setState(() => _currentChunkProgress = start);
        _progressNotifier.value = _currentTtsProgress();
      }
    });
  }

  void _prepareAudioPanel() {
    if (_showAudioPlayer) {
      setState(() => _showAudioPlayer = false);
      _stop();
      return;
    }

    // Get content based on source
    String title = "";
    String content = "";

    if (widget.bookMeta.filePath.isNotEmpty) {
      if (_currentChapterIndex < _localChapters.length) {
        title = _localChapters[_currentChapterIndex].title;
        content = _localChapters[_currentChapterIndex].content;
      }
    } else {
      if (_apiChapterCache.containsKey(_currentChapterIndex)) {
        title = _apiChapterCache[_currentChapterIndex]!.title;
        content = _apiChapterCache[_currentChapterIndex]!.content;
      }
    }

    if (content.isEmpty) return;

    String cleanContent = _cleanHtmlForTts(content);
    String fullText = "$title. $cleanContent";

    List<String> chunks = [];
    RegExp splitRegex = RegExp(r'(?<=[.?!])\s+');
    List<String> sentences = fullText.split(splitRegex);
    StringBuffer buffer = StringBuffer();

    for (String sentence in sentences) {
      if (buffer.length + sentence.length > 3000) {
        chunks.add(buffer.toString());
        buffer.clear();
      }
      buffer.write(sentence);
      buffer.write(" ");
    }
    if (buffer.isNotEmpty) chunks.add(buffer.toString());

    setState(() {
      _audioQueue = chunks;
      _currentQueueIndex = 0;
      _totalTextLength = fullText.isNotEmpty ? fullText.length : 1;
      _playedTextLength = 0;
      _currentChunkProgress = 0;
      _showAudioPlayer = true;
      _isSpeaking = false;
      _isPaused = false;
    });

    _playingNotifier.value = false;
    _progressNotifier.value = 0.0;
  }

  String _cleanHtmlForTts(String htmlContent) {
    String temp = htmlContent
        .replaceAll(RegExp(r'<br\s*/?>'), '. ')
        .replaceAll(RegExp(r'<\/p>'), '. ');
    temp = temp.replaceAll(RegExp(r'<[^>]*>'), '');
    temp = temp
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&amp;', ' and ')
        .replaceAll('&quot;', '"')
        .replaceAll('&#8217;', "'")
        .replaceAll('&#8220;', '"')
        .replaceAll('&#8221;', '"');
    return temp.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  void _onChunkComplete() {
    if (_currentQueueIndex < _audioQueue.length) {
      _playedTextLength += _audioQueue[_currentQueueIndex].length;
    }
    if (_currentQueueIndex < _audioQueue.length - 1) {
      _currentQueueIndex++;
      _playCurrentChunk();
    } else {
      setState(() {
        _isSpeaking = false;
        _isPaused = false;
        _currentQueueIndex = 0;
        _playedTextLength = 0;
        _currentChunkProgress = 0;
      });
      _playingNotifier.value = false;
      _progressNotifier.value = 0.0;
    }
  }

  Future<void> _playCurrentChunk() async {
    if (_currentQueueIndex < _audioQueue.length) {
      await flutterTts.speak(_audioQueue[_currentQueueIndex]);
    }
  }

  Future<void> _togglePlay() async {
    if (_audioQueue.isEmpty) return;
    if (_isSpeaking && !_isPaused) {
      await _pause();
    } else {
      if (mounted) {
        setState(() {
          _isSpeaking = true;
          _isPaused = false;
        });
        _playingNotifier.value = true;
      }
      _playCurrentChunk();
    }
  }

  Future<void> _stop() async {
    await flutterTts.stop();
    if (mounted) {
      setState(() {
        _isSpeaking = false;
        _isPaused = false;
        _showAudioPlayer = false;
        _currentQueueIndex = 0;
        _playedTextLength = 0;
        _currentChunkProgress = 0;
      });
      _playingNotifier.value = false;
      _progressNotifier.value = 0.0;
    }
  }

  Future<void> _pause() async {
    await flutterTts.pause();
    if (mounted) {
      setState(() {
        _isSpeaking = false;
        _isPaused = true;
      });
      _playingNotifier.value = false;
    }
  }

  void _changeSpeed(double newRate) {
    setState(() => _speechRate = newRate);
    flutterTts.setSpeechRate(newRate);
    if (_isSpeaking && !_isPaused) {
      flutterTts.stop();
      _playCurrentChunk();
    }
  }

  // --- SCROLL & HIGHLIGHTS ---
  void _onScrollUpdate() {
    final positions = _itemPositionsListener.itemPositions.value;
    if (positions.isEmpty || _currentViewItems.isEmpty) return;

    final firstVisible = positions
        .where((ItemPosition position) => position.itemTrailingEdge > 0)
        .reduce(
          (min, position) =>
              position.itemLeadingEdge < min.itemLeadingEdge ? position : min,
        );

    int currentIndex = firstVisible.index;
    int totalItems = _currentViewItems.length;
    double localProgress = totalItems > 0 ? currentIndex / totalItems : 0.0;

    if (localProgress != _chapterProgress) {
      setState(() => _chapterProgress = localProgress.clamp(0.0, 1.0));
    }
    _saveLastReadPosition(currentIndex);
  }

  Future<void> _saveLastReadPosition(int scrollIndex) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(
      'last_read_chapter_${widget.bookMeta.id}',
      _currentChapterIndex,
    );
    await prefs.setInt('last_read_scroll_${widget.bookMeta.id}', scrollIndex);
    await prefs.setInt(
      'last_read_at_${widget.bookMeta.id}',
      DateTime.now().millisecondsSinceEpoch,
    );
    _recordReadingStreak(scrollIndex: scrollIndex);
    ReadingActivityBus.notifyChanged();
  }

  void _recordReadingStreak({int scrollIndex = 0}) {
    ReadingStreakService.recordReadInBackground(
      source: 'egw',
      resourceId: widget.bookMeta.id,
      title: widget.bookMeta.title,
      subtitle: widget.bookMeta.author,
      coverImage: widget.bookMeta.coverImage,
      payload: {
        'bookId': widget.bookMeta.id,
        'title': widget.bookMeta.title,
        'author': widget.bookMeta.author,
        'coverImage': widget.bookMeta.coverImage,
        'filePath': widget.bookMeta.filePath,
        'tags': widget.bookMeta.tags,
        'chapterIndex': _currentChapterIndex,
        'scrollIndex': scrollIndex,
      },
    );
  }

  Future<void> _loadUserHighlights() async {
    final String? jsonString = await HighlightSyncService.loadJson(
      resourceType: 'egw',
      resourceId: widget.bookMeta.id,
      localKey: 'highlights_${widget.bookMeta.id}',
    );
    if (jsonString != null) {
      final List<dynamic> jsonList = json.decode(jsonString);
      if (mounted) {
        setState(() {
          _userHighlights = jsonList
              .map((j) => UserHighlight.fromJson(j))
              .toList();
        });
      }
    }
  }

  Future<void> _addUserHighlight(
    int itemIndex,
    TextSelection selection,
    String colorHex,
  ) async {
    if (!selection.isValid || selection.isCollapsed) return;
    _userHighlights.removeWhere(
      (h) =>
          h.chapterIndex == _currentChapterIndex &&
          h.itemIndex == itemIndex &&
          h.startOffset < selection.end &&
          h.endOffset > selection.start,
    );

    final newHighlight = UserHighlight(
      chapterIndex: _currentChapterIndex,
      itemIndex: itemIndex,
      startOffset: selection.start,
      endOffset: selection.end,
      colorHex: colorHex,
      previewText: _currentViewItems[itemIndex].text
          .substring(selection.start, selection.end)
          .trim(),
    );

    setState(() {
      _userHighlights.add(newHighlight);
      _currentSelection = null;
    });

    final String jsonString = json.encode(
      _userHighlights.map((h) => h.toJson()).toList(),
    );
    await HighlightSyncService.saveJson(
      resourceType: 'egw',
      resourceId: widget.bookMeta.id,
      jsonString: jsonString,
      localKey: 'highlights_${widget.bookMeta.id}',
    );
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text("Highlight saved!"),
          duration: Duration(milliseconds: 800),
        ),
      );
    }
  }

  String _highlightPreview(UserHighlight highlight) {
    final preview = highlight.previewText
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (preview.isNotEmpty) {
      return preview.split('\n').first.trim();
    }
    return "Item ${highlight.itemIndex + 1}";
  }

  Future<void> _clearHighlightsForItem(int itemIndex) async {
    setState(
      () => _userHighlights.removeWhere(
        (h) =>
            h.itemIndex == itemIndex && h.chapterIndex == _currentChapterIndex,
      ),
    );
    final String jsonString = json.encode(
      _userHighlights.map((h) => h.toJson()).toList(),
    );
    await HighlightSyncService.saveJson(
      resourceType: 'egw',
      resourceId: widget.bookMeta.id,
      jsonString: jsonString,
      localKey: 'highlights_${widget.bookMeta.id}',
    );
  }

  Future<void> _removeHighlight(UserHighlight highlight) async {
    setState(() {
      _userHighlights.removeWhere(
        (h) =>
            h.chapterIndex == highlight.chapterIndex &&
            h.itemIndex == highlight.itemIndex &&
            h.startOffset == highlight.startOffset &&
            h.endOffset == highlight.endOffset,
      );
    });
    await _saveHighlightsToPrefs();
  }

  Future<void> _saveHighlightsToPrefs() async {
    final String jsonString = json.encode(
      _userHighlights.map((h) => h.toJson()).toList(),
    );
    await HighlightSyncService.saveJson(
      resourceType: 'egw',
      resourceId: widget.bookMeta.id,
      jsonString: jsonString,
      localKey: 'highlights_${widget.bookMeta.id}',
    );
  }

  Future<void> _openHighlight(UserHighlight highlight) async {
    if (highlight.chapterIndex != _currentChapterIndex) {
      await _loadChapterIntoView(highlight.chapterIndex, resetScroll: true);
    }

    if (!mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_itemScrollController.isAttached) {
        _itemScrollController.scrollTo(
          index: highlight.itemIndex,
          duration: const Duration(milliseconds: 450),
          curve: Curves.easeInOut,
          alignment: 0.18,
        );
      }
    });
  }

  void _showHighlightManager() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final myHighlights =
        _userHighlights
            .where((h) => h.chapterIndex == _currentChapterIndex)
            .toList()
          ..sort((a, b) => a.itemIndex.compareTo(b.itemIndex));

    showAppBottomSheet(
      context: context,
      builder: (context) {
        if (myHighlights.isEmpty) {
          return const SafeArea(
            child: SizedBox(
              height: 280,
              child: AppEmptyState(
                icon: Icons.highlight_outlined,
                title: "No Highlights Yet",
                subtitle:
                    "Highlight text in this chapter to see it here later.",
                compact: true,
              ),
            ),
          );
        }

        return SafeArea(
          child: SizedBox(
            height: MediaQuery.of(context).size.height * 0.58,
            child: Column(
              children: [
                const SizedBox(height: 12),
                Container(
                  width: 42,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.grey[500],
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
                const SizedBox(height: 12),
                const Text(
                  "Highlights in this chapter",
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                ),
                const Divider(height: 20),
                Expanded(
                  child: ListView.separated(
                    itemCount: myHighlights.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (context, index) {
                      final highlight = myHighlights[index];
                      return ListTile(
                        onTap: () {
                          Navigator.pop(context);
                          _openHighlight(highlight);
                        },
                        leading: Icon(
                          Icons.highlight,
                          color: isDark
                              ? Colors.amberAccent
                              : Colors.orange.shade700,
                        ),
                        title: Text(
                          _highlightPreview(highlight),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text("Chapter ${highlight.chapterIndex + 1}"),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              icon: const Icon(Icons.open_in_new),
                              tooltip: "Open highlight",
                              onPressed: () {
                                Navigator.pop(context);
                                _openHighlight(highlight);
                              },
                            ),
                            IconButton(
                              icon: const Icon(Icons.delete_outline),
                              tooltip: "Remove highlight",
                              onPressed: () async {
                                await _removeHighlight(highlight);
                                if (context.mounted) {
                                  Navigator.pop(context);
                                  _showHighlightManager();
                                }
                              },
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  child: SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: myHighlights.isEmpty
                          ? null
                          : () async {
                              setState(() {
                                _userHighlights.removeWhere(
                                  (h) => h.chapterIndex == _currentChapterIndex,
                                );
                              });
                              await _saveHighlightsToPrefs();
                              if (context.mounted) Navigator.pop(context);
                            },
                      icon: const Icon(Icons.delete_outline),
                      label: const Text("Clear Chapter Highlights"),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  // --- UI ---
  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final appColors = Theme.of(context).extension<AppColors>();

    // ✅ FIX: NON-NULLABLE COLOR FALLBACK
    final Color appBarColor = isDark
        ? (Colors.grey[900] ?? Colors.black)
        : appColors!.accent;
    final Color readerBg = isDark ? const Color(0xFF121212) : Colors.white;

    return Scaffold(
      backgroundColor: readerBg,
      appBar: AppBar(
        title: Text(widget.bookMeta.title),
        backgroundColor: appBarColor,
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            icon: const Icon(Icons.highlight_outlined),
            tooltip: "Highlights",
            onPressed: _showHighlightManager,
          ),
          if ((widget.searchQuery?.trim().isNotEmpty ?? false) &&
              _searchHits.isNotEmpty)
            _buildSearchMatchControls(),
          IconButton(
            icon: const Icon(Icons.headphones),
            tooltip: "Listen",
            onPressed: _prepareAudioPanel,
          ),
          IconButton(
            icon: const Icon(Icons.format_size),
            tooltip: "Text Size",
            onPressed: _showDisplaySettings,
          ),
          Builder(
            builder: (context) => IconButton(
              icon: const Icon(Icons.list),
              tooltip: "Chapters",
              onPressed: () => Scaffold.of(context).openEndDrawer(),
            ),
          ),
        ],
      ),
      endDrawer: _buildDrawer(appBarColor),
      bottomSheet: _showAudioPlayer ? _buildMiniPlayer(isDark) : null,
      body: _isLoading
          ? const AppSkeletonLoader(
              layout: SkeletonLayout.reader,
              itemCount: 10,
            )
          : Stack(
              children: [
                ScrollablePositionedList.builder(
                  padding: _showAudioPlayer
                      ? const EdgeInsets.only(bottom: 90)
                      : EdgeInsets.zero,
                  itemScrollController: _itemScrollController,
                  itemPositionsListener: _itemPositionsListener,
                  itemCount: _currentViewItems.length,
                  itemBuilder: (context, index) {
                    final item = _currentViewItems[index];
                    if (item.type == ItemType.navigation) {
                      return _buildNavigationFooter(context, isDark);
                    }
                    return _buildContentItem(context, index, item);
                  },
                ),
                Positioned(
                  right: 0,
                  top: 0,
                  bottom: 0,
                  child: Container(
                    width: 4,
                    color: Colors.transparent,
                    child: Align(
                      alignment: Alignment.topCenter,
                      child: FractionallySizedBox(
                        heightFactor: _chapterProgress == 0
                            ? 0.01
                            : _chapterProgress,
                        widthFactor: 1.0,
                        child: Container(
                          decoration: BoxDecoration(
                            color: Theme.of(
                              context,
                            ).colorScheme.primary.withOpacity(0.5),
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
    );
  }

  Widget _buildSearchMatchControls() {
    final label = "Match ${_activeSearchHitIndex + 1} of ${_searchHits.length}";
    return Padding(
      padding: const EdgeInsets.only(right: 2),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
          IconButton(
            icon: const Icon(Icons.keyboard_arrow_up),
            tooltip: "Previous match",
            visualDensity: VisualDensity.compact,
            constraints: const BoxConstraints.tightFor(width: 32, height: 40),
            padding: EdgeInsets.zero,
            onPressed: _goToPreviousSearchHit,
          ),
          IconButton(
            icon: const Icon(Icons.keyboard_arrow_down),
            tooltip: "Next match",
            visualDensity: VisualDensity.compact,
            constraints: const BoxConstraints.tightFor(width: 32, height: 40),
            padding: EdgeInsets.zero,
            onPressed: _goToNextSearchHit,
          ),
        ],
      ),
    );
  }

  Widget _buildDrawer(Color appBarColor) {
    final isLocal = widget.bookMeta.filePath.isNotEmpty;
    final int count = isLocal ? _localChapters.length : _apiToc.length;

    return Drawer(
      child: Column(
        children: [
          DrawerHeader(
            decoration: BoxDecoration(
              color: appBarColor,
              image: DecorationImage(
                image: widget.bookMeta.coverImage.startsWith('http')
                    ? NetworkImage(widget.bookMeta.coverImage)
                    : AssetImage(widget.bookMeta.coverImage) as ImageProvider,
                fit: BoxFit.cover,
                colorFilter: ColorFilter.mode(
                  Colors.black.withOpacity(0.6),
                  BlendMode.darken,
                ),
              ),
            ),
            child: Center(
              child: Text(
                widget.bookMeta.title,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ),
          Expanded(
            child: ListView.builder(
              itemCount: count,
              itemBuilder: (context, index) {
                String title = "";
                if (isLocal) {
                  title = _localChapters[index].title;
                } else {
                  title = _apiToc[index]['title'] ?? "Chapter ${index + 1}";
                }

                bool isActive = index == _currentChapterIndex;
                return Container(
                  color: isActive
                      ? Theme.of(context).colorScheme.primary.withOpacity(0.1)
                      : null,
                  child: ListTile(
                    leading: isActive
                        ? Icon(
                            Icons.bookmark,
                            color: Theme.of(context).colorScheme.primary,
                          )
                        : null,
                    title: Text(
                      title,
                      maxLines: 1,
                      style: TextStyle(
                        fontWeight: isActive
                            ? FontWeight.bold
                            : FontWeight.normal,
                        color: isActive
                            ? Theme.of(context).colorScheme.primary
                            : null,
                      ),
                    ),
                    onTap: () {
                      Navigator.pop(context);
                      if (!isActive) _navigateToChapter(index);
                    },
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildNavigationFooter(BuildContext context, bool isDark) {
    final appColors = Theme.of(context).extension<AppColors>();
    bool hasNext = false;
    if (widget.bookMeta.filePath.isNotEmpty) {
      hasNext = _currentChapterIndex < _localChapters.length - 1;
    } else {
      hasNext = _apiToc.isEmpty || _currentChapterIndex < _apiToc.length - 1;
    }

    return Padding(
      padding: const EdgeInsets.all(25.0),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          if (_currentChapterIndex > 0)
            OutlinedButton.icon(
              onPressed: () => _navigateToChapter(_currentChapterIndex - 1),
              icon: const Icon(Icons.arrow_back),
              label: const Text("Previous"),
            )
          else
            const SizedBox(width: 10),
          if (hasNext)
            ElevatedButton.icon(
              onPressed: () => _navigateToChapter(_currentChapterIndex + 1),
              icon: const Icon(Icons.arrow_forward),
              label: const Text("Next Chapter"),
              style: ElevatedButton.styleFrom(
                backgroundColor: isDark
                    ? Theme.of(context).colorScheme.primary
                    : appColors!.accent,
                foregroundColor: Colors.white,
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildContentItem(BuildContext context, int index, BookItem item) {
    final isHeader = item.type == ItemType.header;
    return Padding(
      padding: isHeader
          ? const EdgeInsets.fromLTRB(20, 40, 20, 20)
          : const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
      child: SelectableText.rich(
        TextSpan(
          children: _buildComplexText(context, index, item, widget.searchQuery),
        ),
        textAlign: isHeader ? TextAlign.center : TextAlign.justify,
        onSelectionChanged: (selection, cause) {
          _currentSelection = selection;
          _focusedItemIndex = index;
        },
        contextMenuBuilder: (context, editableTextState) =>
            AdaptiveTextSelectionToolbar(
              anchors: editableTextState.contextMenuAnchors,
              children: [
                TextSelectionToolbarTextButton(
                  padding: const EdgeInsets.all(12.0),
                  onPressed: () {
                    editableTextState.copySelection(
                      SelectionChangedCause.toolbar,
                    );
                    editableTextState.hideToolbar();
                  },
                  child: const Icon(Icons.copy, size: 20),
                ),
                _buildColorButton(
                  index,
                  "0xFF81C784",
                  Colors.green.shade300,
                  editableTextState,
                ),
                _buildColorButton(
                  index,
                  AppHighlightTheme.yellowStorageHex,
                  AppHighlightTheme.yellowSwatch,
                  editableTextState,
                ),
                _buildColorButton(
                  index,
                  "0xFFFFB74D",
                  Colors.orange.shade300,
                  editableTextState,
                ),
                _buildColorButton(
                  index,
                  "0xFFF06292",
                  Colors.pink.shade300,
                  editableTextState,
                ),
                _buildColorButton(
                  index,
                  AppHighlightTheme.blueStorageHex,
                  AppHighlightTheme.blueSwatch,
                  editableTextState,
                ),
                _buildColorButton(
                  index,
                  "0xFF9575CD",
                  Colors.deepPurple.shade300,
                  editableTextState,
                ),
                _buildColorButton(
                  index,
                  "0xFF4DB6AC",
                  Colors.teal.shade300,
                  editableTextState,
                ),
                TextSelectionToolbarTextButton(
                  padding: const EdgeInsets.all(12.0),
                  onPressed: () {
                    _clearHighlightsForItem(index);
                    editableTextState.hideToolbar();
                  },
                  child: const Icon(
                    Icons.format_clear,
                    size: 20,
                    color: Colors.red,
                  ),
                ),
              ],
            ),
      ),
    );
  }

  void _showBibleReferenceSheet(String reference, bool isDark) {
    final normalized = reference
        .replaceAll('\u00A0', ' ')
        .replaceAll('—', '-')
        .replaceAll('–', '-')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (normalized.isEmpty) return;

    final localeCode = Localizations.localeOf(
      context,
    ).languageCode.toLowerCase();
    final language = localeCode.startsWith('sw') ? 'sw' : 'en';
    final version = language == 'sw' ? 'SUV' : 'NKJV';

    final fallbackDay = reader.Day(
      id: 'egw',
      index: 'egw',
      title: widget.bookMeta.title,
      date: '',
      content: '',
      bible: const <reader.BibleVerse>[],
    );

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => BibleVerseSheet(
        reference: normalized,
        version: version,
        activeDay: fallbackDay,
        isDark: isDark,
        language: language,
      ),
    );
  }

  Widget _buildColorButton(
    int index,
    String hex,
    Color color,
    EditableTextState state,
  ) {
    return InkWell(
      onTap: () {
        if (_currentSelection != null && _focusedItemIndex == index) {
          _addUserHighlight(index, _currentSelection!, hex);
          state.hideToolbar();
        }
      },
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 6),
        width: 32,
        height: 32,
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
          border: Border.all(color: Colors.grey.shade400, width: 1),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.1),
              blurRadius: 2,
              offset: const Offset(0, 1),
            ),
          ],
        ),
      ),
    );
  }

  List<TextSpan> _buildComplexText(
    BuildContext context,
    int itemIndex,
    BookItem item,
    String? query,
  ) {
    final String text = item.text;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final appColors = Theme.of(context).extension<AppColors>();
    final isHeader = item.type == ItemType.header;
    final Color textColor = isHeader
        ? (isDark ? Colors.white : appColors!.accent)
        : (Theme.of(context).textTheme.bodyMedium?.color ?? Colors.black87);
    final Color citationColor = appColors!.accent;
    final TextStyle baseStyle = isHeader
        ? TextStyle(
            fontSize: _fontSize + 6,
            fontWeight: FontWeight.bold,
            fontFamily: 'Georgia',
            height: 1.3,
          )
        : TextStyle(fontSize: _fontSize, height: 1.8, fontFamily: 'Georgia');

    List<Map<String, dynamic>> charStyles = List.generate(
      text.length,
      (index) => {
        'isBold': false,
        'bgColor': null,
        'textColor': textColor,
        'isItalic': false,
        'tapRef': null,
        'tapType': null,
      },
    );
    for (var r in item.boldRanges) {
      for (int i = r.start; i < r.end && i < text.length; i++) {
        charStyles[i]['isBold'] = true;
      }
    }

    // Style in-text citations: EGW refs + Bible refs in app blue.
    final RegExp resourceCitationRegex =
        ResourceLinkResolver.resourceCitationRegex;
    final RegExp bibleRefRegex = RegExp(
      r'\b((?:[1-3]|I{1,3})?\s*(?:[A-Za-zÀ-ÿ]+\.?\s*){1,4}\d{1,3}(?:(?::\d{1,3}(?:\s*[–—-]\s*\d{1,3})?(?:\s*,\s*\d{1,3}(?:\s*[–—-]\s*\d{1,3})?)*)|(?:\s*[–—-]\s*\d{1,3})|(?:\s*,\s*\d{1,3}(?:\s*[–—-]\s*\d{1,3})?)+)?)',
      caseSensitive: false,
    );
    final RegExp quotedTextRegex = RegExp(r'[“"][^”"]{8,}[”"]');

    void markRange(
      Match m, {
      bool bold = false,
      bool italic = false,
      Color? color,
    }) {
      for (int i = m.start; i < m.end && i < text.length; i++) {
        if (bold) charStyles[i]['isBold'] = true;
        if (italic) charStyles[i]['isItalic'] = true;
        if (color != null) charStyles[i]['textColor'] = color;
      }
    }

    for (final m in resourceCitationRegex.allMatches(text)) {
      final citation = (m.group(0) ?? '').trim();
      for (int i = m.start; i < m.end && i < text.length; i++) {
        charStyles[i]['isBold'] = true;
        charStyles[i]['textColor'] = citationColor;
        charStyles[i]['tapRef'] = citation;
        charStyles[i]['tapType'] = 'egw';
      }
    }
    for (final m in bibleRefRegex.allMatches(text)) {
      final rawCandidate = (m.group(1) ?? '').trim();
      if (rawCandidate.isEmpty) continue;

      final validReference = _extractValidBibleReference(rawCandidate);
      if (validReference == null) continue;

      int markStart = m.start;
      int markEnd = m.end;
      final inner = RegExp(
        RegExp.escape(validReference),
        caseSensitive: false,
      ).firstMatch(rawCandidate);
      if (inner != null) {
        markStart = m.start + inner.start;
        markEnd = m.start + inner.end;
      }

      for (int i = markStart; i < markEnd && i < text.length; i++) {
        charStyles[i]['isBold'] = true;
        charStyles[i]['textColor'] = citationColor;
        charStyles[i]['tapRef'] = validReference;
        charStyles[i]['tapType'] = 'bible';
      }
    }
    // Bible quotations are commonly enclosed in quotes; italicize quoted text.
    for (final m in quotedTextRegex.allMatches(text)) {
      markRange(m, italic: true);
    }

    final myHighlights = _userHighlights.where(
      (h) => h.chapterIndex == _currentChapterIndex && h.itemIndex == itemIndex,
    );
    for (var h in myHighlights) {
      int safeStart = h.startOffset.clamp(0, text.length);
      int safeEnd = h.endOffset.clamp(0, text.length);
      final highlightStyle = AppHighlightTheme.savedTextHighlight(
        Color(int.parse(h.colorHex)),
        isDark ? Brightness.dark : Brightness.light,
      );
      for (int i = safeStart; i < safeEnd; i++) {
        charStyles[i]['bgColor'] = highlightStyle.background;
        charStyles[i]['textColor'] = highlightStyle.foreground;
      }
    }
    if (query != null && query.isNotEmpty) {
      final searchStyle = AppHighlightTheme.search(
        isDark ? Brightness.dark : Brightness.light,
      );
      final ranges = SearchHighlightHelper.ranges(
        text,
        query,
        allowKeywordFallback: !_searchPhraseMatchInCurrentView,
      );
      for (final range in ranges) {
        for (int i = range.start; i < range.end && i < text.length; i++) {
          charStyles[i]['bgColor'] = searchStyle.background;
          charStyles[i]['textColor'] = searchStyle.foreground;
        }
      }
    }

    List<TextSpan> spans = [];
    if (text.isEmpty) return spans;
    int currentStart = 0;
    var currentStyle = charStyles[0];

    for (int i = 1; i < text.length; i++) {
      var style = charStyles[i];
      if (style['isBold'] != currentStyle['isBold'] ||
          style['bgColor'] != currentStyle['bgColor'] ||
          style['textColor'] != currentStyle['textColor'] ||
          style['isItalic'] != currentStyle['isItalic'] ||
          style['tapRef'] != currentStyle['tapRef'] ||
          style['tapType'] != currentStyle['tapType']) {
        final String? tapRef = currentStyle['tapRef'] as String?;
        final String? tapType = currentStyle['tapType'] as String?;
        spans.add(
          TextSpan(
            text: text.substring(currentStart, i),
            style: baseStyle.copyWith(
              color: currentStyle['textColor'] as Color,
              fontWeight: (currentStyle['isBold'] as bool)
                  ? FontWeight.bold
                  : FontWeight.normal,
              fontStyle: (currentStyle['isItalic'] as bool)
                  ? FontStyle.italic
                  : FontStyle.normal,
              backgroundColor: currentStyle['bgColor'] as Color?,
            ),
            recognizer: tapRef == null
                ? null
                : (TapGestureRecognizer()
                    ..onTap = () =>
                        _openLinkedReference(tapType, tapRef, isDark)),
          ),
        );
        currentStart = i;
        currentStyle = style;
      }
    }
    final String? tailTapRef = currentStyle['tapRef'] as String?;
    final String? tailTapType = currentStyle['tapType'] as String?;
    spans.add(
      TextSpan(
        text: text.substring(currentStart),
        style: baseStyle.copyWith(
          color: currentStyle['textColor'] as Color,
          fontWeight: (currentStyle['isBold'] as bool)
              ? FontWeight.bold
              : FontWeight.normal,
          fontStyle: (currentStyle['isItalic'] as bool)
              ? FontStyle.italic
              : FontStyle.normal,
          backgroundColor: currentStyle['bgColor'] as Color?,
        ),
        recognizer: tailTapRef == null
            ? null
            : (TapGestureRecognizer()
                ..onTap = () =>
                    _openLinkedReference(tailTapType, tailTapRef, isDark)),
      ),
    );
    return spans;
  }

  Future<void> _openLinkedReference(
    String? type,
    String reference,
    bool isDark,
  ) async {
    if (type == 'egw') {
      final target = await ResourceLinkResolver.resolveEgwBook(reference);
      if (!mounted) return;
      if (target == null) {
        showModernSnack(
          context,
          'This EGW resource is not available in your library yet.',
          type: ModernFeedbackType.info,
        );
        return;
      }
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => EGWBookDetailScreen(bookMeta: target),
        ),
      ).then((_) {
        // The linked book has been closed; this book is visible again.
        if (mounted) _saveEgwResumeResource();
      });
      return;
    }

    _showBibleReferenceSheet(reference, isDark);
  }

  String _resolveBibleBookId(String rawName) {
    return BibleReferenceParser.resolveBookId(rawName);
  }

  String? _extractValidBibleReference(String rawCandidate) {
    final String candidate = rawCandidate
        .replaceAll('\u00A0', ' ')
        .replaceAll('—', '-')
        .replaceAll('–', '-')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (candidate.isEmpty) return null;

    return BibleReferenceParser.extractFirstValidReference(
      candidate,
      _resolveBibleBookId,
    );
  }

  void _showDisplaySettings() {
    showModalBottomSheet(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (BuildContext context, StateSetter setModalState) {
            return Container(
              padding: const EdgeInsets.all(20),
              height: 180,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    "Display Settings",
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 20),
                  Row(
                    children: [
                      const Icon(Icons.text_fields, size: 20),
                      const SizedBox(width: 15),
                      Expanded(
                        child: Slider(
                          value: _fontSize,
                          min: 12.0,
                          max: 30.0,
                          divisions: 9,
                          label: _fontSize.round().toString(),
                          onChanged: (val) {
                            setModalState(() => _fontSize = val);
                            setState(() => _fontSize = val);
                          },
                        ),
                      ),
                      const Icon(Icons.text_fields, size: 30),
                    ],
                  ),
                  const Center(
                    child: Text(
                      "Drag to adjust text size",
                      style: TextStyle(color: Colors.grey),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildMiniPlayer(bool isDark) {
    if (!_showAudioPlayer) return const SizedBox.shrink();

    // Determine title based on source
    String title = "";
    if (widget.bookMeta.filePath.isNotEmpty) {
      if (_currentChapterIndex < _localChapters.length) {
        title = _localChapters[_currentChapterIndex].title;
      }
    } else {
      if (_currentChapterIndex < _apiToc.length) {
        title = _apiToc[_currentChapterIndex]['title'] ?? "";
      }
    }

    final bgColor = isDark ? Colors.grey[900] : Colors.white;
    final textColor = isDark ? Colors.white : Colors.black87;
    final iconColor = isDark ? Colors.white : Theme.of(context).primaryColor;

    return ValueListenableBuilder<double>(
      valueListenable: _progressNotifier,
      builder: (context, progress, _) => GestureDetector(
        onTap: _showFullScreenPlayer,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 16),
          decoration: BoxDecoration(
            color: bgColor,
            border: Border(
              top: BorderSide(color: Colors.grey.withOpacity(0.3)),
            ),
            boxShadow: const [
              BoxShadow(
                color: Colors.black12,
                blurRadius: 4,
                offset: Offset(0, -2),
              ),
            ],
          ),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: widget.bookMeta.coverImage.startsWith('http')
                    ? Image.network(
                        widget.bookMeta.coverImage,
                        width: 40,
                        height: 60,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => Container(
                          color: Colors.grey,
                          width: 40,
                          height: 60,
                        ),
                      )
                    : Image.asset(
                        widget.bookMeta.coverImage,
                        width: 40,
                        height: 60,
                        fit: BoxFit.cover,
                      ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                        color: textColor,
                      ),
                    ),
                    const SizedBox(height: 3),
                    LinearProgressIndicator(
                      value: progress,
                      minHeight: 3,
                      backgroundColor: textColor.withValues(alpha: 0.12),
                      valueColor: AlwaysStoppedAnimation<Color>(iconColor),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${_formatDuration(Duration(seconds: (_estimatedAudioDuration().inSeconds * progress).round()))} / ${_formatDuration(_estimatedAudioDuration())}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        color: textColor.withOpacity(0.7),
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                icon: Icon(
                  _isSpeaking && !_isPaused
                      ? Icons.pause_circle_filled
                      : Icons.play_circle_fill,
                ),
                iconSize: 40,
                color: iconColor,
                onPressed: _togglePlay,
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showFullScreenPlayer() {
    String title = "";
    if (widget.bookMeta.filePath.isNotEmpty) {
      if (_currentChapterIndex < _localChapters.length) {
        title = _localChapters[_currentChapterIndex].title;
      }
    } else {
      if (_currentChapterIndex < _apiToc.length) {
        title = _apiToc[_currentChapterIndex]['title'] ?? "";
      }
    }

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) {
        return ValueListenableBuilder<bool>(
          valueListenable: _playingNotifier,
          builder: (context, isPlayingValue, child) {
            return ValueListenableBuilder<double>(
              valueListenable: _progressNotifier,
              builder: (context, progressValue, child) {
                return FullScreenAudioPlayer(
                  bookMeta: widget.bookMeta,
                  chapterTitle: title,
                  isPlaying: isPlayingValue,
                  currentProgress: progressValue,
                  estimatedDuration: _estimatedAudioDuration(),
                  speechRate: _speechRate,
                  onPlayPause: () => _togglePlay(),
                  onStop: () {
                    _stop();
                  },
                  onChangeSpeed: (val) => _changeSpeed(val),
                  onClose: () => Navigator.pop(context),
                );
              },
            );
          },
        );
      },
    );
  }
}

// --- FULL SCREEN PLAYER ---
class FullScreenAudioPlayer extends StatelessWidget {
  final BookMeta bookMeta;
  final String chapterTitle;
  final bool isPlaying;
  final double currentProgress;
  final Duration estimatedDuration;
  final double speechRate;
  final VoidCallback onPlayPause;
  final VoidCallback onStop;
  final Function(double) onChangeSpeed;
  final VoidCallback onClose;

  const FullScreenAudioPlayer({
    super.key,
    required this.bookMeta,
    required this.chapterTitle,
    required this.isPlaying,
    required this.currentProgress,
    required this.estimatedDuration,
    required this.speechRate,
    required this.onPlayPause,
    required this.onStop,
    required this.onChangeSpeed,
    required this.onClose,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final backgroundColor = isDark ? const Color(0xFF1E1E1E) : Colors.white;
    final textColor = isDark ? Colors.white : Colors.black87;
    final circleColor = isDark ? Colors.white : Theme.of(context).primaryColor;
    final iconColor = isDark ? Colors.black : Colors.white;
    final sliderColor = isDark
        ? Colors.tealAccent
        : Theme.of(context).primaryColor;
    final elapsed = Duration(
      seconds: (estimatedDuration.inSeconds * currentProgress).round(),
    );

    return Container(
      height: MediaQuery.of(context).size.height * 0.9,
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(25)),
      ),
      child: Column(
        children: [
          Container(
            margin: const EdgeInsets.only(top: 15, bottom: 30),
            width: 50,
            height: 5,
            decoration: BoxDecoration(
              color: Colors.grey[400],
              borderRadius: BorderRadius.circular(10),
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 40),
              child: Container(
                decoration: const BoxDecoration(
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black26,
                      blurRadius: 20,
                      offset: Offset(0, 10),
                    ),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: bookMeta.coverImage.startsWith('http')
                      ? Image.network(bookMeta.coverImage, fit: BoxFit.cover)
                      : Image.asset(bookMeta.coverImage, fit: BoxFit.cover),
                ),
              ),
            ),
          ),
          const SizedBox(height: 30),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Column(
              children: [
                Text(
                  chapterTitle,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                    color: textColor,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  bookMeta.title,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 16, color: Colors.grey),
                ),
              ],
            ),
          ),
          const SizedBox(height: 30),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Column(
              children: [
                LinearProgressIndicator(
                  value: currentProgress,
                  backgroundColor: Colors.grey[300],
                  valueColor: AlwaysStoppedAnimation<Color>(sliderColor),
                  minHeight: 6,
                  borderRadius: BorderRadius.circular(3),
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.center,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        _formatDuration(elapsed),
                        style: const TextStyle(
                          fontSize: 12,
                          color: Colors.grey,
                        ),
                      ),
                      Text(
                        _formatDuration(estimatedDuration),
                        style: const TextStyle(
                          fontSize: 12,
                          color: Colors.grey,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 30),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              DropdownButton<double>(
                value: speechRate,
                underline: Container(),
                icon: Icon(Icons.speed, color: textColor),
                dropdownColor: backgroundColor,
                style: TextStyle(color: textColor),
                items: [0.3, 0.5, 0.75, 1.0, 1.25]
                    .map(
                      (rate) => DropdownMenuItem(
                        value: rate,
                        child: Text("${rate}x"),
                      ),
                    )
                    .toList(),
                onChanged: (val) {
                  if (val != null) onChangeSpeed(val);
                },
              ),
              CircleAvatar(
                radius: 35,
                backgroundColor: circleColor,
                child: IconButton(
                  icon: Icon(
                    isPlaying ? Icons.pause : Icons.play_arrow,
                    size: 35,
                  ),
                  color: iconColor,
                  onPressed: onPlayPause,
                ),
              ),
              IconButton(
                icon: const Icon(Icons.stop_circle_outlined, size: 35),
                color: Colors.redAccent,
                onPressed: onStop,
              ),
            ],
          ),
          const SizedBox(height: 50),
        ],
      ),
    );
  }

  static String _formatDuration(Duration duration) {
    final minutes = duration.inMinutes.remainder(60).toString();
    final seconds = duration.inSeconds.remainder(60).toString().padLeft(2, '0');
    final hours = duration.inHours;
    return hours > 0 ? '$hours:$minutes:$seconds' : '$minutes:$seconds';
  }
}
