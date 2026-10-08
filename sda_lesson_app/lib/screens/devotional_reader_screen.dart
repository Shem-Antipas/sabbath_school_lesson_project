import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:hive_flutter/hive_flutter.dart';
import '../providers/devotional_provider.dart';
import '../models/lesson_content.dart' as reader;
import '../services/app_resume_state_service.dart';
import '../services/egw_api_service.dart';
import '../services/highlight_sync_service.dart';
import '../services/reading_streak_service.dart';
import '../services/resource_link_resolver.dart';
import '../services/tts_voice_service.dart';
import '../theme/app_theme.dart';
import '../theme/app_colors.dart';
import '../utils/bible_reference_parser.dart';
import '../utils/highlight_theme.dart';
import '../utils/search_highlight_helper.dart';
import '../widgets/skeleton_loader.dart';
import '../widgets/app_ui.dart';
import '../widgets/connection_error_card.dart';
import 'egw_book_detail_screen.dart';
import 'reader_screen.dart' show BibleVerseSheet;
import '../services/app_share_info.dart';

// --- MODEL FOR HIGHLIGHTS ---
class DevotionalHighlight {
  final String bookId;
  final int month;
  final int day;
  final int paragraphIndex;
  final int startOffset;
  final int endOffset;
  final String colorHex;
  final String previewText;

  DevotionalHighlight({
    required this.bookId,
    required this.month,
    required this.day,
    required this.paragraphIndex,
    required this.startOffset,
    required this.endOffset,
    required this.colorHex,
    this.previewText = '',
  });

  Map<String, dynamic> toJson() => {
    'bookId': bookId,
    'month': month,
    'day': day,
    'paragraphIndex': paragraphIndex,
    'startOffset': startOffset,
    'endOffset': endOffset,
    'colorHex': colorHex,
    'previewText': previewText,
  };

  factory DevotionalHighlight.fromJson(Map<String, dynamic> json) =>
      DevotionalHighlight(
        bookId: json['bookId'],
        month: json['month'],
        day: json['day'],
        paragraphIndex: json['paragraphIndex'],
        startOffset: json['startOffset'],
        endOffset: json['endOffset'],
        colorHex: json['colorHex'] ?? AppHighlightTheme.yellowStorageHex,
        previewText: (json['previewText'] ?? '').toString(),
      );
}

// --- MAIN SCREEN ---
class DevotionalReaderScreen extends ConsumerStatefulWidget {
  final String bookId;
  final String bookTitle;
  final String coverImagePath;
  final int monthIndex;
  final String monthName;
  final int initialDay;
  final int? initialParagraphIndex;
  final String? searchQuery;

  const DevotionalReaderScreen({
    super.key,
    required this.bookId,
    required this.bookTitle,
    required this.coverImagePath,
    required this.monthIndex,
    required this.monthName,
    required this.initialDay,
    this.initialParagraphIndex,
    this.searchQuery,
  });

  @override
  ConsumerState<DevotionalReaderScreen> createState() =>
      _DevotionalReaderScreenState();
}

class _DevotionalReaderScreenState
    extends ConsumerState<DevotionalReaderScreen> {
  // ✅ API & Cache
  final EgwApiService _apiService = EgwApiService();
  final Map<int, DevotionalReading> _contentCache = {};

  // 🔥 FIX 1: Cache the Futures to prevent UI flickering on setState
  final Map<int, Future<DevotionalReading>> _activeFetches = {};

  PageController? _pageController;
  late int _currentDay;
  bool _isInit = true;
  final ValueNotifier<double> _progressNotifier = ValueNotifier(0.0);
  final ValueNotifier<double> _ttsProgressNotifier = ValueNotifier(0.0);
  double _fontSize = 18.0;

  List<DevotionalHighlight> _userHighlights = [];
  TextSelection? _currentSelection;
  int? _focusedParagraphIndex;

  // ✅ AUDIO PLAYER VARIABLES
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
  List<DevotionalReading> _cachedMonthReadings = [];

  // 🎤 TTS Highlight Tracking
  int _currentTtsWordStart = 0;
  int _currentTtsWordEnd = 0;
  final Map<int, GlobalKey> _paraKeys = {};
  bool _didScrollToInitialParagraph = false;
  final int _resumeSession = AppResumeStateService.claimResumeSession();

  static final RegExp _bibleReferenceRegex = RegExp(
    r'\b((?:[1-3]|I{1,3})?\s*(?:[A-Za-zÀ-ÿ]+\.?\s*){1,4}\d{1,3}(?:(?::\d{1,3}(?:\s*[–—-]\s*\d{1,3})?(?:\s*,\s*\d{1,3}(?:\s*[–—-]\s*\d{1,3})?)*)|(?:\s*[–—-]\s*\d{1,3})|(?:\s*,\s*\d{1,3}(?:\s*[–—-]\s*\d{1,3})?)+)?)',
    caseSensitive: false,
  );

  @override
  void initState() {
    super.initState();
    _currentDay = widget.initialDay;
    _recordReadingStreak(day: _currentDay);
    _loadUserHighlights();
    _saveReadingProgress(widget.initialDay);
    _initTts();
  }

  @override
  void dispose() {
    flutterTts.stop();
    _progressNotifier.dispose();
    _ttsProgressNotifier.dispose();
    unawaited(
      AppResumeStateService.clearResourceIfMatches(
        type: 'devotional',
        idKey: 'bookId',
        idValue: widget.bookId,
        session: _resumeSession,
      ).catchError((_) {}),
    );
    super.dispose();
  }

  // ✅ INITIALIZE TTS ENGINE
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
          IosTextToSpeechAudioCategoryOptions.allowBluetoothA2DP,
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
      }
    });

    flutterTts.setCompletionHandler(() {
      if (mounted) _onChunkComplete();
    });

    flutterTts.setErrorHandler((msg) {
      if (mounted) {
        setState(() {
          _isSpeaking = false;
          _isPaused = false;
        });
      }
    });

    flutterTts.setProgressHandler((
      String text,
      int start,
      int end,
      String word,
    ) {
      if (mounted) {
        setState(() {
          _currentChunkProgress = start;
          _currentTtsWordStart = start;
          _currentTtsWordEnd = end;
        });
        _ttsProgressNotifier.value = _currentTtsProgress();
      }
    });
  }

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

  void _onChunkComplete() {
    if (_currentQueueIndex < _audioQueue.length) {
      _playedTextLength += _audioQueue[_currentQueueIndex].length;
    }

    if (_currentQueueIndex < _audioQueue.length - 1) {
      _currentQueueIndex++;
      _scrollToCurrentSpeakingParagraph();
      _playCurrentChunk();
    } else {
      setState(() {
        _isSpeaking = false;
        _isPaused = false;
        _currentQueueIndex = 0;
        _playedTextLength = 0;
        _currentChunkProgress = 0;
        _currentTtsWordStart = 0;
        _currentTtsWordEnd = 0;
      });
      _ttsProgressNotifier.value = 0.0;
    }
  }

  void _scrollToCurrentSpeakingParagraph() {
    int paraIndex = _currentQueueIndex - 1; // -1 because index 0 is the header
    if (paraIndex >= 0 && _paraKeys.containsKey(paraIndex)) {
      final key = _paraKeys[paraIndex];
      if (key?.currentContext != null) {
        Scrollable.ensureVisible(
          key!.currentContext!,
          duration: const Duration(milliseconds: 500),
          curve: Curves.easeInOut,
          alignment: 0.3, // Keeps the text in the upper-middle of screen
        );
      }
    }
  }

  Future<void> _playCurrentChunk() async {
    if (_currentQueueIndex < _audioQueue.length) {
      await flutterTts.speak(_audioQueue[_currentQueueIndex]);
    }
  }

  // ✅ OFFLINE-FIRST FETCH LOGIC
  // ✅ OFFLINE-FIRST FETCH LOGIC (WITH DUAL-LOOKUP)
  Future<DevotionalReading> _fetchFullContent(
    DevotionalReading metadata,
  ) async {
    if (_contentCache.containsKey(metadata.day)) {
      return _contentCache[metadata.day]!;
    }

    try {
      int chapterId = int.tryParse(metadata.content) ?? 0;
      final Box cacheBox = await Hive.openBox('devotionals_cache');

      // 🛡️ DUAL-LOOKUP: Try BOTH keys saved by the library
      final String hiveKeyChap = "dev_${widget.bookId}_chap_$chapterId";
      final String hiveKeyDate =
          "dev_${widget.bookId}_m${metadata.month}_d${metadata.day}";

      dynamic rawData;
      if (cacheBox.containsKey(hiveKeyChap)) {
        rawData = cacheBox.get(hiveKeyChap);
      } else if (cacheBox.containsKey(hiveKeyDate)) {
        rawData = cacheBox.get(hiveKeyDate);
      }

      // If we found it locally, load it!
      if (rawData != null && rawData is Map) {
        final Map<String, dynamic> data = Map<String, dynamic>.from(rawData);
        final String rawHtml = data['content'] ?? "";
        final String cachedTitle = data['title'] ?? metadata.title;

        final parsed = _parseDevotionalHtml(rawHtml, cachedTitle);
        final fullReading = DevotionalReading(
          month: metadata.month,
          day: metadata.day,
          title: cachedTitle,
          verse: parsed['verse'] ?? "",
          verseRef: parsed['bibleRef'] ?? "",
          egwRef: parsed['egwRef'] ?? "",
          content: parsed['body'] ?? "",
        );

        _contentCache[metadata.day] = fullReading;
        return fullReading;
      }

      // 3. Fallback to API if not found in Cache
      if (chapterId == 0 && metadata.content.length > 10) return metadata;
      if (chapterId == 0) return metadata;

      String rawHtml = await _apiService.fetchChapterContent(
        widget.bookId,
        chapterId,
      );

      if (rawHtml.toLowerCase().contains("connection error") ||
          rawHtml.toLowerCase().contains("subtype of type") ||
          rawHtml.isEmpty) {
        throw Exception(
          "You are offline.\nPlease connect to the internet to download this chapter.",
        );
      }

      final parsed = _parseDevotionalHtml(rawHtml, metadata.title);

      final fullReading = DevotionalReading(
        month: metadata.month,
        day: metadata.day,
        title: metadata.title,
        verse: parsed['verse'] ?? "",
        verseRef: parsed['bibleRef'] ?? "",
        egwRef: parsed['egwRef'] ?? "",
        content: parsed['body'] ?? "",
      );

      _contentCache[metadata.day] = fullReading;
      return fullReading;
    } catch (e) {
      debugPrint("Error fetching day content: $e");
      throw Exception(e.toString().replaceAll("Exception: ", ""));
    }
  }

  Map<String, String> _parseDevotionalHtml(String html, String title) {
    // 🔥 FIX 2: Unescape HTML entities BEFORE regex stripping to clean out rogue <span> tags
    String decoded = html
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&amp;', '&');

    String cleaned = decoded
        .replaceAll(
          RegExp(r'<h\d>.*?</h\d>', caseSensitive: false, dotAll: true),
          '',
        )
        .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
        .replaceAll(RegExp(r'</p>', caseSensitive: false), '\n\n')
        .replaceAll(
          RegExp(r'<[^>]*>', dotAll: true),
          '',
        ) // Strip all remaining HTML
        .trim();

    cleaned = cleaned
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&#8217;', "'")
        .replaceAll('&#8220;', '"')
        .replaceAll('&#8221;', '"');

    List<String> lines = cleaned
        .split('\n')
        .where((s) => s.trim().isNotEmpty)
        .toList();

    if (lines.isNotEmpty) {
      String firstLineNorm = lines[0].toLowerCase().trim();
      String titleNorm = title.toLowerCase().trim();
      if (firstLineNorm == titleNorm ||
          firstLineNorm.contains(titleNorm) ||
          titleNorm.contains(firstLineNorm)) {
        lines.removeAt(0);
      }
    }

    String verse = "";
    String bibleRef = "";
    String egwRef = "";
    String body = "";

    if (lines.isNotEmpty) {
      verse = lines[0];
      int bodyStartIndex = 1;

      if (lines.length > 1) {
        String line2 = lines[1];
        if (_isBibleRef(line2)) {
          bibleRef = line2;
          bodyStartIndex = 2;
        } else if (_isEgwRef(line2)) {
          egwRef = line2;
          bodyStartIndex = 2;
        }
      }

      if (lines.length > bodyStartIndex) {
        String line3 = lines[bodyStartIndex];
        if (bibleRef.isNotEmpty && egwRef.isEmpty && _isEgwRef(line3)) {
          egwRef = line3;
          bodyStartIndex++;
        }
      }

      if (lines.length > bodyStartIndex) {
        body = lines.sublist(bodyStartIndex).join("\n\n");
      }
    }

    return {
      'verse': verse,
      'bibleRef': bibleRef,
      'egwRef': egwRef,
      'body': body,
    };
  }

  bool _isBibleRef(String text) {
    if (text.length > 100) return false;
    return RegExp(r'\d+:\d+').hasMatch(text);
  }

  bool _isEgwRef(String text) {
    if (text.length > 150) return false;
    final lower = text.toLowerCase();

    if (lower.contains("letter") ||
        lower.contains("manuscript") ||
        lower.contains("ms") ||
        lower.contains("vol") ||
        lower.contains("review") ||
        lower.contains("signs") ||
        lower.contains("testimony")) {
      return true;
    }

    if (RegExp(r'\b(18|19)\d{2}\b').hasMatch(text)) {
      return true;
    }
    return false;
  }

  // ✅ CHUNK BY PARAGRAPH FOR SYNCED HIGHLIGHTING
  void _prepareAudioPanel() {
    if (_showAudioPlayer) {
      setState(() => _showAudioPlayer = false);
      _stop();
      return;
    }

    final reading = _contentCache[_currentDay];

    if (reading == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Please wait for content to load.")),
      );
      return;
    }

    List<String> cleanParas = _reflowText(reading.content);
    List<String> chunks = [];

    // Chunk 0: Header Info
    String header = "${reading.title}. ";
    if (reading.verse.isNotEmpty) header += "${reading.verse}. ";
    if (reading.verseRef.isNotEmpty) header += "${reading.verseRef}. ";
    if (reading.egwRef.isNotEmpty) header += "${reading.egwRef}. ";
    chunks.add(header);

    // Chunk 1 to N: Paragraphs
    chunks.addAll(cleanParas);

    setState(() {
      _audioQueue = chunks;
      _currentQueueIndex = 0;
      _totalTextLength = chunks.join(" ").length;
      if (_totalTextLength == 0) _totalTextLength = 1; // prevent div by zero
      _playedTextLength = 0;
      _currentChunkProgress = 0;
      _currentTtsWordStart = 0;
      _currentTtsWordEnd = 0;
      _showAudioPlayer = true;
      _isSpeaking = false;
      _isPaused = false;
    });
    _ttsProgressNotifier.value = 0.0;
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
        _currentTtsWordStart = 0;
        _currentTtsWordEnd = 0;
      });
      _ttsProgressNotifier.value = 0.0;
    }
  }

  Future<void> _pause() async {
    await flutterTts.pause();
    if (mounted) {
      setState(() {
        _isSpeaking = false;
        _isPaused = true;
      });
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

  void _showFullScreenPlayer() {
    final reading = _contentCache[_currentDay];
    if (reading == null) return;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => ValueListenableBuilder<double>(
        valueListenable: _ttsProgressNotifier,
        builder: (context, progress, _) => FullScreenDevotionalPlayer(
          bookTitle: widget.bookTitle,
          coverImagePath: widget.coverImagePath,
          dailyTitle: reading.title,
          dateString: "${widget.monthName} $_currentDay",
          isPlaying: _isSpeaking && !_isPaused,
          currentProgress: progress,
          estimatedDuration: _estimatedAudioDuration(),
          speechRate: _speechRate,
          onPlayPause: _togglePlay,
          onStop: () {
            _stop();
            Navigator.pop(context);
          },
          onChangeSpeed: _changeSpeed,
          onClose: () => Navigator.pop(context),
        ),
      ),
    );
  }

  // --- PERSISTENCE ---
  Future<void> _saveReadingProgress(int day) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('last_read_day_${widget.bookId}', day);
    await prefs.setInt('last_read_month_${widget.bookId}', widget.monthIndex);
    _recordReadingStreak(day: day);
    _saveDevotionalResumeResource(day);
  }

  void _saveDevotionalResumeResource(int day) {
    unawaited(
      AppResumeStateService.saveResource(
        AppResumeResource(
          type: 'devotional',
          tabIndex: 2,
          payload: {
            'bookId': widget.bookId,
            'bookTitle': widget.bookTitle,
            'coverImagePath': widget.coverImagePath,
            'monthIndex': widget.monthIndex,
            'monthName': widget.monthName,
            'day': day,
          },
          savedAt: DateTime.now(),
        ),
        session: _resumeSession,
      ).catchError((_) {}),
    );
  }

  void _recordReadingStreak({required int day}) {
    ReadingStreakService.recordReadInBackground(
      source: 'devotional',
      resourceId: widget.bookId,
      title: widget.bookTitle,
      subtitle: '${widget.monthName} $day',
      coverImage: widget.coverImagePath,
      payload: {
        'bookId': widget.bookId,
        'bookTitle': widget.bookTitle,
        'coverImagePath': widget.coverImagePath,
        'monthIndex': widget.monthIndex,
        'monthName': widget.monthName,
        'day': day,
      },
    );
  }

  Future<void> _loadUserHighlights() async {
    final String? jsonString = await HighlightSyncService.loadJson(
      resourceType: 'devotional',
      resourceId: widget.bookId,
      localKey: 'highlights_${widget.bookId}',
    );
    if (jsonString != null) {
      final List<dynamic> jsonList = json.decode(jsonString);
      if (mounted) {
        setState(() {
          _userHighlights = jsonList
              .map((j) => DevotionalHighlight.fromJson(j))
              .toList();
        });
      }
    }
  }

  Future<void> _addHighlight(
    int paragraphIndex,
    TextSelection selection,
    String colorHex,
    String sourceText,
  ) async {
    if (!selection.isValid || selection.isCollapsed) return;
    _userHighlights.removeWhere(
      (h) =>
          h.bookId == widget.bookId &&
          h.month == widget.monthIndex &&
          h.day == _currentDay &&
          h.paragraphIndex == paragraphIndex &&
          h.startOffset < selection.end &&
          h.endOffset > selection.start,
    );
    final selectedText = sourceText
        .substring(
          selection.start.clamp(0, sourceText.length),
          selection.end.clamp(0, sourceText.length),
        )
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    final previewText = selectedText.isNotEmpty
        ? selectedText.split('\n').first.trim()
        : sourceText
              .replaceAll(RegExp(r'\s+'), ' ')
              .trim()
              .split('\n')
              .first
              .trim();

    final newHighlight = DevotionalHighlight(
      bookId: widget.bookId,
      month: widget.monthIndex,
      day: _currentDay,
      paragraphIndex: paragraphIndex,
      startOffset: selection.start,
      endOffset: selection.end,
      colorHex: colorHex,
      previewText: previewText,
    );
    setState(() {
      _userHighlights.add(newHighlight);
      _currentSelection = null;
    });
    _saveHighlightsToPrefs();
  }

  Future<void> _clearHighlightsForParagraph(int paragraphIndex) async {
    setState(() {
      _userHighlights.removeWhere(
        (h) =>
            h.bookId == widget.bookId &&
            h.month == widget.monthIndex &&
            h.day == _currentDay &&
            h.paragraphIndex == paragraphIndex,
      );
    });
    _saveHighlightsToPrefs();
  }

  String _extractFirstBibleReference(String input) {
    return BibleReferenceParser.extractFirstValidReference(
          input,
          _resolveBibleBookId,
        ) ??
        '';
  }

  void _openBibleReferenceSheet(String reference, bool isDark) {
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
      id: '${widget.bookId}-${widget.monthIndex}-$_currentDay',
      index: 'devotional',
      title: widget.bookTitle,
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

  String _resolveBibleBookId(String rawName) {
    return BibleReferenceParser.resolveBookId(rawName);
  }

  Future<void> _saveHighlightsToPrefs() async {
    final String jsonString = json.encode(
      _userHighlights.map((h) => h.toJson()).toList(),
    );
    await HighlightSyncService.saveJson(
      resourceType: 'devotional',
      resourceId: widget.bookId,
      jsonString: jsonString,
      localKey: 'highlights_${widget.bookId}',
    );
  }

  String _highlightPreview(DevotionalHighlight highlight) {
    final preview = highlight.previewText.trim();
    if (preview.isNotEmpty) return preview;
    return "Day ${highlight.day}";
  }

  Future<void> _removeHighlight(DevotionalHighlight highlight) async {
    setState(() {
      _userHighlights.removeWhere(
        (h) =>
            h.bookId == highlight.bookId &&
            h.month == highlight.month &&
            h.day == highlight.day &&
            h.paragraphIndex == highlight.paragraphIndex &&
            h.startOffset == highlight.startOffset &&
            h.endOffset == highlight.endOffset,
      );
    });
    await _saveHighlightsToPrefs();
  }

  Future<void> _goToHighlight(
    DevotionalHighlight highlight,
    List<DevotionalReading> monthReadings,
  ) async {
    final targetPage = monthReadings.indexWhere((r) => r.day == highlight.day);
    if (targetPage >= 0 && _pageController != null) {
      await _pageController!.animateToPage(
        targetPage,
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeInOut,
      );
    }

    if (!mounted) return;
    await Future.delayed(const Duration(milliseconds: 180));
    final key = _paraKeys[highlight.paragraphIndex];
    if (key?.currentContext != null) {
      Scrollable.ensureVisible(
        key!.currentContext!,
        duration: const Duration(milliseconds: 450),
        curve: Curves.easeInOut,
        alignment: 0.2,
      );
    }
  }

  void _scrollToInitialParagraphIfNeeded() {
    final paragraphIndex = widget.initialParagraphIndex;
    if (paragraphIndex == null || _didScrollToInitialParagraph) return;
    if (_currentDay != widget.initialDay) return;

    final key = _paraKeys[paragraphIndex];
    if (key?.currentContext == null) return;

    _didScrollToInitialParagraph = true;
    Scrollable.ensureVisible(
      key!.currentContext!,
      duration: const Duration(milliseconds: 450),
      curve: Curves.easeInOut,
      alignment: 0.2,
    );
  }

  void _showHighlightManager(List<DevotionalReading> monthReadings) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bookHighlights =
        _userHighlights
            .where(
              (h) => h.bookId == widget.bookId && h.month == widget.monthIndex,
            )
            .toList()
          ..sort((a, b) {
            final dayCompare = a.day.compareTo(b.day);
            return dayCompare != 0
                ? dayCompare
                : a.paragraphIndex.compareTo(b.paragraphIndex);
          });

    showAppBottomSheet(
      context: context,
      builder: (context) {
        if (bookHighlights.isEmpty) {
          return const SafeArea(
            child: SizedBox(
              height: 280,
              child: AppEmptyState(
                icon: Icons.highlight_outlined,
                title: "No Highlights Yet",
                subtitle:
                    "Highlight a passage in this devotional to see it here later.",
                compact: true,
              ),
            ),
          );
        }

        return SafeArea(
          child: SizedBox(
            height: MediaQuery.of(context).size.height * 0.62,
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
                  "Highlighted Text",
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                ),
                const Divider(height: 20),
                Expanded(
                  child: ListView.separated(
                    itemCount: bookHighlights.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (context, index) {
                      final highlight = bookHighlights[index];
                      return ListTile(
                        onTap: () {
                          Navigator.pop(context);
                          _goToHighlight(highlight, monthReadings);
                        },
                        leading: Icon(
                          Icons.highlight,
                          color: isDark
                              ? Colors.amberAccent
                              : Colors.orange.shade700,
                        ),
                        title: Text(
                          _highlightPreview(highlight),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          "Paragraph ${highlight.paragraphIndex + 1}",
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              icon: const Icon(Icons.open_in_new),
                              tooltip: "Open highlight",
                              onPressed: () {
                                Navigator.pop(context);
                                _goToHighlight(highlight, monthReadings);
                              },
                            ),
                            IconButton(
                              icon: const Icon(Icons.delete_outline),
                              tooltip: "Remove highlight",
                              onPressed: () async {
                                await _removeHighlight(highlight);
                                if (context.mounted) {
                                  Navigator.pop(context);
                                  _showHighlightManager(_cachedMonthReadings);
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
                      onPressed: () async {
                        setState(() {
                          _userHighlights.removeWhere(
                            (h) =>
                                h.bookId == widget.bookId &&
                                h.month == widget.monthIndex,
                          );
                        });
                        await _saveHighlightsToPrefs();
                        if (context.mounted) Navigator.pop(context);
                      },
                      icon: const Icon(Icons.delete_outline),
                      label: const Text("Clear All Highlights"),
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

  void _showDisplaySettings() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) {
        return StatefulBuilder(
          builder: (BuildContext context, StateSetter setModalState) {
            return Container(
              padding: const EdgeInsets.all(24),
              height: 200,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    "Display Settings",
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 30),
                  Row(
                    children: [
                      const Icon(Icons.text_fields, size: 16),
                      Expanded(
                        child: Slider(
                          value: _fontSize,
                          min: 14.0,
                          max: 32.0,
                          divisions: 9,
                          label: _fontSize.round().toString(),
                          onChanged: (val) {
                            setModalState(() => _fontSize = val);
                            setState(() => _fontSize = val);
                          },
                        ),
                      ),
                      const Icon(Icons.text_fields, size: 28),
                    ],
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildMiniPlayer() {
    if (!_showAudioPlayer) return const SizedBox.shrink();

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDark ? Colors.grey[900] : Colors.white;
    final textColor = isDark ? Colors.white : Colors.black87;
    final borderColor = isDark ? Colors.grey[800] : Colors.grey[300];
    final iconColor = isDark ? Colors.white : Theme.of(context).primaryColor;

    return ValueListenableBuilder<double>(
      valueListenable: _ttsProgressNotifier,
      builder: (context, progress, _) => GestureDetector(
        onTap: _showFullScreenPlayer,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 16),
          decoration: BoxDecoration(
            color: bgColor,
            border: Border(top: BorderSide(color: borderColor!)),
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
                child: Image.asset(
                  widget.coverImagePath,
                  width: 40,
                  height: 60,
                  fit: BoxFit.cover,
                  errorBuilder: (context, error, stackTrace) {
                    return Container(
                      width: 40,
                      height: 60,
                      color: Colors.grey,
                      child: const Icon(
                        Icons.book,
                        size: 20,
                        color: Colors.white,
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      "Day $_currentDay",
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

  // --- UI BUILDING ---
  @override
  Widget build(BuildContext context) {
    final asyncData = ref.watch(devotionalContentProvider(widget.bookId));

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colorScheme = Theme.of(context).colorScheme;
    final bgColor = isDark ? const Color(0xFF121212) : Colors.white;
    final textColor = isDark ? Colors.grey[200] : Colors.grey[900];
    final verseColor = isDark ? Colors.grey[400] : Colors.grey[800];
    final appColors = Theme.of(context).extension<AppColors>();

    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        title: Column(
          children: [
            Text(
              widget.monthName.toUpperCase(),
              style: TextStyle(
                fontSize: 12,
                letterSpacing: 1.5,
                color: isDark ? Colors.grey : Colors.grey[700],
              ),
            ),
            Text(
              "Day $_currentDay",
              style: TextStyle(
                color: isDark ? Colors.white : Colors.black,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
        backgroundColor: bgColor,
        elevation: 0,
        centerTitle: true,
        iconTheme: IconThemeData(color: isDark ? Colors.white : Colors.black),
        actions: [
          IconButton(
            icon: const Icon(Icons.highlight_outlined),
            tooltip: "Highlights",
            onPressed: () => _showHighlightManager(_cachedMonthReadings),
          ),
          IconButton(
            icon: const Icon(Icons.headphones),
            tooltip: "Listen",
            onPressed: _prepareAudioPanel,
          ),
          IconButton(
            icon: const Icon(Icons.format_size),
            tooltip: "Adjust Text Size",
            onPressed: _showDisplaySettings,
          ),
          IconButton(
            icon: const Icon(Icons.share),
            onPressed: () {
              final reading = _contentCache[_currentDay];
              if (reading != null) {
                _shareContent(reading, widget.bookTitle);
              } else {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text("Wait for content to load to share."),
                  ),
                );
              }
            },
          ),
        ],
      ),
      bottomSheet: _showAudioPlayer ? _buildMiniPlayer() : null,

      body: asyncData.when(
        loading: () => const AppSkeletonLoader(
          layout: SkeletonLayout.reader,
          itemCount: 8,
        ),
        error: (err, stack) => Center(child: Text('Error: $err')),
        data: (allReadings) {
          final filtered = allReadings
              .where(
                (r) =>
                    r.month == widget.monthIndex &&
                    r.content.toString().trim().isNotEmpty &&
                    r.content.toString().trim() != '0',
              )
              .toList();

          final byDay = <int, DevotionalReading>{};
          for (final reading in filtered) {
            byDay[reading.day] = reading;
          }
          final monthReadings = byDay.values.toList()
            ..sort((a, b) => a.day.compareTo(b.day));

          final signature = monthReadings.map((e) => e.day).join(',');
          if (_cachedMonthReadings.map((e) => e.day).join(',') != signature) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted) return;
              setState(() {
                _cachedMonthReadings = monthReadings;
              });
            });
          }

          if (monthReadings.isEmpty) {
            return const Center(child: Text("No content."));
          }

          if (_isInit) {
            int initialIndex = monthReadings.indexWhere(
              (r) => r.day == widget.initialDay,
            );
            if (initialIndex == -1) initialIndex = 0;
            _pageController = PageController(initialPage: initialIndex);
            _isInit = false;
          }

          if (widget.initialParagraphIndex != null &&
              !_didScrollToInitialParagraph) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted) return;
              Future.delayed(const Duration(milliseconds: 120), () {
                if (!mounted) return;
                _scrollToInitialParagraphIfNeeded();
              });
            });
          }

          return Stack(
            children: [
              PageView.builder(
                controller: _pageController,
                itemCount: monthReadings.length,
                onPageChanged: (index) {
                  final newDay = monthReadings[index].day;
                  if (_currentDay != newDay) {
                    setState(() {
                      _currentDay = newDay;
                      _currentSelection = null;
                      _progressNotifier.value = 0.0;
                    });
                    if (_isSpeaking || _isPaused) _stop();
                    _saveReadingProgress(_currentDay);
                  }
                },
                itemBuilder: (context, index) {
                  final metadata = monthReadings[index];

                  // 🔥 FIX 1: Retrieve or create a stable Future to stop UI flickering
                  final future = _activeFetches.putIfAbsent(
                    metadata.day,
                    () => _fetchFullContent(metadata),
                  );

                  return FutureBuilder<DevotionalReading>(
                    future: future,
                    builder: (context, snapshot) {
                      if (snapshot.connectionState == ConnectionState.waiting) {
                        return const AppSkeletonLoader(
                          layout: SkeletonLayout.reader,
                          itemCount: 8,
                        );
                      }

                      // 🔥 FIX 3: Catch API mapping errors gracefully
                      if (snapshot.hasError) {
                        return Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24.0),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                const Icon(
                                  Icons.cloud_off,
                                  size: 60,
                                  color: Colors.redAccent,
                                ),
                                const SizedBox(height: 16),
                                Text(
                                  "Failed to load content",
                                  style: TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.bold,
                                    color: textColor,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  snapshot.error.toString(),
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: textColor!.withOpacity(0.7),
                                  ),
                                ),
                                const SizedBox(height: 24),
                                ElevatedButton.icon(
                                  onPressed: () {
                                    setState(() {
                                      _activeFetches.remove(
                                        metadata.day,
                                      ); // Clears cache to retry
                                    });
                                  },
                                  icon: const Icon(Icons.refresh),
                                  label: const Text("Retry"),
                                ),
                              ],
                            ),
                          ),
                        );
                      }

                      final reading = snapshot.data ?? metadata;
                      final List<String> cleanParagraphs = _reflowText(
                        reading.content,
                      );
                      final query = widget.searchQuery?.trim() ?? '';
                      final hasPhraseMatchInReading =
                          query.isNotEmpty &&
                          cleanParagraphs.any(
                            (paragraph) => SearchHighlightHelper.hasPhraseMatch(
                              paragraph,
                              query,
                            ),
                          );

                      return NotificationListener<ScrollUpdateNotification>(
                        onNotification: (notification) {
                          if (notification.metrics.axis == Axis.vertical) {
                            final metrics = notification.metrics;
                            double newProgress = 0.0;

                            if (metrics.maxScrollExtent > 0) {
                              newProgress =
                                  metrics.pixels / metrics.maxScrollExtent;
                            } else {
                              newProgress = 1.0;
                            }

                            _progressNotifier.value = newProgress.clamp(
                              0.0,
                              1.0,
                            );
                          }
                          return false;
                        },
                        child: SingleChildScrollView(
                          padding: _showAudioPlayer
                              ? const EdgeInsets.fromLTRB(20, 10, 20, 130)
                              : const EdgeInsets.symmetric(
                                  horizontal: 20,
                                  vertical: 10,
                                ),
                          child: Column(
                            children: [
                              SelectableText(
                                reading.title,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: _fontSize + 6,
                                  fontWeight: FontWeight.bold,
                                  color: isDark
                                      ? Colors.tealAccent
                                      : const Color(0xFF7D2D3B),
                                  fontFamily: 'Georgia',
                                  height: 1.3,
                                ),
                              ),
                              const SizedBox(height: 24),

                              if (reading.verse.isNotEmpty)
                                Stack(
                                  children: [
                                    Container(
                                      margin: const EdgeInsets.only(bottom: 20),
                                      padding: const EdgeInsets.fromLTRB(
                                        20,
                                        25,
                                        20,
                                        25,
                                      ),
                                      decoration: BoxDecoration(
                                        color: isDark
                                            ? Colors.grey[850]
                                            : const Color(0xFFF9F9F9),
                                        borderRadius: BorderRadius.circular(12),
                                        border: Border.all(
                                          color: isDark
                                              ? Colors.teal.withOpacity(0.3)
                                              : Colors.grey.shade300,
                                        ),
                                      ),
                                      child: Column(
                                        children: [
                                          SelectableText(
                                            reading.verse,
                                            textAlign: TextAlign.center,
                                            style: TextStyle(
                                              fontFamily: 'Georgia',
                                              fontStyle: FontStyle.italic,
                                              fontSize: _fontSize,
                                              color: verseColor,
                                              height: 1.6,
                                            ),
                                          ),
                                          if (reading.verseRef.isNotEmpty) ...[
                                            const SizedBox(height: 10),
                                            Align(
                                              alignment: Alignment.centerRight,
                                              child: InkWell(
                                                borderRadius:
                                                    BorderRadius.circular(8),
                                                onTap: () {
                                                  final reference =
                                                      _extractFirstBibleReference(
                                                        reading.verseRef,
                                                      );
                                                  if (reference.isNotEmpty) {
                                                    _openBibleReferenceSheet(
                                                      reference,
                                                      isDark,
                                                    );
                                                  }
                                                },
                                                child: Padding(
                                                  padding:
                                                      const EdgeInsets.symmetric(
                                                        horizontal: 6,
                                                        vertical: 2,
                                                      ),
                                                  child: Text(
                                                    reading.verseRef,
                                                    style: TextStyle(
                                                      fontWeight:
                                                          FontWeight.bold,
                                                      fontSize: _fontSize - 4,
                                                      color: isDark
                                                          ? AppTokens
                                                                .darkAccentBlue
                                                          : appColors!.accent,
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                    Positioned(
                                      top: 10,
                                      left: 10,
                                      child: Icon(
                                        Icons.format_quote,
                                        color: Colors.grey.withOpacity(0.2),
                                        size: 40,
                                      ),
                                    ),
                                  ],
                                ),

                              if (reading.egwRef.isNotEmpty)
                                Container(
                                  width: double.infinity,
                                  margin: const EdgeInsets.only(
                                    bottom: 24,
                                    left: 8,
                                    right: 8,
                                  ),
                                  child: Text(
                                    reading.egwRef,
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontStyle: FontStyle.italic,
                                      fontWeight: FontWeight.w600,
                                      color: isDark
                                          ? Colors.tealAccent
                                          : Colors.teal[800],
                                      fontSize: _fontSize - 2,
                                    ),
                                  ),
                                ),

                              ...List.generate(cleanParagraphs.length, (
                                paraIndex,
                              ) {
                                final paraText = cleanParagraphs[paraIndex];
                                final bool containsSearch =
                                    query.isNotEmpty &&
                                    SearchHighlightHelper.ranges(
                                      paraText,
                                      query,
                                      allowKeywordFallback:
                                          !hasPhraseMatchInReading,
                                    ).isNotEmpty;

                                if (containsSearch) {
                                  WidgetsBinding.instance.addPostFrameCallback((
                                    _,
                                  ) {
                                    final key = _paraKeys[paraIndex];
                                    if (key?.currentContext != null) {
                                      Scrollable.ensureVisible(
                                        key!.currentContext!,
                                        duration: const Duration(
                                          milliseconds: 600,
                                        ),
                                        curve: Curves.easeInOut,
                                        alignment: 0.3,
                                      );
                                    }
                                  });
                                }

                                return Padding(
                                  padding: const EdgeInsets.only(bottom: 18.0),
                                  child: Container(
                                    key: _paraKeys.putIfAbsent(
                                      paraIndex,
                                      () => GlobalKey(),
                                    ),
                                    child: SelectableText.rich(
                                      TextSpan(
                                        children: _buildRichText(
                                          paraText,
                                          query,
                                          paraIndex,
                                          textColor,
                                          isDark,
                                          allowKeywordFallback:
                                              !hasPhraseMatchInReading,
                                        ),
                                      ),
                                      textAlign: TextAlign.justify,
                                      style: TextStyle(
                                        fontSize: _fontSize,
                                        height: 1.8,
                                        color: textColor,
                                        fontFamily: 'Georgia',
                                      ),
                                      onSelectionChanged: (selection, cause) {
                                        _currentSelection = selection;
                                        _focusedParagraphIndex = paraIndex;
                                      },
                                      contextMenuBuilder:
                                          (context, editableTextState) {
                                            return AdaptiveTextSelectionToolbar(
                                              anchors: editableTextState
                                                  .contextMenuAnchors,
                                              children: [
                                                TextSelectionToolbarTextButton(
                                                  padding: const EdgeInsets.all(
                                                    12.0,
                                                  ),
                                                  onPressed: () =>
                                                      editableTextState
                                                          .copySelection(
                                                            SelectionChangedCause
                                                                .toolbar,
                                                          ),
                                                  child: const Icon(
                                                    Icons.copy,
                                                    size: 20,
                                                  ),
                                                ),
                                                _buildColorButton(
                                                  paraIndex,
                                                  "0xFF81C784",
                                                  Colors.green,
                                                  editableTextState,
                                                  paraText,
                                                ),
                                                _buildColorButton(
                                                  paraIndex,
                                                  AppHighlightTheme
                                                      .yellowStorageHex,
                                                  AppHighlightTheme
                                                      .yellowSwatch,
                                                  editableTextState,
                                                  paraText,
                                                ),
                                                _buildColorButton(
                                                  paraIndex,
                                                  AppHighlightTheme
                                                      .blueStorageHex,
                                                  AppHighlightTheme.blueSwatch,
                                                  editableTextState,
                                                  paraText,
                                                ),
                                                _buildColorButton(
                                                  paraIndex,
                                                  "0xFFF06292",
                                                  Colors.pink,
                                                  editableTextState,
                                                  paraText,
                                                ),
                                                _buildColorButton(
                                                  paraIndex,
                                                  "0xFF9575CD",
                                                  Colors.deepPurple,
                                                  editableTextState,
                                                  paraText,
                                                ),
                                                _buildColorButton(
                                                  paraIndex,
                                                  "0xFF4DB6AC",
                                                  Colors.teal,
                                                  editableTextState,
                                                  paraText,
                                                ),
                                                TextSelectionToolbarTextButton(
                                                  padding: const EdgeInsets.all(
                                                    12.0,
                                                  ),
                                                  onPressed: () {
                                                    _clearHighlightsForParagraph(
                                                      paraIndex,
                                                    );
                                                    editableTextState
                                                        .hideToolbar();
                                                  },
                                                  child: const Icon(
                                                    Icons.format_clear,
                                                    size: 20,
                                                    color: Colors.red,
                                                  ),
                                                ),
                                              ],
                                            );
                                          },
                                    ),
                                  ),
                                );
                              }),
                              const SizedBox(height: 20),
                              Divider(color: Colors.grey.withOpacity(0.3)),
                              const SizedBox(height: 20),
                              _buildBottomNavigation(
                                context,
                                index,
                                monthReadings.length,
                              ),
                              const SizedBox(height: 50),
                            ],
                          ),
                        ),
                      );
                    },
                  );
                },
              ),
              Positioned(
                right: 2,
                top: 0,
                bottom: 0,
                child: ValueListenableBuilder<double>(
                  valueListenable: _progressNotifier,
                  builder: (context, value, child) {
                    return Container(
                      width: 6,
                      margin: const EdgeInsets.symmetric(vertical: 4),
                      decoration: BoxDecoration(
                        color: isDark ? Colors.grey[800] : Colors.grey[300],
                        borderRadius: BorderRadius.circular(3),
                      ),
                      child: Align(
                        alignment: Alignment.topCenter,
                        child: FractionallySizedBox(
                          heightFactor: value <= 0.05 ? 0.05 : value,
                          widthFactor: 1.0,
                          child: Container(
                            decoration: BoxDecoration(
                              color: colorScheme.primary,
                              borderRadius: BorderRadius.circular(3),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  // ✅ HELPER: Bottom Navigation
  Widget _buildBottomNavigation(
    BuildContext context,
    int index,
    int totalLength,
  ) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        if (index > 0)
          OutlinedButton.icon(
            onPressed: () => _pageController?.previousPage(
              duration: const Duration(milliseconds: 300),
              curve: Curves.easeInOut,
            ),
            icon: const Icon(Icons.arrow_back_ios, size: 16),
            label: const Text("Previous"),
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(30),
              ),
            ),
          )
        else
          const SizedBox(width: 10),
        if (index < totalLength - 1)
          ElevatedButton.icon(
            onPressed: () => _pageController?.nextPage(
              duration: const Duration(milliseconds: 300),
              curve: Curves.easeInOut,
            ),
            icon: const Text("Next"),
            label: const Icon(Icons.arrow_forward_ios, size: 16),
            style: ElevatedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 25, vertical: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(30),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildColorButton(
    int index,
    String hex,
    Color color,
    EditableTextState state,
    String sourceText,
  ) {
    return InkWell(
      onTap: () {
        if (_currentSelection != null && _focusedParagraphIndex == index) {
          _addHighlight(index, _currentSelection!, hex, sourceText);
          state.hideToolbar();
        }
      },
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 8),
        width: 24,
        height: 24,
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
          border: Border.all(color: Colors.grey.shade300, width: 1),
        ),
      ),
    );
  }

  List<TextSpan> _buildRichText(
    String text,
    String? query,
    int paraIndex,
    Color? baseColor,
    bool isDark, {
    bool allowKeywordFallback = true,
  }) {
    List<Map<String, dynamic>> charStyles = List.generate(
      text.length,
      (index) => {
        'bgColor': null,
        'color': baseColor,
        'fontWeight': FontWeight.normal,
        'tapRef': null,
        'tapType': null,
      },
    );

    final citationColor = isDark ? Colors.tealAccent : Colors.teal[800];
    const citationWeight = FontWeight.w700;

    final resourceCitationRegex = ResourceLinkResolver.resourceCitationRegex;

    for (final match in resourceCitationRegex.allMatches(text)) {
      for (int i = match.start; i < match.end; i++) {
        charStyles[i]['color'] = citationColor;
        charStyles[i]['fontWeight'] = citationWeight;
        charStyles[i]['tapRef'] = (match.group(0) ?? '').trim();
        charStyles[i]['tapType'] = 'resource';
      }
    }

    for (final match in _bibleReferenceRegex.allMatches(text)) {
      final candidate = (match.group(1) ?? '').trim();
      final reference = _extractFirstBibleReference(candidate);
      if (reference.isEmpty) continue;
      final innerMatch = RegExp(
        RegExp.escape(reference),
        caseSensitive: false,
      ).firstMatch(candidate);
      final markStart = innerMatch == null
          ? match.start
          : match.start + innerMatch.start;
      final markEnd = innerMatch == null
          ? match.end
          : match.start + innerMatch.end;
      for (int i = markStart; i < markEnd && i < text.length; i++) {
        charStyles[i]['color'] = citationColor;
        charStyles[i]['fontWeight'] = citationWeight;
        charStyles[i]['tapRef'] = reference;
        charStyles[i]['tapType'] = 'bible';
      }
    }

    final bracketRegex = RegExp(r'\[.*?\]');
    for (final match in bracketRegex.allMatches(text)) {
      for (int i = match.start; i < match.end; i++) {
        charStyles[i]['color'] = citationColor;
        charStyles[i]['fontWeight'] = citationWeight;
      }
    }

    // 🖍️ User Highlights
    final myHighlights = _userHighlights.where(
      (h) =>
          h.bookId == widget.bookId &&
          h.month == widget.monthIndex &&
          h.day == _currentDay &&
          h.paragraphIndex == paraIndex,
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
        charStyles[i]['color'] = highlightStyle.foreground;
      }
    }

    // 🔍 Search Highlights
    if (query != null && query.isNotEmpty) {
      final searchStyle = AppHighlightTheme.search(
        isDark ? Brightness.dark : Brightness.light,
      );
      final ranges = SearchHighlightHelper.ranges(
        text,
        query,
        allowKeywordFallback: allowKeywordFallback,
      );
      for (final range in ranges) {
        for (int i = range.start; i < range.end && i < text.length; i++) {
          charStyles[i]['bgColor'] = searchStyle.background;
          charStyles[i]['color'] = searchStyle.foreground;
        }
      }
    }

    // 🎤 LIVE TTS WORD HIGHLIGHT
    bool isSpeakingThisPara =
        _showAudioPlayer && (_currentQueueIndex - 1 == paraIndex);

    if (isSpeakingThisPara) {
      int safeStart = _currentTtsWordStart.clamp(0, text.length);
      int safeEnd = _currentTtsWordEnd.clamp(0, text.length);

      for (int i = safeStart; i < safeEnd; i++) {
        charStyles[i]['bgColor'] = isDark
            ? Colors.orange.withOpacity(0.5)
            : Colors.orangeAccent.withOpacity(0.4);
      }
    }

    // 🏗️ Build Spans
    List<TextSpan> spans = [];
    if (text.isEmpty) return spans;

    int currentStart = 0;
    var currentStyle = charStyles[0];

    for (int i = 1; i < text.length; i++) {
      var style = charStyles[i];
      bool hasChanged =
          style['bgColor'] != currentStyle['bgColor'] ||
          style['color'] != currentStyle['color'] ||
          style['fontWeight'] != currentStyle['fontWeight'] ||
          style['tapRef'] != currentStyle['tapRef'] ||
          style['tapType'] != currentStyle['tapType'];

      if (hasChanged) {
        final String? tapRef = currentStyle['tapRef'] as String?;
        final String? tapType = currentStyle['tapType'] as String?;
        spans.add(
          TextSpan(
            text: text.substring(currentStart, i),
            style: TextStyle(
              backgroundColor: currentStyle['bgColor'],
              color: currentStyle['color'],
              fontWeight: currentStyle['fontWeight'],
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
        style: TextStyle(
          backgroundColor: currentStyle['bgColor'],
          color: currentStyle['color'],
          fontWeight: currentStyle['fontWeight'],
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
    if (type == 'resource') {
      final devotional = await ResourceLinkResolver.resolveDevotionalBook(
        reference,
      );
      if (!mounted) return;
      if (devotional != null) {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => DevotionalReaderScreen(
              bookId: devotional.id,
              bookTitle: devotional.title,
              coverImagePath: devotional.imagePath,
              monthIndex: widget.monthIndex,
              monthName: widget.monthName,
              initialDay: 1,
            ),
          ),
        ).then((_) {
          // The linked reading has been closed; this one is visible again.
          if (mounted) _saveDevotionalResumeResource(_currentDay);
        });
        return;
      }

      final egwBook = await ResourceLinkResolver.resolveEgwBook(reference);
      if (!mounted) return;
      if (egwBook != null) {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => EGWBookDetailScreen(bookMeta: egwBook),
          ),
        ).then((_) {
          // The linked book has been closed; this reading is visible again.
          if (mounted) _saveDevotionalResumeResource(_currentDay);
        });
        return;
      }

      showModernSnack(
        context,
        'This resource is not available in your library yet.',
        type: ModernFeedbackType.info,
      );
      return;
    }

    _openBibleReferenceSheet(reference, isDark);
  }

  List<String> _reflowText(String rawContent) {
    String cleanContent = rawContent
        .replaceAll(RegExp(r'<br\s*/?>'), '\n')
        .replaceAll(RegExp(r'</p>'), '\n\n')
        .replaceAll(RegExp(r'<[^>]*>'), '');

    cleanContent = cleanContent
        .replaceAll(RegExp(r'\[\d+\]'), '')
        .replaceAll(RegExp(r'\(\d+\)'), '')
        .replaceAllMapped(RegExp(r'\.(\d+)([A-Z])'), (match) {
          return '. ${match.group(2)}';
        })
        .replaceAllMapped(RegExp(r'(?<=[a-z])(\d+)([A-Z])'), (match) {
          return ' ${match.group(2)}';
        })
        .replaceAll(RegExp(r'\s+'), ' ');

    List<String> finalParagraphs = [];
    StringBuffer currentBuffer = StringBuffer();
    int sentenceCount = 0;
    RegExp sentenceSplit = RegExp(r'(?<=[.!?])\s+');
    List<String> allSentences = cleanContent.split(sentenceSplit);

    for (String sentence in allSentences) {
      String s = sentence.trim();
      if (s.isEmpty) continue;
      currentBuffer.write(s);
      currentBuffer.write(" ");
      sentenceCount++;
      if (sentenceCount >= 4) {
        finalParagraphs.add(currentBuffer.toString().trim());
        currentBuffer.clear();
        sentenceCount = 0;
      }
    }
    if (currentBuffer.isNotEmpty) {
      finalParagraphs.add(currentBuffer.toString().trim());
    }
    return finalParagraphs;
  }

  void _shareContent(dynamic reading, String bookTitle) {
    List<String> cleanParas = _reflowText(reading.content);
    String formattedContent = cleanParas.join("\n\n");
    final String textToShare =
        "*${reading.title}*\n${widget.monthName} ${reading.day} | $bookTitle\n\n\"${reading.verse}\"\n- ${reading.verseRef}\n\n$formattedContent";
    Share.share(AppShareInfo.withDownloadLink(textToShare));
  }
}

// ✅ NEW FULL SCREEN PLAYER WIDGET
// ✅ NEW FULL SCREEN PLAYER WIDGET
class FullScreenDevotionalPlayer extends StatelessWidget {
  final String bookTitle;
  final String coverImagePath;
  final String dailyTitle;
  final String dateString;
  final bool isPlaying;
  final double currentProgress;
  final Duration estimatedDuration;
  final double speechRate;
  final VoidCallback onPlayPause;
  final VoidCallback onStop;
  final Function(double) onChangeSpeed;
  final VoidCallback onClose;

  const FullScreenDevotionalPlayer({
    super.key,
    required this.bookTitle,
    required this.coverImagePath,
    required this.dailyTitle,
    required this.dateString,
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
          // ✅ ADDED: Stack to hold the drag handle and the close button
          Stack(
            alignment: Alignment.center,
            children: [
              Container(
                margin: const EdgeInsets.only(top: 15, bottom: 15),
                width: 50,
                height: 5,
                decoration: BoxDecoration(
                  color: Colors.grey[400],
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              Positioned(
                right: 16,
                top: 8,
                child: IconButton(
                  icon: const Icon(Icons.keyboard_arrow_down, size: 32),
                  color: Colors.grey,
                  onPressed: onClose, // Minimizes the window
                  tooltip: "Minimize",
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 40),
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(20),
                  boxShadow: const [
                    BoxShadow(
                      color: Colors.black26,
                      blurRadius: 20,
                      offset: Offset(0, 10),
                    ),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Image.asset(
                    coverImagePath,
                    fit: BoxFit.cover,
                    errorBuilder: (context, error, stackTrace) => Container(
                      color: Colors.grey,
                      child: const Icon(
                        Icons.book,
                        size: 50,
                        color: Colors.white,
                      ),
                    ),
                  ),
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
                  dailyTitle,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                    color: textColor,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  dateString,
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
                  valueColor: AlwaysStoppedAnimation<Color>(
                    Theme.of(context).primaryColor,
                  ),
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
