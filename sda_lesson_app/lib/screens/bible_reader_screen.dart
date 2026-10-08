import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'dart:async';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../services/app_share_info.dart';
import '../services/app_resume_state_service.dart';
import '../services/bible_api_service.dart';
import '../services/highlight_sync_service.dart';
import '../providers/bible_provider.dart';
import '../services/tts_voice_service.dart';
import '../services/bible_notes_service.dart';
import '../services/reading_streak_service.dart';
import '../widgets/bible_notes_sheet.dart';
import '../widgets/vertical_reading_progress_bar.dart';
import '../widgets/app_ui.dart';
import '../widgets/skeleton_loader.dart';
import '../theme/app_theme.dart';
import '../theme/app_colors.dart';
import '../utils/highlight_theme.dart';
import '../utils/search_highlight_helper.dart';

class BibleReaderScreen extends ConsumerStatefulWidget {
  final String chapterId;
  final String reference;
  final int? targetVerse;
  final BibleVersion version;
  final String? searchQuery;

  const BibleReaderScreen({
    super.key,
    required this.chapterId,
    required this.reference,
    this.targetVerse,
    this.version = BibleVersion.nkjv,
    this.searchQuery,
  });

  @override
  ConsumerState<BibleReaderScreen> createState() => _BibleReaderScreenState();
}

class _BibleReaderScreenState extends ConsumerState<BibleReaderScreen> {
  final BibleApiService _api = BibleApiService();
  late Future<List<Map<String, String>>> _versesFuture;
  final ItemPositionsListener _itemPositionsListener =
      ItemPositionsListener.create();
  final ItemScrollController _itemScrollController = ItemScrollController();
  final ValueNotifier<double> _readingProgressNotifier = ValueNotifier(0.0);
  final ValueNotifier<double> _ttsProgressNotifier = ValueNotifier(0.0);

  double _fontSize = 18.0;
  final Set<int> _selectedIndices = {};
  final Set<int> _persistedHighlights = {};
  List<Map<String, String>> _loadedVerses = [];
  List<BibleNote> _notes = [];

  late String _currentChapterId;
  late String _currentReference;
  int? _highlightedVerseIndex;
  bool _searchPhraseMatchInLoadedVerses = false;

  // ✅ AUDIO PLAYER VARIABLES
  final FlutterTts flutterTts = FlutterTts();
  bool _isSpeaking = false;
  bool _isPaused = false;
  double _speechRate = 0.5;
  bool _showAudioPlayer = false;

  // ✅ CACHED TEXT FOR AUDIO
  String _cachedAudioText = "";
  int _ttsWordStart = 0;

  Timer? _bibleProgressDebounce;
  int _bibleSavedVerseIndex = -1;

  static const String _bibleChapterKeyPrefix = 'last_read_bible_chapter_';
  static const String _bibleScrollKeyPrefix = 'last_read_bible_scroll_';
  static const String _bibleAtKeyPrefix = 'last_read_bible_at_';

  @override
  void initState() {
    super.initState();
    _currentChapterId = widget.chapterId;
    _currentReference = widget.reference;
    _recordReadingStreak(targetVerse: widget.targetVerse);

    if (widget.targetVerse != null) {
      _highlightedVerseIndex = widget.targetVerse! - 1;
    }

    _loadContent();
    _initTts();
    _itemPositionsListener.itemPositions.addListener(_onReadingPositionChanged);
    _loadBibleSavedVerseIndex();
  }

  @override
  void dispose() {
    _itemPositionsListener.itemPositions.removeListener(
      _onReadingPositionChanged,
    );
    _bibleProgressDebounce?.cancel();
    _readingProgressNotifier.dispose();
    _ttsProgressNotifier.dispose();
    flutterTts.stop(); // ✅ Stop audio on exit
    super.dispose();
  }

  // ✅ 1. INITIALIZE TTS ENGINE
  Future<void> _initTts() async {
    await TtsVoiceService.configureBestVoice(flutterTts, languageCode: "en-US");
    await flutterTts.setPitch(1.0);
    await flutterTts.setSpeechRate(_speechRate);

    await flutterTts
        .setIosAudioCategory(IosTextToSpeechAudioCategory.playback, [
          IosTextToSpeechAudioCategoryOptions.defaultToSpeaker,
          IosTextToSpeechAudioCategoryOptions.allowBluetooth,
          IosTextToSpeechAudioCategoryOptions.allowBluetoothA2DP,
        ], IosTextToSpeechAudioMode.defaultMode);

    flutterTts.setStartHandler(() {
      if (mounted) {
        setState(() {
          _isSpeaking = true;
          _isPaused = false;
        });
      }
    });

    flutterTts.setCompletionHandler(() {
      if (mounted) {
        setState(() {
          _isSpeaking = false;
          _isPaused = false;
          _ttsWordStart = 0;
        });
        _ttsProgressNotifier.value = 0.0;
      }
    });

    flutterTts.setErrorHandler((msg) {
      if (mounted) {
        setState(() {
          _isSpeaking = false;
          _isPaused = false;
        });
      }
    });

    flutterTts.setProgressHandler((text, start, end, word) {
      if (!mounted) return;
      setState(() => _ttsWordStart = start);
      _ttsProgressNotifier.value = _currentTtsProgress();
    });
  }

  double _currentTtsProgress() {
    if (_cachedAudioText.trim().isEmpty) return 0.0;
    return (_ttsWordStart / _cachedAudioText.length).clamp(0.0, 1.0);
  }

  Duration _estimatedAudioDuration() {
    final words = _cachedAudioText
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

  List<InlineSpan> _buildSearchHighlightedVerseSpans(
    String text,
    TextStyle baseStyle,
    bool isDark,
  ) {
    final query = widget.searchQuery?.trim() ?? '';
    final ranges = SearchHighlightHelper.ranges(
      text,
      query,
      allowKeywordFallback: !_searchPhraseMatchInLoadedVerses,
    );
    if (ranges.isEmpty) {
      return [TextSpan(text: text, style: baseStyle)];
    }

    final searchStyle = AppHighlightTheme.search(
      isDark ? Brightness.dark : Brightness.light,
    );
    final spans = <InlineSpan>[];
    var cursor = 0;

    for (final range in ranges) {
      if (range.start > cursor) {
        spans.add(
          TextSpan(text: text.substring(cursor, range.start), style: baseStyle),
        );
      }
      spans.add(
        TextSpan(
          text: text.substring(range.start, range.end),
          style: baseStyle.copyWith(
            backgroundColor: searchStyle.background,
            color: searchStyle.foreground,
            fontWeight: FontWeight.w800,
          ),
        ),
      );
      cursor = range.end;
    }

    if (cursor < text.length) {
      spans.add(TextSpan(text: text.substring(cursor), style: baseStyle));
    }
    return spans;
  }

  // ✅ CLEAN HTML/TEXT FOR TTS
  String _cleanTextForTts(String text) {
    return text
        .replaceAll(RegExp(r'<[^>]*>'), '') // Removes all HTML tags
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&amp;', ' and ')
        .replaceAll('&quot;', '"')
        .replaceAll('&#8217;', "'")
        .replaceAll('&#8220;', '"')
        .replaceAll('&#8221;', '"');
  }

  bool _isEnglishBibleVersion(BibleVersion version) {
    return version == BibleVersion.kjv || version == BibleVersion.nkjv;
  }

  String _highlightsKey(BibleVersion version) {
    return "bible_highlights_${version.name}_$_currentChapterId";
  }

  String _highlightResourceId(BibleVersion version) {
    return "${version.name}_$_currentChapterId";
  }

  Future<void> _loadPersistedHighlights(BibleVersion version) async {
    try {
      final stored = await HighlightSyncService.loadStringList(
        resourceType: 'bible',
        resourceId: _highlightResourceId(version),
        localKey: _highlightsKey(version),
      );
      final indices = stored.map(int.parse).toSet();
      if (!mounted) return;
      setState(() {
        _persistedHighlights
          ..clear()
          ..addAll(indices);
      });
    } catch (e) {
      debugPrint("Bible highlight load error: $e");
    }
  }

  Future<void> _savePersistedHighlights(BibleVersion version) async {
    try {
      final values = _persistedHighlights.map((i) => i.toString()).toList();
      await HighlightSyncService.saveStringList(
        resourceType: 'bible',
        resourceId: _highlightResourceId(version),
        values: values,
        localKey: _highlightsKey(version),
      );
    } catch (e) {
      debugPrint("Bible highlight save error: $e");
    }
  }

  Future<void> _togglePersistentHighlight(
    int verseIndex,
    BibleVersion version,
  ) async {
    setState(() {
      if (_persistedHighlights.contains(verseIndex)) {
        _persistedHighlights.remove(verseIndex);
      } else {
        _persistedHighlights.add(verseIndex);
      }
    });
    await _savePersistedHighlights(version);
  }

  Future<void> _loadNotes() async {
    try {
      final notes = await BibleNotesService.loadNotesForChapter(
        chapterId: _currentChapterId,
        reference: _currentReference,
      );
      if (!mounted) return;
      setState(() => _notes = notes);
    } catch (e) {
      debugPrint("Bible notes load error: $e");
    }
  }

  String _selectedReferenceLabel() {
    if (_selectedIndices.isEmpty || _loadedVerses.isEmpty) {
      return _currentReference;
    }
    final sorted = _selectedIndices.toList()..sort();
    final first = _loadedVerses[sorted.first]['number'] ?? '';
    final last = _loadedVerses[sorted.last]['number'] ?? first;
    final base = _currentReference.split(':').first;
    return first == last ? '$base:$first' : '$base:$first-$last';
  }

  String _selectedNoteSeed() {
    if (_selectedIndices.isEmpty || _loadedVerses.isEmpty) return '';
    final buffer = StringBuffer('${_selectedReferenceLabel()}\n\n');
    for (final index in (_selectedIndices.toList()..sort())) {
      final verse = _loadedVerses[index];
      final number = verse['number'] ?? '';
      final text = verse['text'] ?? '';
      buffer.writeln('$number. $text');
    }
    buffer.writeln();
    return buffer.toString();
  }

  Future<void> _showNotesSheet({String initialText = ''}) async {
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) => BibleNotesSheet(
        chapterId: _currentChapterId,
        reference: _currentReference,
        version: ref.read(bibleVersionProvider),
        initialTitle: initialText.isEmpty ? '' : _selectedReferenceLabel(),
        initialText: initialText,
      ),
    );
    await _loadNotes();
  }

  // ✅ PREPARE TEXT AND CACHE IT FOR TTS
  void _prepareAudioText() {
    if (_loadedVerses.isEmpty) return;
    StringBuffer buffer = StringBuffer();

    // Add Chapter Title to the start of the audio
    buffer.write("$_currentReference. ");

    // Add verses one by one
    for (var verse in _loadedVerses) {
      String text = verse['text'] ?? "";
      String clean = _cleanTextForTts(text); // Uses your existing cleaner
      buffer.write("$clean ");
    }

    _cachedAudioText = buffer.toString();
    _ttsWordStart = 0;
    _ttsProgressNotifier.value = 0.0;
  }

  // ✅ 2. DYNAMIC SPEAK FUNCTION (Now strictly unique)
  Future<void> _speak({bool isResume = false}) async {
    final currentVersion = ref.read(bibleVersionProvider);
    if (!_isEnglishBibleVersion(currentVersion)) return;

    if (_loadedVerses.isEmpty) _prepareAudioText();
    if (_cachedAudioText.isEmpty) return;

    await TtsVoiceService.configureBestVoice(flutterTts, languageCode: "en-US");

    setState(() {
      _isSpeaking = true;
      _isPaused = false;
      _showAudioPlayer = true;
    });

    await flutterTts.speak(_cachedAudioText);
  }

  // ✅ 3. UNIQUE STOP & PAUSE
  Future<void> _stop() async {
    await flutterTts.stop();
    if (mounted) {
      setState(() {
        _isSpeaking = false;
        _isPaused = false;
        _showAudioPlayer = false;
        _ttsWordStart = 0;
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
    if (_isSpeaking) {
      _stop();
      _speak(isResume: true);
    }
  }

  void _showFullScreenPlayer() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => ValueListenableBuilder<double>(
        valueListenable: _ttsProgressNotifier,
        builder: (context, progress, _) => FullScreenBiblePlayer(
          reference: _currentReference,
          versionLabel: ref.read(bibleVersionProvider).label,
          isPlaying: _isSpeaking && !_isPaused,
          currentProgress: progress,
          estimatedDuration: _estimatedAudioDuration(),
          speechRate: _speechRate,
          onPlayPause: () {
            if (_isSpeaking && !_isPaused) {
              _pause();
            } else {
              _speak(isResume: true);
            }
          },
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

  void _onReadingPositionChanged() {
    final positions = _itemPositionsListener.itemPositions.value;
    if (positions.isEmpty || _loadedVerses.isEmpty) return;
    int maxIndex = 0;
    for (final p in positions) {
      if (p.index > maxIndex) maxIndex = p.index;
    }
    final progress = ((maxIndex + 1) / _loadedVerses.length).clamp(0.0, 1.0);
    _readingProgressNotifier.value = progress;
    _recordReadingStreak(targetVerse: maxIndex + 1);
    _scheduleSaveBibleReadingProgress(maxIndex);
  }

  void _scheduleSaveBibleReadingProgress(int verseIndex) {
    _bibleProgressDebounce?.cancel();
    _bibleProgressDebounce = Timer(
      const Duration(milliseconds: 800),
      () => _saveBibleReadingProgress(verseIndex),
    );
  }

  Future<void> _saveBibleReadingProgress(int verseIndex) async {
    final prefs = await SharedPreferences.getInstance();
    await Future.wait([
      prefs.setString(_bibleChapterKeyPrefix, _currentChapterId),
      prefs.setInt(_bibleScrollKeyPrefix + _currentChapterId, verseIndex),
      prefs.setInt(_bibleAtKeyPrefix, DateTime.now().millisecondsSinceEpoch),
    ]);
    unawaited(_saveBibleResumeResource(targetVerse: verseIndex + 1));
  }

  Future<void> _loadBibleSavedVerseIndex() async {
    final prefs = await SharedPreferences.getInstance();
    final savedIndex = prefs.getInt(_bibleScrollKeyPrefix + _currentChapterId);
    if (savedIndex != null && savedIndex >= 0) {
      _bibleSavedVerseIndex = savedIndex;
    }
  }

  Future<void> _restoreBibleReadingProgress() async {
    final prefs = await SharedPreferences.getInstance();
    final savedIndex = prefs.getInt(_bibleScrollKeyPrefix + _currentChapterId);
    if (savedIndex == null || savedIndex < 0 || _loadedVerses.isEmpty) return;
    if (savedIndex >= _loadedVerses.length) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _itemScrollController.jumpTo(index: savedIndex);
    });
  }

  List<Map<String, String>> _dedupeVerses(List<Map<String, String>> verses) {
    final seenNumbers = <String>{};
    final unique = <Map<String, String>>[];

    for (final verse in verses) {
      final number = (verse['number'] ?? '').trim();
      final text = (verse['text'] ?? '').trim();
      final key = number.isEmpty ? '$text-${unique.length}' : number;

      if (seenNumbers.add(key)) {
        unique.add(verse);
      }
    }

    return unique;
  }

  void _loadContent() {
    if (_isSpeaking || _isPaused) _stop(); // Stop audio if chapter changes
    _readingProgressNotifier.value = 0.0;
    _recordReadingStreak(
      targetVerse: _highlightedVerseIndex == null
          ? null
          : _highlightedVerseIndex! + 1,
    );

    // ✅ 1. Get the version from the state provider (for manual changes on this screen)
    final currentVersion = ref.read(bibleVersionProvider);

    // ✅ 2. Logic: If the provider is set to default (KJV/NKJV) but the widget
    // was opened with a specific version (like Swahili), use the widget version.
    final BibleVersion versionToUse =
        (currentVersion == BibleVersion.nkjv ||
            currentVersion == BibleVersion.kjv)
        ? widget.version
        : currentVersion;

    // ✅ 3. Update the provider to match so the UI shows the correct label
    Future.microtask(() {
      if (ref.read(bibleVersionProvider) != versionToUse) {
        ref.read(bibleVersionProvider.notifier).state = versionToUse;
      }
    });

    _versesFuture = _api.fetchChapterVerses(
      _currentChapterId,
      version: versionToUse,
    );
    _loadPersistedHighlights(versionToUse);
    _loadNotes();
  }

  // ... (Navigation Helpers and Sheets remain unchanged) ...
  void _showQuickNavigationSheet() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) => DraggableScrollableSheet(
        initialChildSize: 0.9,
        minChildSize: 0.5,
        maxChildSize: 0.95,
        expand: false,
        builder: (context, scrollController) {
          return _QuickNavContent(
            api: _api,
            version: ref.read(bibleVersionProvider),
            onVerseSelected: (bookId, bookName, chapterNum, verseNum) {
              Navigator.pop(context);
              setState(() {
                _currentChapterId = "$bookId.$chapterNum";
                _currentReference = "$bookName $chapterNum";
                _selectedIndices.clear();
                _highlightedVerseIndex = (verseNum - 1);
                _recordReadingStreak(targetVerse: verseNum);
                _loadContent();
              });
            },
          );
        },
      ),
    );
  }

  void _recordReadingStreak({int? targetVerse}) {
    final currentVersion = ref.read(bibleVersionProvider);
    final reference = targetVerse == null
        ? _currentReference
        : '$_currentReference:$targetVerse';
    ReadingStreakService.recordReadInBackground(
      source: 'bible',
      resourceId: _currentChapterId,
      title: reference,
      subtitle: currentVersion.label,
      coverImage: 'assets/Images/bible.png',
      payload: {
        'chapterId': _currentChapterId,
        'reference': _currentReference,
        'targetVerse': targetVerse,
        'version': currentVersion.name,
      },
    );
    unawaited(_saveBibleResumeResource(targetVerse: targetVerse));
  }

  Future<void> _saveBibleResumeResource({int? targetVerse}) {
    final currentVersion = ref.read(bibleVersionProvider);
    return AppResumeStateService.saveResource(
      AppResumeResource(
        type: 'bible',
        tabIndex: 1,
        payload: {
          'chapterId': _currentChapterId,
          'reference': _currentReference,
          if (targetVerse != null) 'targetVerse': targetVerse,
          'version': currentVersion.name,
        },
        savedAt: DateTime.now(),
      ),
    ).catchError((_) {});
  }

  void _showVersionSheet(BuildContext context) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Theme.of(context).cardColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) {
        return _BibleVersionSheetBody(
          currentVersion: ref.read(bibleVersionProvider),
          accentColor: Theme.of(context).extension<AppColors>()?.accent,
          cardColor: Theme.of(context).cardColor,
          onVersionSelected: (version) {
            ref.read(bibleVersionProvider.notifier).state = version;
            Navigator.pop(context);
          },
        );
      },
    );
  }

  void _copySelectedVerses() {
    if (_selectedIndices.isEmpty || _loadedVerses.isEmpty) return;
    final sortedIndices = _selectedIndices.toList()..sort();
    StringBuffer buffer = StringBuffer();
    String firstVerseNum = _loadedVerses[sortedIndices.first]['number'] ?? "";
    String lastVerseNum = _loadedVerses[sortedIndices.last]['number'] ?? "";
    String refString = _currentReference.split(':')[0];
    if (sortedIndices.length > 1) {
      refString = "$refString:$firstVerseNum-$lastVerseNum";
    } else {
      refString = "$refString:$firstVerseNum";
    }
    final currentVersion = ref.read(bibleVersionProvider);
    refString = "$refString (${currentVersion.label})";
    for (int index in sortedIndices) {
      final verse = _loadedVerses[index];
      buffer.write("[${verse['number']}] ${verse['text']}\n");
    }
    buffer.write("\n$refString");
    buffer.write("\n\n${AppShareInfo.appLinkLine}");
    Clipboard.setData(ClipboardData(text: buffer.toString()));
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text("Copied selection"),
        duration: Duration(seconds: 1),
      ),
    );
    setState(() {
      _selectedIndices.clear();
    });
  }

  Future<void> _updateReferenceTitle(BibleVersion version) async {
    final parts = _currentChapterId.split('.');
    if (parts.length < 2) return;
    final bookId = parts[0];
    final chapterNum = parts[1];
    final books = await _api.fetchBooks(version: version);
    final match = books.firstWhere(
      (b) => b['id'] == bookId,
      orElse: () => {'name': _currentReference.split(' ')[0]},
    );
    if (mounted) {
      setState(() {
        _currentReference = "${match['name']} $chapterNum";
      });
    }
  }

  // ✅ BUILD AUDIO CONTROL PANEL (Bottom Sheet)
  Widget _buildAudioControlPanel(bool isDark) {
    if (!_showAudioPlayer) return const SizedBox.shrink();

    final appColors = Theme.of(context).extension<AppColors>();
    final bgColor = isDark ? Colors.grey[900] : Colors.white;
    final textColor = isDark ? Colors.white : Colors.black87;

    return ValueListenableBuilder<double>(
      valueListenable: _ttsProgressNotifier,
      builder: (context, progress, _) => GestureDetector(
        onTap: _showFullScreenPlayer,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 20),
          decoration: BoxDecoration(
            color: bgColor,
            border: Border(
              top: BorderSide(color: Colors.grey.withValues(alpha: 0.3)),
            ),
            boxShadow: const [
              BoxShadow(
                color: Colors.black12,
                blurRadius: 4,
                offset: Offset(0, -2),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      "Reading: $_currentReference",
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 12,
                        color: textColor,
                      ),
                    ),
                  ),
                  Text(
                    '${_formatDuration(Duration(seconds: (_estimatedAudioDuration().inSeconds * progress).round()))} / ${_formatDuration(_estimatedAudioDuration())}',
                    style: TextStyle(
                      fontSize: 11,
                      color: textColor.withValues(alpha: 0.68),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close, size: 20),
                    onPressed: _stop,
                  ),
                ],
              ),
              LinearProgressIndicator(
                value: progress,
                minHeight: 3,
                backgroundColor: textColor.withValues(alpha: 0.12),
                valueColor: AlwaysStoppedAnimation<Color>(appColors!.accent),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  DropdownButton<double>(
                    value: _speechRate,
                    underline: Container(),
                    icon: const Icon(Icons.speed, size: 18),
                    items: [0.3, 0.5, 0.75, 1.0]
                        .map(
                          (rate) => DropdownMenuItem(
                            value: rate,
                            child: Text("${(rate * 2).toStringAsFixed(1)}x"),
                          ),
                        )
                        .toList(),
                    onChanged: (val) {
                      if (val != null) _changeSpeed(val);
                    },
                  ),
                  const SizedBox(width: 20),

                  IconButton(
                    icon: const Icon(Icons.replay),
                    onPressed: () {
                      _stop();
                      _speak();
                    },
                  ),

                  CircleAvatar(
                    radius: 24,
                    backgroundColor: appColors!.accent,
                    child: IconButton(
                      icon: Icon(
                        _isSpeaking && !_isPaused
                            ? Icons.pause
                            : Icons.play_arrow,
                      ),
                      color: Colors.white,
                      onPressed: () {
                        if (_isSpeaking && !_isPaused) {
                          _pause();
                        } else {
                          _speak(isResume: true);
                        }
                      },
                    ),
                  ),
                  const SizedBox(width: 20),

                  IconButton(
                    icon: const Icon(Icons.stop),
                    color: Colors.red,
                    onPressed: _stop,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<BibleVersion>(bibleVersionProvider, (previous, next) {
      if (previous != next) {
        if (!_isEnglishBibleVersion(next) &&
            (_showAudioPlayer || _isSpeaking || _isPaused)) {
          _stop();
        }
        setState(() {
          _selectedIndices.clear();
          _loadContent();
        });
        _updateReferenceTitle(next);
      }
    });

    final appColors = Theme.of(context).extension<AppColors>();
    final currentVersion = ref.watch(bibleVersionProvider);
    final showTts = _isEnglishBibleVersion(currentVersion);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final backgroundColor = isDark ? const Color(0xFF121212) : Colors.white;
    final textColor = isDark ? Colors.white : Colors.black;
    final verseNumberColor = AppTokens.interactiveBlue(
      Theme.of(context).brightness,
    );
    final selectionColor = isDark
        ? Colors.orange.withValues(alpha: 0.3)
        : const Color(0xFFFFE0B2);
    final targetVerseColor = isDark
        ? Colors.lightBlue.withValues(alpha: 0.24)
        : Colors.lightBlue.withValues(alpha: 0.22);
    final bool hasSelection = _selectedIndices.isNotEmpty;

    return Scaffold(
      backgroundColor: backgroundColor,
      appBar: buildStandardAppBar(
        context: context,
        backgroundColor: appColors!.accent,
        foregroundColor: Colors.white,
        centerTitle: true,
        title: hasSelection
            ? Text(
                "${_selectedIndices.length} Selected",
                style: const TextStyle(fontSize: 18, color: Colors.white),
              )
            : const Text("Bible", style: TextStyle(color: Colors.white)),
        bottom: hasSelection
            ? null
            : PreferredSize(
                preferredSize: const Size.fromHeight(50),
                child: InkWell(
                  onTap: _showQuickNavigationSheet,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(56, 0, 56, 8),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Flexible(
                              child: Text(
                                _currentReference,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.bold,
                                  height: 1.15,
                                ),
                              ),
                            ),
                            const SizedBox(width: 4),
                            const Icon(
                              Icons.arrow_drop_down,
                              color: Colors.white70,
                              size: 18,
                            ),
                          ],
                        ),
                        Text(
                          currentVersion.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w300,
                            color: Colors.white70,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
        leading: hasSelection
            ? IconButton(
                icon: const Icon(Icons.close),
                onPressed: () => setState(() => _selectedIndices.clear()),
              )
            : BackButton(onPressed: () => Navigator.pop(context)),
        actions: [
          if (!hasSelection && showTts)
            IconButton(
              icon: const Icon(Icons.headphones),
              tooltip: "Listen",
              onPressed: () {
                if (_showAudioPlayer) {
                  _stop();
                } else {
                  _prepareAudioText();
                  setState(() {
                    _showAudioPlayer = true;
                  });
                }
              },
            ),
          if (!hasSelection)
            IconButton(
              icon: Badge(
                isLabelVisible: _notes.isNotEmpty,
                label: Text(_notes.length.toString()),
                child: const Icon(Icons.note_alt_outlined),
              ),
              tooltip: "Notes",
              onPressed: _showNotesSheet,
            ),
          if (hasSelection)
            IconButton(
              icon: const Icon(Icons.note_add_outlined),
              tooltip: "Add note",
              onPressed: () =>
                  _showNotesSheet(initialText: _selectedNoteSeed()),
            ),
          if (hasSelection)
            IconButton(
              icon: const Icon(Icons.copy),
              onPressed: _copySelectedVerses,
            ),
          IconButton(
            icon: const Icon(Icons.translate),
            tooltip: "Switch Version",
            onPressed: () => _showVersionSheet(context),
          ),
          IconButton(
            icon: const Icon(Icons.text_fields),
            tooltip: "Adjust Text Size",
            onPressed: () =>
                setState(() => _fontSize = _fontSize == 18.0 ? 22.0 : 18.0),
          ),
        ],
      ),
      // ✅ ATTACH AUDIO PANEL
      bottomSheet: _showAudioPlayer && showTts
          ? _buildAudioControlPanel(isDark)
          : null,

      body: FutureBuilder<List<Map<String, String>>>(
        future: _versesFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const AppSkeletonLoader(
              layout: SkeletonLayout.reader,
              itemCount: 12,
            );
          }
          if (snapshot.hasError || !snapshot.hasData) {
            return Center(
              child: Text(
                "Error loading content.",
                style: TextStyle(color: textColor),
              ),
            );
          }

          _loadedVerses = _dedupeVerses(snapshot.data!);
          if (_loadedVerses.isEmpty) {
            return const Center(child: Text("No Verses Found"));
          }
          _searchPhraseMatchInLoadedVerses =
              (widget.searchQuery?.trim().isNotEmpty ?? false) &&
              _loadedVerses.any(
                (verse) => SearchHighlightHelper.hasPhraseMatch(
                  verse['text'] ?? '',
                  widget.searchQuery!,
                ),
              );

          int safeScrollIndex = 0;
          if (_highlightedVerseIndex != null) {
            safeScrollIndex = _highlightedVerseIndex!.clamp(
              0,
              _loadedVerses.length - 1,
            );
          } else if (_bibleSavedVerseIndex >= 0 &&
              _bibleSavedVerseIndex < _loadedVerses.length) {
            safeScrollIndex = _bibleSavedVerseIndex;
          }

          return Stack(
            children: [
              ScrollablePositionedList.builder(
                // ✅ Add padding for audio player
                padding: _showAudioPlayer && showTts
                    ? const EdgeInsets.fromLTRB(16, 8, 16, 130)
                    : const EdgeInsets.fromLTRB(16, 8, 16, 80),
                itemScrollController: _itemScrollController,
                itemCount: _loadedVerses.length,
                itemPositionsListener: _itemPositionsListener,
                initialScrollIndex: safeScrollIndex,
                itemBuilder: (context, index) {
                  final verse = _loadedVerses[index];
                  final verseNum = verse['number'] ?? "0";
                  final verseText = verse['text'] ?? "";

                  final isSelected = _selectedIndices.contains(index);
                  final isTarget = _highlightedVerseIndex == index;
                  final isPersistedHighlighted = _persistedHighlights.contains(
                    index,
                  );
                  final persistedHighlightStyle =
                      AppHighlightTheme.savedTextHighlight(
                        AppHighlightTheme.yellowSwatch,
                        isDark ? Brightness.dark : Brightness.light,
                      );
                  final highlightColor = persistedHighlightStyle.background;
                  final highlightedTextColor = isPersistedHighlighted
                      ? persistedHighlightStyle.foreground
                      : textColor;
                  final highlightedVerseNumberColor = isPersistedHighlighted
                      ? persistedHighlightStyle.foreground
                      : verseNumberColor;
                  final bgColor = isSelected
                      ? selectionColor
                      : (isTarget
                            ? targetVerseColor
                            : (isPersistedHighlighted
                                  ? highlightColor
                                  : Colors.transparent));
                  final Border? verseBorder = isSelected
                      ? Border.all(color: Colors.orange, width: 1.5)
                      : (isTarget
                            ? Border.all(
                                color: AppTokens.interactiveBlueBorder(
                                  Theme.of(context).brightness,
                                ),
                                width: 1,
                              )
                            : (isPersistedHighlighted
                                  ? Border.all(
                                      color: persistedHighlightStyle.border,
                                      width: 1.2,
                                    )
                                  : null));
                  final verseTextStyle = TextStyle(
                    fontSize: _fontSize,
                    color: highlightedTextColor,
                    height: 1.45,
                    fontFamily: "Serif",
                  );

                  return GestureDetector(
                    key: ValueKey('bible-verse-$verseNum'),
                    onTap: () => setState(() {
                      if (isSelected) {
                        _selectedIndices.remove(index);
                      } else {
                        _selectedIndices.add(index);
                      }
                    }),
                    onLongPress: () =>
                        _togglePersistentHighlight(index, currentVersion),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 300),
                      margin: const EdgeInsets.only(bottom: 5),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: bgColor,
                        borderRadius: BorderRadius.circular(8),
                        border: verseBorder,
                      ),
                      child: RichText(
                        text: TextSpan(
                          style: verseTextStyle,
                          children: [
                            WidgetSpan(
                              child: Transform.translate(
                                offset: const Offset(0, -4),
                                child: Text(
                                  "$verseNum ",
                                  style: TextStyle(
                                    fontSize: _fontSize * 0.6,
                                    color: highlightedVerseNumberColor,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                            ),
                            ..._buildSearchHighlightedVerseSpans(
                              verseText,
                              verseTextStyle,
                              isDark,
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
              Positioned(
                right: 2,
                top: 0,
                bottom: 0,
                child: ValueListenableBuilder<double>(
                  valueListenable: _readingProgressNotifier,
                  builder: (context, progress, _) {
                    return VerticalReadingProgressBar(
                      progress: progress,
                      color: Theme.of(context).colorScheme.primary,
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
}

class FullScreenBiblePlayer extends StatelessWidget {
  final String reference;
  final String versionLabel;
  final bool isPlaying;
  final double currentProgress;
  final Duration estimatedDuration;
  final double speechRate;
  final VoidCallback onPlayPause;
  final VoidCallback onStop;
  final Function(double) onChangeSpeed;
  final VoidCallback onClose;

  const FullScreenBiblePlayer({
    super.key,
    required this.reference,
    required this.versionLabel,
    required this.isPlaying,
    required this.currentProgress,
    required this.estimatedDuration,
    required this.speechRate,
    required this.onPlayPause,
    required this.onStop,
    required this.onChangeSpeed,
    required this.onClose,
  });

  static String _formatDuration(Duration duration) {
    final minutes = duration.inMinutes.remainder(60).toString();
    final seconds = duration.inSeconds.remainder(60).toString().padLeft(2, '0');
    final hours = duration.inHours;
    return hours > 0 ? '$hours:$minutes:$seconds' : '$minutes:$seconds';
  }

  @override
  Widget build(BuildContext context) {
    final appColors = Theme.of(context).extension<AppColors>();
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final elapsed = Duration(
      seconds: (estimatedDuration.inSeconds * currentProgress).round(),
    );

    return Container(
      height: MediaQuery.of(context).size.height * 0.88,
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
          child: Column(
            children: [
              Container(
                width: 48,
                height: 5,
                decoration: BoxDecoration(
                  color: colorScheme.outlineVariant,
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
              Align(
                alignment: Alignment.centerRight,
                child: IconButton(
                  tooltip: 'Minimize',
                  onPressed: onClose,
                  icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 32),
                ),
              ),
              const Spacer(),
              Container(
                width: 132,
                height: 132,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(
                    colors: [appColors!.accent, appColors.accent],
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: appColors.accent.withValues(alpha: 0.28),
                      blurRadius: 28,
                      offset: const Offset(0, 12),
                    ),
                  ],
                ),
                child: const Icon(
                  Icons.menu_book_rounded,
                  color: Colors.white,
                  size: 62,
                ),
              ),
              const SizedBox(height: 28),
              Text(
                reference,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: colorScheme.onSurface,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                versionLabel,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 28),
              LinearProgressIndicator(
                value: currentProgress,
                minHeight: 8,
                borderRadius: BorderRadius.circular(99),
                backgroundColor: colorScheme.surfaceContainerHighest,
                valueColor: AlwaysStoppedAnimation<Color>(colorScheme.primary),
              ),
              const SizedBox(height: 10),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    _formatDuration(elapsed),
                    style: TextStyle(color: colorScheme.onSurfaceVariant),
                  ),
                  Text(
                    _formatDuration(estimatedDuration),
                    style: TextStyle(color: colorScheme.onSurfaceVariant),
                  ),
                ],
              ),
              const SizedBox(height: 24),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  DropdownButton<double>(
                    value: speechRate,
                    underline: const SizedBox.shrink(),
                    icon: const Icon(Icons.speed_rounded),
                    items: [0.3, 0.5, 0.75, 1.0]
                        .map(
                          (rate) => DropdownMenuItem(
                            value: rate,
                            child: Text('${(rate * 2).toStringAsFixed(1)}x'),
                          ),
                        )
                        .toList(),
                    onChanged: (value) {
                      if (value != null) onChangeSpeed(value);
                    },
                  ),
                  const SizedBox(width: 28),
                  SizedBox(
                    width: 76,
                    height: 76,
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        shape: const CircleBorder(),
                        backgroundColor: colorScheme.primary,
                        foregroundColor: colorScheme.onPrimary,
                      ),
                      onPressed: onPlayPause,
                      child: Icon(
                        isPlaying
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded,
                        size: 42,
                      ),
                    ),
                  ),
                  const SizedBox(width: 28),
                  IconButton.filledTonal(
                    tooltip: 'Stop',
                    onPressed: onStop,
                    icon: const Icon(Icons.stop_rounded),
                  ),
                ],
              ),
              const Spacer(),
            ],
          ),
        ),
      ),
    );
  }
}

// ... (Keep _QuickNavContent class below exactly as it was)
class _QuickNavContent extends StatefulWidget {
  final BibleApiService api;
  final BibleVersion version;
  final Function(String id, String name, int chapter, int verse)
  onVerseSelected;
  const _QuickNavContent({
    required this.api,
    required this.version,
    required this.onVerseSelected,
  });
  @override
  State<_QuickNavContent> createState() => _QuickNavContentState();
}

class _QuickNavContentState extends State<_QuickNavContent> {
  int _mode = 0;
  Map<String, dynamic>? _selectedBook;
  int? _selectedChapter;
  late Future<List<dynamic>> _booksFuture;
  int _verseCountForChapter = 0;
  bool _isLoadingVerses = false;

  @override
  void initState() {
    super.initState();
    _booksFuture = widget.api.fetchBooks(version: widget.version);
  }

  Future<void> _fetchVerseCount(String bookId, int chapter) async {
    setState(() => _isLoadingVerses = true);
    try {
      final verses = await widget.api.fetchChapterVerses(
        "$bookId.$chapter",
        version: widget.version,
      );
      if (mounted) {
        setState(() {
          _verseCountForChapter = verses.length;
          _isLoadingVerses = false;
          _mode = 2;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _isLoadingVerses = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final appColors = Theme.of(context).extension<AppColors>();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    String title = "Select Book";
    if (_mode == 1) title = "${_selectedBook!['name']}";
    if (_mode == 2) title = "${_selectedBook!['name']} $_selectedChapter";
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(16.0),
          child: Row(
            children: [
              if (_mode > 0)
                IconButton(
                  icon: const Icon(Icons.arrow_back),
                  onPressed: () => setState(() => _mode--),
                ),
              Text(
                title,
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const Spacer(),
              IconButton(
                icon: const Icon(Icons.close),
                onPressed: () => Navigator.pop(context),
              ),
            ],
          ),
        ),
        if (_isLoadingVerses) LinearProgressIndicator(color: appColors!.accent),
        const Divider(height: 1),
        Expanded(child: _buildBody(isDark)),
      ],
    );
  }

  Widget _buildBody(bool isDark) {
    if (_mode == 0) return _buildBookList(isDark);
    if (_mode == 1) {
      return _buildGrid(
        isDark,
        count: _selectedBook!['chapters'] ?? 150,
        isChapters: true,
      );
    }
    return _buildGrid(isDark, count: _verseCountForChapter, isChapters: false);
  }

  Widget _buildBookList(bool isDark) {
    return FutureBuilder<List<dynamic>>(
      future: _booksFuture,
      builder: (context, snapshot) {
        if (!snapshot.hasData) {
          return const AppSkeletonLoader(
            layout: SkeletonLayout.reader,
            itemCount: 10,
          );
        }
        final books = snapshot.data!;
        return ListView.builder(
          itemCount: books.length,
          itemBuilder: (context, index) {
            final book = books[index];
            return ListTile(
              title: Text(
                book['name'],
                style: const TextStyle(fontWeight: FontWeight.w500),
              ),
              trailing: const Icon(Icons.chevron_right, color: Colors.grey),
              onTap: () => setState(() {
                _selectedBook = book;
                _mode = 1;
              }),
            );
          },
        );
      },
    );
  }

  Widget _buildGrid(
    bool isDark, {
    required int count,
    required bool isChapters,
  }) {
    return GridView.builder(
      padding: const EdgeInsets.all(16),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 5,
        childAspectRatio: 1.0,
        crossAxisSpacing: 10,
        mainAxisSpacing: 10,
      ),
      itemCount: count,
      itemBuilder: (context, index) {
        final number = index + 1;
        return InkWell(
          onTap: () {
            if (isChapters) {
              _selectedChapter = number;
              _fetchVerseCount(_selectedBook!['id'], number);
            } else {
              widget.onVerseSelected(
                _selectedBook!['id'],
                _selectedBook!['name'],
                _selectedChapter!,
                number,
              );
            }
          },
          borderRadius: BorderRadius.circular(8),
          child: Container(
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: isDark ? Colors.grey[800] : Colors.grey[200],
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              "$number",
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
          ),
        );
      },
    );
  }
}

class _BibleVersionSheetBody extends StatefulWidget {
  final BibleVersion currentVersion;
  final Color? accentColor;
  final Color cardColor;
  final void Function(BibleVersion) onVersionSelected;

  const _BibleVersionSheetBody({
    required this.currentVersion,
    required this.accentColor,
    required this.cardColor,
    required this.onVersionSelected,
  });

  @override
  State<_BibleVersionSheetBody> createState() => _BibleVersionSheetBodyState();
}

class _BibleVersionSheetBodyState extends State<_BibleVersionSheetBody> {
  String _searchQuery = '';
  bool _showScrollHint = true;

  @override
  Widget build(BuildContext context) {
    final sortedVersions = [...BibleVersion.values]
      ..sort((a, b) => a.label.compareTo(b.label));
    final filteredVersions = _searchQuery.isEmpty
        ? sortedVersions
        : sortedVersions
              .where(
                (v) =>
                    v.label.toLowerCase().contains(_searchQuery.toLowerCase()),
              )
              .toList();
    final scrollController = ScrollController();
    scrollController.addListener(() {
      final atBottom =
          scrollController.position.pixels >=
          scrollController.position.maxScrollExtent - 30;
      if (_showScrollHint != !atBottom) {
        setState(() => _showScrollHint = !atBottom);
      }
    });

    return Container(
      padding: const EdgeInsets.symmetric(vertical: 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Padding(
            padding: EdgeInsets.only(bottom: 10),
            child: Text(
              "Select Bible Version",
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: TextField(
              onChanged: (val) => setState(() => _searchQuery = val),
              style: TextStyle(
                fontSize: 14,
                color: Theme.of(context).colorScheme.onSurface,
              ),
              decoration: InputDecoration(
                hintText: "Search versions...",
                hintStyle: TextStyle(
                  color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.4),
                  fontSize: 14,
                ),
                prefixIcon: const Icon(Icons.search, size: 20),
                prefixIconColor: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.6),
                filled: true,
                fillColor: Theme.of(context).colorScheme.surfaceContainerHighest,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ),
          const SizedBox(height: 4),
          const Divider(),
          Expanded(
            child: Stack(
              children: [
                ListView(
                  controller: scrollController,
                  children: filteredVersions.map((version) {
                    final isSelected = widget.currentVersion == version;
                    return ListTile(
                      title: Text(
                        version.label,
                        style: TextStyle(
                          fontWeight: isSelected
                              ? FontWeight.bold
                              : FontWeight.normal,
                          color: isSelected ? widget.accentColor : null,
                        ),
                      ),
                      subtitle: Text(
                        version == BibleVersion.kjv
                            ? "Standard English"
                            : "Offline Translation",
                        style: const TextStyle(fontSize: 12),
                      ),
                      trailing: isSelected
                          ? Icon(Icons.check_circle, color: widget.accentColor)
                          : null,
                      onTap: () => widget.onVersionSelected(version),
                    );
                  }).toList(),
                ),
                if (_showScrollHint && filteredVersions.length > 6)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: Container(
                      padding: const EdgeInsets.only(top: 20, bottom: 8),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            widget.cardColor.withValues(alpha: 0.0),
                            widget.cardColor,
                          ],
                        ),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: const [
                          Icon(
                            Icons.keyboard_arrow_down,
                            size: 20,
                            color: Colors.grey,
                          ),
                          SizedBox(width: 4),
                          Text(
                            "Scroll for more",
                            style: TextStyle(color: Colors.grey, fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
