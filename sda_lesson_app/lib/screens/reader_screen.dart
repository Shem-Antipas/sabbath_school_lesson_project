import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:flutter_widget_from_html/flutter_widget_from_html.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sda_lesson_app/models/lesson_content.dart' as reader;
import 'package:sda_lesson_app/providers/data_providers.dart';
import 'package:sda_lesson_app/utils/bible_reference_parser.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import 'lesson_list_screen.dart';
import 'bible_reader_screen.dart';
import 'original_lesson_layout_screen.dart';
import '../services/bible_api_service.dart';
import '../services/app_share_info.dart';
import '../services/app_resume_state_service.dart';
import '../services/sync_service.dart';
import '../widgets/skeleton_loader.dart';
import '../widgets/vertical_reading_progress_bar.dart';
import '../services/tts_voice_service.dart';
import '../widgets/app_ui.dart';
import '../theme/app_theme.dart';
import '../theme/app_colors.dart';
import '../theme/app_transitions.dart';
import '../services/highlight_sync_service.dart';
import '../services/reading_streak_service.dart';
import '../utils/highlight_theme.dart';
// --- STATE PROVIDERS ---

final textSizeProvider = StateProvider<double>((ref) => 18.0);

final specificDayContentProvider =
    FutureProvider.family<reader.LessonContent, String>((
      ref,
      lessonIndex,
    ) async {
      // ✅ 1. Watch the language toggle
      final lang = ref.watch(languageProvider);

      bool isSpecialType(String id) {
        final lower = id.toLowerCase();
        return lower.contains('alive-in-jesus') ||
            lower.contains('aij') ||
            lower.contains('-cc') ||
            lower.contains('cornerstone') ||
            lower.contains('-cq') ||
            lower.contains('collegiate') ||
            lower.contains('-rt') ||
            lower.contains('real-time') ||
            lower.contains('realtime') ||
            lower.contains('-pp') ||
            lower.contains('powerpoints') ||
            lower.contains('-jr') ||
            lower.contains('junior') ||
            lower.contains('teens') ||
            lower.contains('-primary') ||
            lower.contains('primary') ||
            lower.contains('-pr') ||
            lower.contains('-kd') ||
            lower.contains('kindergarten') ||
            lower.contains('-kg') ||
            lower.contains('-bg') ||
            lower.contains('beginner') ||
            lower.contains('beginners') ||
            lower.contains('inverse') ||
            lower.contains('inv') ||
            lower.contains('yaq') ||
            lower.contains('teacher-guide');
      }

      try {
        final directory = await getApplicationDocumentsDirectory();
        final safeId = lessonIndex.replaceAll('/', '_');
        final fileName = "lesson_v2_${lang}_$safeId.json";
        final file = File('${directory.path}/$fileName');

        if (await file.exists()) {
          final jsonString = await file.readAsString();
          final cachedContent = reader.LessonContent.fromJson(
            json.decode(jsonString),
          );
          if (_hasReadableSpecificLessonContent(cachedContent)) {
            return cachedContent;
          }
        }
      } catch (e) {
        debugPrint("Cache read error: $e");
      }

      reader.LessonContent? legacyCachedContent;
      try {
        final directory = await getApplicationDocumentsDirectory();
        final safeId = lessonIndex.replaceAll('/', '_');
        final legacyFile = File('${directory.path}/${lang}_$safeId.json');
        if (await legacyFile.exists()) {
          final jsonString = await legacyFile.readAsString();
          final parsed = reader.LessonContent.fromJson(json.decode(jsonString));
          if (_hasReadableSpecificLessonContent(parsed)) {
            legacyCachedContent = parsed;
          }
        }
      } catch (_) {}

      // ✅ 2. Pass the language to the fetcher
      late final reader.LessonContent content;
      try {
        content = isSpecialType(lessonIndex)
            ? await ref.read(youthApiProvider).fetchLessonContent(lessonIndex)
            : await ref
                  .read(apiProvider)
                  .fetchLessonContent(lessonIndex, language: lang);
      } catch (e) {
        if (legacyCachedContent != null) return legacyCachedContent;
        rethrow;
      }

      try {
        final directory = await getApplicationDocumentsDirectory();
        final safeId = lessonIndex.replaceAll('/', '_');
        final fileName = "lesson_v2_${lang}_$safeId.json";
        final file = File('${directory.path}/$fileName');
        await file.writeAsString(jsonEncode(content.toJson()));
      } catch (e) {
        debugPrint("Cache write error: $e");
      }

      return content;
    });

bool _hasReadableSpecificLessonContent(reader.LessonContent content) {
  final rootContent = content.content?.trim();
  if (rootContent != null && rootContent.isNotEmpty) return true;

  final days = content.days ?? const <reader.Day>[];
  if (days.any((day) => day.content.trim().isNotEmpty)) return true;

  final pdf = content.pdf?.trim();
  return pdf != null && pdf.isNotEmpty;
}

class ReaderScreen extends ConsumerStatefulWidget {
  final String lessonIndex;
  final String lessonTitle;
  final String? initialHighlightedText;
  final String? heroTag;

  const ReaderScreen({
    super.key,
    required this.lessonIndex,
    required this.lessonTitle,
    this.initialHighlightedText,
    this.heroTag,
  });

  @override
  ConsumerState<ReaderScreen> createState() => _ReaderScreenState();
}

class _ReaderScreenState extends ConsumerState<ReaderScreen> {
  final ScrollController _scrollController = ScrollController();
  final GlobalKey _focusedLessonTargetKey = GlobalKey();
  Offset? _swipeStartOffset;
  final ValueNotifier<double> _readingProgressNotifier = ValueNotifier(0.0);
  final ValueNotifier<double> _ttsProgressNotifier = ValueNotifier(0.0);
  String? _lastProgressKey;
  String? _selectedLessonText;
  String? _focusedLessonHighlightText;
  List<String> _lessonHighlights = <String>[];
  int? _highlightedDayIndex;
  String? _lastRecordedStreakCover;
  Timer? _resumeSaveDebounce;
  double? _pendingRestoreScrollOffset;
  bool _resumeStateReady = false;
  bool _pendingFocusedLessonScroll = false;
  int _focusedLessonScrollAttempts = 0;

  // ✅ AUDIO PLAYER VARIABLES
  final FlutterTts flutterTts = FlutterTts();
  bool _isSpeaking = false;
  bool _isPaused = false;
  double _speechRate = 0.5;
  bool _showAudioPlayer = false;

  // ✅ PROGRESS TRACKING
  String _cachedAudioText = "";
  int _currentWordStart = 0;
  int _currentWordEnd = 0;
  int _totalTextLength = 1;

  @override
  void initState() {
    super.initState();
    _recordReadingStreak();
    _focusedLessonHighlightText = widget.initialHighlightedText?.trim();
    _pendingFocusedLessonScroll =
        _focusedLessonHighlightText != null &&
        _focusedLessonHighlightText!.isNotEmpty;
    _initTts();
    _loadLessonHighlights();
    _loadHighlightedDay();
    _loadSavedReaderPosition();
    _scrollController.addListener(_updateReadingProgress);
  }

  @override
  void dispose() {
    _scrollController.removeListener(_updateReadingProgress);
    _resumeSaveDebounce?.cancel();
    _saveReaderResumeState();
    _scrollController.dispose();
    _readingProgressNotifier.dispose();
    _ttsProgressNotifier.dispose();
    flutterTts.stop();
    super.dispose();
  }

  void _updateReadingProgress() {
    if (!_scrollController.hasClients) return;
    final max = _scrollController.position.maxScrollExtent;
    final offset = _scrollController.offset.clamp(0.0, max);
    final progress = max <= 0 ? 1.0 : (offset / max);
    _readingProgressNotifier.value = progress.clamp(0.0, 1.0);
    _scheduleSaveReaderResumeState();
  }

  Future<void> _loadSavedReaderPosition() async {
    try {
      final saved = await AppResumeStateService.loadReader();
      if (!mounted) return;
      if (saved?.lessonIndex == widget.lessonIndex && saved!.scrollOffset > 0) {
        _pendingRestoreScrollOffset = saved.scrollOffset;
        _restorePendingScrollPosition();
      }
    } catch (_) {
      // Ignore unreadable resume state and continue with the current lesson.
    }

    if (!mounted) return;
    _resumeStateReady = true;
    _saveReaderResumeState();
  }

  void _restorePendingScrollPosition([int attempt = 0]) {
    final target = _pendingRestoreScrollOffset;
    if (target == null || target <= 0) return;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _pendingRestoreScrollOffset == null) return;
      if (!_scrollController.hasClients) {
        if (attempt < 20) {
          Future<void>.delayed(
            const Duration(milliseconds: 80),
            () => _restorePendingScrollPosition(attempt + 1),
          );
        }
        return;
      }

      final max = _scrollController.position.maxScrollExtent;
      if (max <= 0 && attempt < 20) {
        Future<void>.delayed(
          const Duration(milliseconds: 80),
          () => _restorePendingScrollPosition(attempt + 1),
        );
        return;
      }

      _scrollController.jumpTo(target.clamp(0.0, max));
      _pendingRestoreScrollOffset = null;
      _updateReadingProgress();
    });
  }

  void _scheduleSaveReaderResumeState() {
    if (!_resumeStateReady || _pendingRestoreScrollOffset != null) return;
    _resumeSaveDebounce?.cancel();
    _resumeSaveDebounce = Timer(
      const Duration(milliseconds: 600),
      _saveReaderResumeState,
    );
  }

  void _saveReaderResumeState() {
    if (!_resumeStateReady || _pendingRestoreScrollOffset != null) return;
    unawaited(
      AppResumeStateService.saveReader(
        lessonIndex: widget.lessonIndex,
        lessonTitle: widget.lessonTitle,
        scrollOffset: _currentScrollOffset(),
      ).catchError((_) {}),
    );
    unawaited(
      AppResumeStateService.saveResource(
        AppResumeResource(
          type: 'lesson',
          tabIndex: 1,
          payload: {
            'lessonIndex': widget.lessonIndex,
            'lessonTitle': widget.lessonTitle,
            'scrollOffset': _currentScrollOffset(),
          },
          savedAt: DateTime.now(),
        ),
      ).catchError((_) {}),
    );
  }

  double _currentScrollOffset() {
    if (!_scrollController.hasClients) return 0;
    return _scrollController.offset;
  }

  void _recordReadingStreak({String? coverImage}) {
    final normalizedCover = (coverImage ?? 'assets/Images/lesson.png').trim();
    if (_lastRecordedStreakCover == normalizedCover) return;
    _lastRecordedStreakCover = normalizedCover;
    ReadingStreakService.recordReadInBackground(
      source: 'lesson',
      resourceId: widget.lessonIndex,
      title: widget.lessonTitle,
      coverImage: normalizedCover,
      payload: {
        'lessonIndex': widget.lessonIndex,
        'lessonTitle': widget.lessonTitle,
        'coverImage': normalizedCover,
      },
    );
  }

  void _resetReadingProgress() {
    _readingProgressNotifier.value = 0.0;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _updateReadingProgress();
    });
  }

  void _resetReadingProgressIfNeeded(String key) {
    if (_lastProgressKey == key) return;
    _lastProgressKey = key;
    _resetReadingProgress();
  }

  String _highlightedDayStorageKey() {
    final segments = widget.lessonIndex.split('/').where((e) => e.isNotEmpty);
    final normalized = segments.toList();
    if (normalized.length >= 4 &&
        RegExp(r'^\d{1,2}$').hasMatch(normalized.last)) {
      normalized.removeLast();
    }
    return 'highlighted_day_${normalized.join('/')}';
  }

  Future<void> _loadHighlightedDay() async {
    final value = await _getHighlightedDay();
    if (!mounted) return;
    setState(() {
      _highlightedDayIndex = value;
    });
  }

  Future<void> _setHighlightedDay(int index) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_highlightedDayStorageKey(), '$index');
      if (!mounted) return;
      setState(() {
        _highlightedDayIndex = index;
      });
    } catch (e) {
      debugPrint("Highlight save error: $e");
    }
  }

  Future<int?> _getHighlightedDay() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_highlightedDayStorageKey());
      return raw == null ? null : int.tryParse(raw);
    } catch (e) {
      debugPrint("Highlight load error: $e");
      return null;
    }
  }

  String _lessonHighlightStorageKey() {
    final lang = ref.read(languageProvider);
    return 'lesson_text_highlights_${lang}_${widget.lessonIndex}';
  }

  Future<void> _loadLessonHighlights() async {
    try {
      final saved = await HighlightSyncService.loadStringList(
        resourceType: 'lesson',
        resourceId: _lessonHighlightStorageKey(),
        localKey: _lessonHighlightStorageKey(),
      );
      if (!mounted) return;
      setState(() {
        _lessonHighlights = saved
            .map((e) => e.trim())
            .where((e) => e.length >= 3)
            .toSet()
            .toList();
      });
    } catch (e) {
      debugPrint("Lesson highlight load error: $e");
    }
  }

  Future<void> _saveLessonHighlights() async {
    try {
      await HighlightSyncService.saveStringList(
        resourceType: 'lesson',
        resourceId: _lessonHighlightStorageKey(),
        values: _lessonHighlights,
        localKey: _lessonHighlightStorageKey(),
      );
    } catch (e) {
      debugPrint("Lesson highlight save error: $e");
    }
  }

  void _captureSelectedLessonText(dynamic selectedContent) {
    String? selected;
    try {
      selected = selectedContent?.plainText?.toString();
    } catch (_) {
      selected = null;
    }
    selected ??= selectedContent?.toString();
    if (selected != null && selected.startsWith('Instance of')) {
      selected = null;
    }
    selected = selected
        ?.replaceAll('\u00A0', ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (!mounted) return;
    setState(() {
      _selectedLessonText = (selected != null && selected.length >= 3)
          ? selected
          : null;
    });
  }

  Future<void> _addLessonHighlight(String rawSelection) async {
    final normalized = rawSelection
        .replaceAll('\u00A0', ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (normalized.length < 3) return;

    final exists = _lessonHighlights.any(
      (h) => h.toLowerCase() == normalized.toLowerCase(),
    );
    if (exists) return;

    setState(() {
      _lessonHighlights = [..._lessonHighlights, normalized];
      _selectedLessonText = null;
    });
    await _saveLessonHighlights();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text("Text highlighted"),
        duration: Duration(milliseconds: 900),
      ),
    );
  }

  Future<void> _clearLessonHighlights() async {
    setState(() => _lessonHighlights = <String>[]);
    await _saveLessonHighlights();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text("Highlights cleared"),
        duration: Duration(milliseconds: 900),
      ),
    );
  }

  Future<void> _removeLessonHighlightAt(int index) async {
    if (index < 0 || index >= _lessonHighlights.length) return;
    setState(() {
      _lessonHighlights.removeAt(index);
    });
    await _saveLessonHighlights();
  }

  void _focusLessonHighlight(String text) {
    final cleaned = text.trim();
    if (cleaned.isEmpty) return;
    setState(() {
      _focusedLessonHighlightText = cleaned;
      _pendingFocusedLessonScroll = true;
      _focusedLessonScrollAttempts = 0;
    });
  }

  void _showLessonHighlightManager() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    showAppBottomSheet(
      context: context,
      builder: (context) {
        if (_lessonHighlights.isEmpty) {
          return const SafeArea(
            child: SizedBox(
              height: 280,
              child: AppEmptyState(
                icon: Icons.highlight_outlined,
                title: "No Highlights Yet",
                subtitle:
                    "Select text in the lesson, then tap Highlight to save it here.",
                compact: true,
              ),
            ),
          );
        }

        return SafeArea(
          child: SizedBox(
            height: MediaQuery.of(context).size.height * 0.55,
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
                    itemCount: _lessonHighlights.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (context, index) {
                      final text = _lessonHighlights[index];
                      return ListTile(
                        onTap: () {
                          Navigator.pop(context);
                          _focusLessonHighlight(text);
                        },
                        leading: Icon(
                          Icons.highlight,
                          color: isDark
                              ? Colors.amberAccent
                              : Colors.orange.shade700,
                        ),
                        title: Text(
                          text,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: IconButton(
                          icon: const Icon(Icons.delete_outline),
                          tooltip: "Remove highlight",
                          onPressed: () => _removeLessonHighlightAt(index),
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
                      onPressed: _lessonHighlights.isEmpty
                          ? null
                          : () async {
                              await _clearLessonHighlights();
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

  String _replaceOutsideHtmlTags(
    String input,
    RegExp matcher,
    String Function(Match) replacementBuilder,
  ) {
    final matches = matcher.allMatches(input).toList();
    if (matches.isEmpty) return input;

    final out = StringBuffer();
    int cursor = 0;
    bool changed = false;

    for (final match in matches) {
      if (match.start < cursor) continue;
      final insideTag =
          input.lastIndexOf('<', match.start) >
          input.lastIndexOf('>', match.start);
      if (insideTag) continue;

      out.write(input.substring(cursor, match.start));
      out.write(replacementBuilder(match));
      cursor = match.end;
      changed = true;
    }

    if (!changed) return input;
    if (cursor < input.length) {
      out.write(input.substring(cursor));
    }
    return out.toString();
  }

  String _replaceFirstOutsideHtmlTags(
    String input,
    RegExp matcher,
    String Function(Match) replacementBuilder,
  ) {
    for (final match in matcher.allMatches(input)) {
      final insideTag =
          input.lastIndexOf('<', match.start) >
          input.lastIndexOf('>', match.start);
      if (insideTag) continue;

      final out = StringBuffer();
      out.write(input.substring(0, match.start));
      out.write(replacementBuilder(match));
      out.write(input.substring(match.end));
      return out.toString();
    }
    return input;
  }

  String _applyLessonHighlightsToHtml(String rawHtml, bool isDark) {
    if (_lessonHighlights.isEmpty || rawHtml.trim().isEmpty) return rawHtml;

    String result = rawHtml;
    final highlights = [..._lessonHighlights]
      ..sort((a, b) => b.length.compareTo(a.length));

    for (final h in highlights) {
      final target = h.trim();
      if (target.length < 3) continue;
      final regex = _lessonHighlightPattern(target);
      result = _replaceOutsideHtmlTags(result, regex, (match) {
        final matchedText = match.group(0) ?? target;
        final markStyle = AppHighlightTheme.lessonMarkStyle(
          isDark ? Brightness.dark : Brightness.light,
        );
        return '<span class="adult-lesson-highlight" style="$markStyle">$matchedText</span>';
      });
    }
    return result;
  }

  RegExp _lessonHighlightPattern(String rawSelection) {
    final normalized = rawSelection.trim().replaceAll(RegExp(r'\s+'), ' ');
    final words = normalized
        .split(' ')
        .map((part) => part.trim())
        .where((part) => part.isNotEmpty)
        .toList();
    if (words.isEmpty) {
      return RegExp(RegExp.escape(normalized), caseSensitive: false);
    }

    final separator = r'(?:\s|&nbsp;|&#160;|<br\s*/?>|<[^>]*>|&#?\w+;)+';
    final escaped = words.map(RegExp.escape).join(separator);
    return RegExp(escaped, caseSensitive: false, dotAll: true);
  }

  String _injectFocusedLessonScrollTarget(String html) {
    final text = _focusedLessonHighlightText?.trim();
    if (text == null || text.length < 3 || html.trim().isEmpty) return html;

    final regex = RegExp(RegExp.escape(text), caseSensitive: false);
    return _replaceFirstOutsideHtmlTags(html, regex, (match) {
      final matchedText = match.group(0) ?? text;
      return '<lesson-scroll-target></lesson-scroll-target>$matchedText';
    });
  }

  void _scheduleFocusedLessonHighlightScroll() {
    if (!_pendingFocusedLessonScroll) return;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_pendingFocusedLessonScroll) return;

      final context = _focusedLessonTargetKey.currentContext;
      if (context == null) {
        if (_focusedLessonScrollAttempts < 20) {
          _focusedLessonScrollAttempts++;
          Future<void>.delayed(
            const Duration(milliseconds: 80),
            _scheduleFocusedLessonHighlightScroll,
          );
        } else {
          _pendingFocusedLessonScroll = false;
        }
        return;
      }

      Scrollable.ensureVisible(
        context,
        duration: const Duration(milliseconds: 420),
        curve: Curves.easeInOut,
        alignment: 0.18,
      );
      _pendingFocusedLessonScroll = false;
    });
  }

  void _showHighlightDaySheet(
    List<reader.Day> daysList,
    int activeIndex,
  ) async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final appColors = Theme.of(context).extension<AppColors>();
    final selectedColor = isDark
        ? appColors!.accent.withValues(alpha: 0.14)
        : Colors.lightBlue.withValues(alpha: 0.14);
    final highlighted = _highlightedDayIndex ?? await _getHighlightedDay();
    if (!mounted) return;

    showAppBottomSheet(
      context: context,
      builder: (context) {
        return SafeArea(
          child: ListView.separated(
            shrinkWrap: true,
            itemCount: daysList.length,
            separatorBuilder: (_, __) => const Divider(height: 1),
            itemBuilder: (context, index) {
              final day = daysList[index];
              final isActive = index == activeIndex;
              final isHighlighted = highlighted == index;
              return ListTile(
                selected: isHighlighted,
                selectedTileColor: selectedColor,
                leading: CircleAvatar(
                  radius: 16,
                  backgroundColor: isHighlighted
                      ? AppTokens.interactiveBlueStrong(
                          Theme.of(context).brightness,
                        )
                      : Colors.grey.shade300,
                  child: Text(
                    "${index + 1}",
                    style: TextStyle(
                      color: isHighlighted ? Colors.white : Colors.black87,
                      fontWeight: FontWeight.bold,
                      fontSize: 12,
                    ),
                  ),
                ),
                title: Text(
                  day.title,
                  style: TextStyle(
                    fontWeight: isActive ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
                subtitle: _buildDayMetaText(day, index, daysList.length).isEmpty
                    ? null
                    : Text(_buildDayMetaText(day, index, daysList.length)),
                trailing: isHighlighted
                    ? Icon(
                        Icons.star,
                        color: AppTokens.interactiveBlue(
                          Theme.of(context).brightness,
                        ),
                      )
                    : const Icon(Icons.star_border),
                onTap: () async {
                  await _setHighlightedDay(index);
                  if (context.mounted) Navigator.pop(context);
                },
              );
            },
          ),
        );
      },
    );
  }

  // ✅ INITIALIZE TTS ENGINE
  Future<void> _initTts() async {
    await TtsVoiceService.configureBestVoice(flutterTts, languageCode: "en-US");
    await flutterTts.setPitch(1.0);
    await flutterTts.setSpeechRate(_speechRate);

    await flutterTts
        .setIosAudioCategory(IosTextToSpeechAudioCategory.playback, [
          IosTextToSpeechAudioCategoryOptions.defaultToSpeaker,
          IosTextToSpeechAudioCategoryOptions.allowBluetooth,
          IosTextToSpeechAudioCategoryOptions.allowBluetoothA2DP,
          IosTextToSpeechAudioCategoryOptions.mixWithOthers,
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
          _currentWordStart = 0;
        });
        _ttsProgressNotifier.value = 1.0;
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

    flutterTts.setProgressHandler((
      String text,
      int start,
      int end,
      String word,
    ) {
      if (mounted) {
        setState(() {
          _currentWordStart = start;
          _currentWordEnd = end;
        });
        _ttsProgressNotifier.value = _currentTtsProgress();
      }
    });
  }

  double _currentTtsProgress() {
    if (_totalTextLength <= 0) return 0.0;
    return (_currentWordStart / _totalTextLength).clamp(0.0, 1.0);
  }

  Duration _estimatedAudioDuration() {
    final words = RegExp(r'\S+').allMatches(_cachedAudioText).length;
    if (words == 0) return Duration.zero;

    final normalizedRate = (_speechRate / 0.5).clamp(0.55, 2.5);
    final wordsPerMinute = 155 * normalizedRate;
    final seconds = (words / wordsPerMinute * 60).round().clamp(1, 86400);
    return Duration(seconds: seconds);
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

    return temp;
  }

  // ✅ 1. PREPARE AUDIO
  void _prepareAudioPanel(reader.Day activeDay, String? content) {
    if (_showAudioPlayer) {
      setState(() => _showAudioPlayer = false);
      return;
    }

    String textToRead = content ?? activeDay.content;
    if (textToRead.isEmpty) return;

    String cleanText = _cleanHtmlForTts(textToRead);
    String fullAudio = "${activeDay.title}. \n\n $cleanText";

    setState(() {
      _cachedAudioText = fullAudio;
      _totalTextLength = fullAudio.length;
      _currentWordStart = 0;
      _showAudioPlayer = true;
      _isSpeaking = false;
      _isPaused = false;
    });
    _ttsProgressNotifier.value = 0.0;
  }

  // ✅ 2. TOGGLE PLAY
  Future<void> _togglePlay() async {
    if (_cachedAudioText.isEmpty) return;

    if (_isSpeaking && !_isPaused) {
      await _pause();
    } else {
      if (mounted) {
        setState(() {
          _isSpeaking = true;
          _isPaused = false;
        });
      }
      await flutterTts.speak(_cachedAudioText);
    }
  }

  Future<void> _stop() async {
    await flutterTts.stop();
    if (mounted) {
      setState(() {
        _isSpeaking = false;
        _isPaused = false;
        _showAudioPlayer = false;
        _currentWordStart = 0;
      });
    }
    _ttsProgressNotifier.value = 0.0;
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
      flutterTts.stop();
      flutterTts.speak(_cachedAudioText);
    }
  }

  // ✅ 3. SHOW FULL SCREEN PLAYER (Updated with Day Switcher)
  void _showFullScreenPlayer(
    reader.Day activeDay,
    String? coverImage,
    List<reader.Day> allDays,
    int activeIndex,
  ) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => FullScreenLessonPlayer(
        lessonTitle: widget.lessonTitle,
        dayTitle: activeDay.title,
        coverImage: coverImage, // ✅ Uses Week's Cover Image
        daysList: allDays, // ✅ Pass list of days
        activeIndex: activeIndex, // ✅ Current active day index
        isPlaying: _isSpeaking && !_isPaused,
        progressListenable: _ttsProgressNotifier,
        estimatedDuration: _estimatedAudioDuration(),
        speechRate: _speechRate,
        onPlayPause: () {
          _togglePlay();
          Navigator.pop(context);
          _showFullScreenPlayer(activeDay, coverImage, allDays, activeIndex);
        },
        onStop: () {
          _stop();
          Navigator.pop(context);
        },
        onChangeSpeed: (val) {
          _changeSpeed(val);
          Navigator.pop(context);
          _showFullScreenPlayer(activeDay, coverImage, allDays, activeIndex);
        },
        onDaySelected: (index) {
          // ✅ Switch Day Logic
          Navigator.pop(context); // Close player
          _stop(); // Stop audio
          _navigateToDay(context, allDays, index); // Navigate
        },
        onClose: () => Navigator.pop(context),
      ),
    );
  }

  // --- MINI PLAYER WIDGET ---
  Widget _buildMiniPlayer(
    bool isDark,
    reader.Day activeDay,
    String? coverImage,
    List<reader.Day> allDays,
    int activeIndex,
  ) {
    if (!_showAudioPlayer) return const SizedBox.shrink();

    final colorScheme = Theme.of(context).colorScheme;
    final estimatedDuration = _estimatedAudioDuration();

    return GestureDetector(
      onTap: () => _showFullScreenPlayer(
        activeDay,
        coverImage,
        allDays,
        activeIndex,
      ), // Expand
      child: Container(
        margin: const EdgeInsets.fromLTRB(12, 0, 12, 10),
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
        decoration: BoxDecoration(
          color: colorScheme.surface,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: colorScheme.outline.withOpacity(0.12)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(isDark ? 0.35 : 0.12),
              blurRadius: 20,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ValueListenableBuilder<double>(
              valueListenable: _ttsProgressNotifier,
              builder: (context, progress, _) {
                return ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: LinearProgressIndicator(
                    value: progress,
                    minHeight: 4,
                    backgroundColor: colorScheme.primary.withOpacity(0.12),
                    valueColor: AlwaysStoppedAnimation<Color>(
                      colorScheme.primary,
                    ),
                  ),
                );
              },
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: (coverImage != null && coverImage.isNotEmpty)
                      ? Image.network(
                          coverImage,
                          width: 48,
                          height: 58,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => _fallbackCover(),
                        )
                      : _fallbackCover(),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        activeDay.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 15,
                          color: colorScheme.onSurface,
                        ),
                      ),
                      const SizedBox(height: 4),
                      ValueListenableBuilder<double>(
                        valueListenable: _ttsProgressNotifier,
                        builder: (context, progress, _) {
                          final elapsed = Duration(
                            seconds: (estimatedDuration.inSeconds * progress)
                                .round(),
                          );
                          return Text(
                            _isPaused
                                ? "Paused • ${FullScreenLessonPlayer.formatDuration(elapsed)} / ${FullScreenLessonPlayer.formatDuration(estimatedDuration)}"
                                : "Lesson audio • ${FullScreenLessonPlayer.formatDuration(elapsed)} / ${FullScreenLessonPlayer.formatDuration(estimatedDuration)}",
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              color: colorScheme.onSurface.withOpacity(0.65),
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),
                IconButton.filledTonal(
                  icon: Icon(
                    _isSpeaking && !_isPaused
                        ? Icons.pause_rounded
                        : Icons.play_arrow_rounded,
                  ),
                  iconSize: 26,
                  style: IconButton.styleFrom(
                    foregroundColor: colorScheme.primary,
                    backgroundColor: colorScheme.primary.withOpacity(0.12),
                  ),
                  onPressed: _togglePlay,
                ),
                IconButton(
                  icon: const Icon(Icons.close_rounded),
                  color: colorScheme.onSurface.withOpacity(0.62),
                  tooltip: "Close audio player",
                  onPressed: _stop,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _fallbackCover() {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      width: 48,
      height: 58,
      decoration: BoxDecoration(
        color: colorScheme.primary.withOpacity(0.12),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Icon(Icons.graphic_eq_rounded, color: colorScheme.primary),
    );
  }

  // --- NAVIGATION LOGIC ---
  void _navigateToDay(
    BuildContext context,
    List<reader.Day> daysList,
    int targetIndex,
  ) {
    final reader.Day targetDay = daysList[targetIndex];
    final List<String> rawSegments = widget.lessonIndex
        .split('/')
        .where((s) => s.trim().isNotEmpty)
        .toList();
    if (rawSegments.length < 3) return;

    final List<String> baseSegments = rawSegments.take(3).toList();
    final String currentToken = rawSegments.last;
    final String daySegment = _resolveDaySegment(
      targetDay,
      preferLike: currentToken,
    );
    final String nextLessonIndex = [...baseSegments, daySegment].join('/');
    unawaited(
      AppResumeStateService.saveReader(
        lessonIndex: nextLessonIndex,
        lessonTitle: widget.lessonTitle,
        scrollOffset: 0,
      ).catchError((_) {}),
    );
    unawaited(
      AppResumeStateService.saveResource(
        AppResumeResource(
          type: 'lesson',
          tabIndex: 1,
          payload: {
            'lessonIndex': nextLessonIndex,
            'lessonTitle': widget.lessonTitle,
            'scrollOffset': 0,
          },
          savedAt: DateTime.now(),
        ),
      ).catchError((_) {}),
    );

    Navigator.pushReplacement(
      context,
      PageRouteBuilder(
        pageBuilder: (_, __, ___) => ReaderScreen(
          lessonIndex: nextLessonIndex,
          lessonTitle: widget.lessonTitle,
        ),
        transitionDuration: Duration.zero,
        reverseTransitionDuration: Duration.zero,
      ),
    );
  }

  void _handleHorizontalDaySwipe(
    DragEndDetails details,
    List<reader.Day> daysList,
    int activeIndex,
  ) {
    final velocity = details.primaryVelocity ?? 0;
    if (velocity.abs() < 120) return;

    if (velocity < 0 && activeIndex < daysList.length - 1) {
      _stop();
      _navigateToDay(context, daysList, activeIndex + 1);
      return;
    }
    if (velocity > 0 && activeIndex > 0) {
      _stop();
      _navigateToDay(context, daysList, activeIndex - 1);
    }
  }

  String _resolveDaySegment(reader.Day day, {String? preferLike}) {
    final bool preferNumeric = int.tryParse((preferLike ?? '').trim()) != null;

    final id = day.id.trim();
    if (id.isNotEmpty) {
      final idParts = id.split('/').where((s) => s.trim().isNotEmpty).toList();
      final idCandidate = idParts.isNotEmpty ? idParts.last : id;
      if (preferNumeric) {
        final idNum = int.tryParse(idCandidate);
        if (idNum != null) {
          final targetLen = (preferLike ?? '').trim().length;
          if (targetLen > 1) {
            return idNum.toString().padLeft(targetLen, '0');
          }
          return idCandidate;
        }
      }
      if (idCandidate.isNotEmpty) {
        return idCandidate;
      }
    }

    final index = day.index.trim();
    if (index.isNotEmpty) {
      if (preferNumeric) {
        final idxNum = int.tryParse(index);
        if (idxNum != null) {
          final targetLen = (preferLike ?? '').trim().length;
          if (targetLen > 1) {
            return idxNum.toString().padLeft(targetLen, '0');
          }
          return index;
        }
      }
      return index;
    }
    return '01';
  }

  bool _isInverseLesson() {
    final haystack = '${widget.lessonIndex} ${widget.lessonTitle}'
        .toLowerCase();
    return haystack.contains('inverse') ||
        haystack.contains('invers') ||
        haystack.contains('young adult') ||
        RegExp(r'(^|[-_/])cq($|[-_/])').hasMatch(haystack) ||
        haystack.contains('-iv') ||
        haystack.contains('-inv') ||
        haystack.contains('invq') ||
        haystack.contains('ivq');
  }

  bool _looksLikeInverseDays(List<reader.Day> days) {
    return days.any((day) => _inverseDayPriority(day.title) < 50);
  }

  String _weekdayLabelForIndex(int index, {bool startsOnSunday = false}) {
    const sabbathFirstLabels = <String>[
      'Sabbath Afternoon',
      'Sunday',
      'Monday',
      'Tuesday',
      'Wednesday',
      'Thursday',
      'Friday',
    ];
    const sundayFirstLabels = <String>[
      'Sunday',
      'Monday',
      'Tuesday',
      'Wednesday',
      'Thursday',
      'Friday',
      'Sabbath',
    ];
    final labels = startsOnSunday ? sundayFirstLabels : sabbathFirstLabels;
    if (index >= 0 && index < labels.length) return labels[index];
    return 'Day ${index + 1}';
  }

  DateTime? _parseLessonDate(String rawDate) {
    final cleaned = _stripWeekdayPrefix(
      rawDate,
    ).replaceAll(RegExp(r'\s+'), ' ').trim();
    if (cleaned.isEmpty) return null;

    final isoParsed = DateTime.tryParse(cleaned);
    if (isoParsed != null) return isoParsed;

    const patterns = <String>[
      'dd/MM/yyyy',
      'd/MM/yyyy',
      'dd/M/yyyy',
      'd/M/yyyy',
      'yyyy-MM-dd',
      'MMMM d, yyyy',
      'MMM d, yyyy',
      'd MMMM yyyy',
      'd MMM yyyy',
    ];

    for (final pattern in patterns) {
      try {
        return DateFormat(pattern).parseStrict(cleaned);
      } catch (_) {}
    }
    return null;
  }

  String _weekdayLabelForDate(DateTime date, {bool inverse = false}) {
    if (inverse && date.weekday == DateTime.saturday) {
      return 'Sabbath';
    }
    return DateFormat('EEEE').format(date);
  }

  String? _inverseWeekdayLabelForTitle(String title) {
    if (!_isInverseLesson()) return null;
    final t = title.trim().toLowerCase();
    if (t.isEmpty) return null;
    if (t.contains('intro') || t.contains('introduction')) return 'Sunday';
    if (t.contains('ingest')) return 'Monday';
    if (t.contains('interpret')) return 'Tuesday';
    if (t.contains('inspect')) return 'Wednesday';
    if (t.contains('invite')) return 'Thursday';
    if (t.contains('insight')) return 'Friday';
    if (t.contains('inquire')) return 'Sabbath';
    return null;
  }

  int _inverseDayPriority(String title) {
    final t = title.trim().toLowerCase();
    if (t.isEmpty) return 99;
    if (t.contains('intro') || t.contains('introduction')) return 0;
    if (t.contains('ingest')) return 1;
    if (t.contains('interpret')) return 2;
    if (t.contains('inspect')) return 3;
    if (t.contains('invite')) return 4;
    if (t.contains('insight')) return 5;
    if (t.contains('inquire')) return 6;
    return 99;
  }

  String _stripWeekdayPrefix(String rawDate) {
    return rawDate
        .replaceFirst(
          RegExp(
            r'^\s*(sabbath\s+afternoon|sabbath|saturday|sunday|monday|tuesday|wednesday|thursday|friday)\s*[-–—•,]?\s*',
            caseSensitive: false,
          ),
          '',
        )
        .trim();
  }

  String _buildDayMetaText(reader.Day day, int index, int totalDays) {
    final rawDate = day.date.trim();
    final title = day.title.trim();
    if (_isSupplementaryResourceTitle(title)) {
      return '';
    }

    final bool isWeeklyLesson = totalDays >= 7;
    if (!isWeeklyLesson) return rawDate;
    if (index >= 7) return '';

    if (_isInverseLesson()) {
      final dateOnly = _stripWeekdayPrefix(rawDate);
      final parsedDate = _parseLessonDate(rawDate);
      final dayLabel = parsedDate != null
          ? _weekdayLabelForDate(parsedDate, inverse: true)
          : (_inverseWeekdayLabelForTitle(title) ??
                _weekdayLabelForIndex(index, startsOnSunday: true));
      return dateOnly.isEmpty ? dayLabel : '$dayLabel • $dateOnly';
    }

    final dayLabel =
        _inverseWeekdayLabelForTitle(title) ??
        _weekdayLabelForIndex(index, startsOnSunday: _isInverseLesson());
    if (rawDate.isEmpty) return dayLabel;

    final lowerDate = rawDate.toLowerCase();
    if (lowerDate.contains('sabbath') ||
        lowerDate.contains('sunday') ||
        lowerDate.contains('monday') ||
        lowerDate.contains('tuesday') ||
        lowerDate.contains('wednesday') ||
        lowerDate.contains('thursday') ||
        lowerDate.contains('friday')) {
      return rawDate;
    }
    return '$dayLabel • $rawDate';
  }

  String _buildHeaderDate(
    String rawDate,
    int activeIndex,
    int totalDays, {
    String? dayTitle,
  }) {
    final normalized = rawDate.trim();
    if (normalized.isEmpty) return '';
    if (_isSupplementaryResourceTitle(dayTitle ?? '')) return '';

    bool hasWeekdayLabel(String value) {
      final lower = value.toLowerCase();
      return lower.contains('sabbath') ||
          lower.contains('sunday') ||
          lower.contains('monday') ||
          lower.contains('tuesday') ||
          lower.contains('wednesday') ||
          lower.contains('thursday') ||
          lower.contains('friday') ||
          lower.contains('saturday');
    }

    final inverseDayLabel = _inverseWeekdayLabelForTitle(dayTitle ?? '');
    if (_isInverseLesson()) {
      final dateOnly = _stripWeekdayPrefix(normalized);
      final parsedDate = _parseLessonDate(normalized);
      final dayLabel = parsedDate != null
          ? _weekdayLabelForDate(parsedDate, inverse: true)
          : (inverseDayLabel ??
                _weekdayLabelForIndex(activeIndex, startsOnSunday: true));
      return dateOnly.isEmpty ? dayLabel : '$dayLabel • $dateOnly';
    }

    final base = _buildDayMetaText(
      reader.Day(
        id: '',
        index: '',
        title: '',
        date: normalized,
        content: '',
        bible: const <reader.BibleVerse>[],
      ),
      activeIndex,
      totalDays,
    );
    if (base.isNotEmpty && base != normalized) return base;
    if (hasWeekdayLabel(base)) return base;

    final parsePatterns = <String>['dd/MM/yyyy', 'yyyy-MM-dd'];
    DateTime? parsed;
    for (final pattern in parsePatterns) {
      try {
        parsed = DateFormat(pattern).parseStrict(normalized);
        break;
      } catch (_) {}
    }
    if (parsed == null) return base.isNotEmpty ? base : normalized;

    final weekdayIndex = parsed.weekday == DateTime.saturday
        ? 0
        : (parsed.weekday % 7);
    final dayName = _isInverseLesson()
        ? DateFormat('EEEE').format(parsed)
        : _weekdayLabelForIndex(weekdayIndex);
    return '$dayName • $normalized';
  }

  Color _quarterlyMetaColor(BuildContext context) {
    return AppTokens.interactiveBlue(Theme.of(context).brightness);
  }

  int _supplementaryResourcePriority(String title) {
    final t = title.trim().toLowerCase();
    if (t.contains('hope sabbath school outline')) return 0;
    if (t.contains('talking points')) return 1;
    if (t.contains('inside story')) return 2;
    return 99;
  }

  bool _isSupplementaryResourceTitle(String title) {
    final t = title.trim().toLowerCase();
    if (t.isEmpty) return false;
    return t.contains('hope sabbath school outline') ||
        t.contains('talking points') ||
        t.contains('inside story');
  }

  List<reader.Day> _sortLessonDays(List<reader.Day> rawDays) {
    if (rawDays.length <= 1) return rawDays;

    final mainDays = <reader.Day>[];
    final supplementaryDays = <reader.Day>[];

    for (final day in rawDays) {
      if (_isSupplementaryResourceTitle(day.title)) {
        supplementaryDays.add(day);
      } else {
        mainDays.add(day);
      }
    }

    final inverseLike = _isInverseLesson() || _looksLikeInverseDays(mainDays);
    if (inverseLike) {
      final originalOrder = <reader.Day, int>{};
      for (var i = 0; i < mainDays.length; i++) {
        originalOrder[mainDays[i]] = i;
      }
      mainDays.sort((a, b) {
        final aDate = _parseLessonDate(a.date);
        final bDate = _parseLessonDate(b.date);
        if (aDate != null && bDate != null) {
          final byDate = aDate.compareTo(bDate);
          if (byDate != 0) return byDate;
        } else if (aDate != null) {
          return -1;
        } else if (bDate != null) {
          return 1;
        }

        final byInverseDay = _inverseDayPriority(
          a.title,
        ).compareTo(_inverseDayPriority(b.title));
        if (byInverseDay != 0) return byInverseDay;
        return (originalOrder[a] ?? 0).compareTo(originalOrder[b] ?? 0);
      });
    }

    supplementaryDays.sort((a, b) {
      final byPriority = _supplementaryResourcePriority(
        a.title,
      ).compareTo(_supplementaryResourcePriority(b.title));
      if (byPriority != 0) return byPriority;
      return a.title.toLowerCase().compareTo(b.title.toLowerCase());
    });

    return <reader.Day>[...mainDays, ...supplementaryDays];
  }

  bool _matchesDayToken(String left, String right) {
    final a = left.trim().toLowerCase();
    final b = right.trim().toLowerCase();
    if (a.isEmpty || b.isEmpty) return false;
    if (a == b) return true;

    final ai = int.tryParse(a);
    final bi = int.tryParse(b);
    if (ai != null && bi != null) {
      return ai == bi;
    }
    return false;
  }

  bool _isRequestedDay(reader.Day day, String requestedSegment) {
    final requested = requestedSegment.trim().toLowerCase();
    if (requested.isEmpty) return false;
    final index = day.index.trim().toLowerCase();
    final id = day.id.trim().toLowerCase();
    final normalized = _resolveDaySegment(
      day,
      preferLike: requested,
    ).toLowerCase();
    return _matchesDayToken(requested, normalized) ||
        _matchesDayToken(requested, index) ||
        _matchesDayToken(requested, id) ||
        requested == id ||
        requested == index;
  }

  void _handlePointerSwipe(
    Offset start,
    Offset end,
    List<reader.Day> daysList,
    int activeIndex,
  ) {
    final dx = end.dx - start.dx;
    final dy = (end.dy - start.dy).abs();
    if (dx.abs() < 64) return;
    if (dy > 56) return;

    if (dx < 0 && activeIndex < daysList.length - 1) {
      _stop();
      _navigateToDay(context, daysList, activeIndex + 1);
      return;
    }
    if (dx > 0 && activeIndex > 0) {
      _stop();
      _navigateToDay(context, daysList, activeIndex - 1);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final backgroundColor = isDark ? const Color(0xFF121212) : Colors.white;
    final bool isEnglishLesson = ref.watch(languageProvider) == 'en';
    final appColors = Theme.of(context).extension<AppColors>();

    final List<String> pathSegments = widget.lessonIndex.split('/');
    final String parentIndex = pathSegments.length > 3
        ? pathSegments.sublist(0, 3).join('/')
        : widget.lessonIndex;
    final String quarterlyId = pathSegments.length >= 2
        ? "${pathSegments[0]}/${pathSegments[1]}"
        : "";

    final asyncParentContent = ref.watch(lessonContentProvider(parentIndex));
    final bool isDesktop = MediaQuery.of(context).size.width > 900;

    if (!isEnglishLesson && (_showAudioPlayer || _isSpeaking || _isPaused)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _stop();
        }
      });
    }

    return asyncParentContent.when(
      data: (rawData) {
        final reader.LessonContent content = rawData;
        final List<reader.Day> daysList = _sortLessonDays(content.days ?? []);

        if (daysList.isEmpty) {
          return _buildErrorBody(backgroundColor, "No days found.");
        }

        final String currentDayId = widget.lessonIndex.split('/').last;
        final int activeDayIndex = daysList.indexWhere(
          (d) => _isRequestedDay(d, currentDayId),
        );
        final int safeIndex = activeDayIndex != -1 ? activeDayIndex : 0;
        final reader.Day activeDay = daysList[safeIndex];

        // ✅ GET COVER IMAGE (Prioritize Lesson Cover)
        String? coverImage = content.lesson?.cover;
        if (coverImage != null && !coverImage.startsWith('http')) {
          coverImage =
              "https://sabbath-school.adventech.io/api/v1/$parentIndex/cover.png";
        }
        _recordReadingStreak(coverImage: coverImage);

        final asyncDayContent = ref.watch(
          specificDayContentProvider(widget.lessonIndex),
        );

        return Scaffold(
          backgroundColor: backgroundColor,
          extendBodyBehindAppBar: true,
          drawer: !isDesktop
              ? _buildNavigationMenu(
                  context,
                  daysList,
                  safeIndex,
                  parentLessonIndex: parentIndex,
                  isDrawer: true,
                  isDark: isDark,
                )
              : null,

          appBar: _buildAppBar(
            context,
            ref,
            activeDay,
            safeIndex,
            daysList.length,
            parentIndex,
            quarterlyId,
            isDesktop,
            asyncDayContent.value?.content,
            isEnglishLesson,
          ),

          // ✅ MINI PLAYER WITH COVER IMAGE & DATA
          bottomSheet: isEnglishLesson
              ? _buildMiniPlayer(
                  isDark,
                  activeDay,
                  coverImage,
                  daysList,
                  safeIndex,
                )
              : null,

          bottomNavigationBar: _buildBottomNavigation(
            context,
            daysList,
            safeIndex,
            isDark,
          ),

          body: Row(
            children: [
              if (isDesktop)
                _buildNavigationMenu(
                  context,
                  daysList,
                  safeIndex,
                  parentLessonIndex: parentIndex,
                  isDrawer: false,
                  isDark: isDark,
                ),

              Expanded(
                child: Listener(
                  behavior: HitTestBehavior.translucent,
                  onPointerDown: (event) {
                    _swipeStartOffset = event.position;
                  },
                  onPointerUp: (event) {
                    final start = _swipeStartOffset;
                    _swipeStartOffset = null;
                    if (start == null) return;
                    _handlePointerSwipe(
                      start,
                      event.position,
                      daysList,
                      safeIndex,
                    );
                  },
                  child: GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onHorizontalDragEnd: (details) =>
                        _handleHorizontalDaySwipe(details, daysList, safeIndex),
                    child: Stack(
                      children: [
                        _buildMainContent(
                          ref,
                          activeDay,
                          coverImage,
                          isDark,
                          activeIndex: safeIndex,
                          totalDays: daysList.length,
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
                    ),
                  ),
                ),
              ),
            ],
          ),

          floatingActionButton: FloatingActionButton(
            mini: true,
            backgroundColor: isDark
                ? appColors!.surface
                : appColors!.accent,
            child: const Icon(Icons.arrow_upward, color: Colors.white),
            onPressed: () {
              if (_scrollController.hasClients) {
                _scrollController.animateTo(
                  0,
                  duration: const Duration(milliseconds: 500),
                  curve: Curves.easeInOut,
                );
              }
            },
          ),
        );
      },
      loading: () => Scaffold(
        backgroundColor: backgroundColor,
        body: const AppSkeletonLoader(
          layout: SkeletonLayout.reader,
          itemCount: 10,
        ),
      ),
      error: (err, stack) =>
          _buildErrorBody(backgroundColor, "Error loading lesson: $err"),
    );
  }

  // ... (Keep _buildErrorBody, _buildAppBar, _buildMainContent, _showTextSettings,
  //      _handleDownload, _showBibleVerse, _buildHeaderImage, _buildNavigationMenu
  //      EXACTLY AS THEY WERE) ...

  Widget _buildErrorBody(Color bgColor, String message) {
    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(backgroundColor: Colors.transparent, elevation: 0),
      body: Center(child: Text(message)),
    );
  }

  // --- APP BAR ---
  PreferredSizeWidget _buildAppBar(
    BuildContext context,
    WidgetRef ref,
    reader.Day activeDay,
    int safeIndex,
    int totalDays,
    String parentLessonIndex,
    String quarterlyId,
    bool isDesktop,
    String? contentToRead,
    bool isEnglishLesson,
  ) {
    final isDarkMode = Theme.of(context).brightness == Brightness.dark;
    final popupBgColor = isDarkMode ? const Color(0xFF1F1F1F) : Colors.white;
    final popupIconColor = isDarkMode ? Colors.white70 : Colors.black54;
    final popupTextColor = isDarkMode ? Colors.white : Colors.black87;

    return AppBar(
      backgroundColor: Colors.black.withOpacity(0.4),
      elevation: 0,
      iconTheme: const IconThemeData(color: Colors.white),
      centerTitle: true,
      title: Column(
        children: [
          Text(
            widget.lessonTitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.bold,
              fontSize: 16,
              shadows: [
                Shadow(
                  offset: Offset(0, 1),
                  blurRadius: 3,
                  color: Colors.black,
                ),
              ],
            ),
          ),
        ],
      ),
      leading: isDesktop
          ? const BackButton(color: Colors.white)
          : Builder(
              builder: (context) => IconButton(
                icon: const Icon(Icons.menu, color: Colors.white),
                onPressed: () => Scaffold.of(context).openDrawer(),
              ),
            ),
      actions: [
        if (isEnglishLesson)
          IconButton(
            icon: const Icon(Icons.headphones, color: Colors.white),
            tooltip: "Listen",
            onPressed: () {
              _prepareAudioPanel(activeDay, contentToRead);
            },
          ),
        IconButton(
          icon: const Icon(Icons.text_fields, color: Colors.white),
          tooltip: "Adjust Text Size",
          onPressed: () => _showTextSettings(context),
        ),
        IconButton(
          icon: const Icon(Icons.open_in_new_rounded, color: Colors.white),
          tooltip: "Open Original Layout",
          onPressed: () {
            Navigator.push(
              context,
              AppTransitions.slideUp(
                OriginalLessonLayoutScreen(
                  parentLessonIndex: parentLessonIndex,
                  lessonTitle: widget.lessonTitle,
                ),
              ),
            );
          },
        ),
        PopupMenuButton<String>(
          icon: const Icon(Icons.more_vert, color: Colors.white),
          color: popupBgColor,
          onSelected: (value) {
            if (value == 'grid') {
              if (quarterlyId.isNotEmpty) {
                Navigator.push(
                  context,
                  AppTransitions.slideUp(
                    LessonListScreen(
                      quarterlyId: quarterlyId,
                      quarterlyTitle: "Lessons",
                    ),
                  ),
                );
              }
            } else if (value == 'share') {
              final String shareUrl =
                  "https://sabbath-school.adventech.io/${widget.lessonIndex}";
              Share.share(AppShareInfo.withDownloadLink(
                'Check out this lesson: "${activeDay.title}"\n\n$shareUrl',
              ));
            } else if (value == 'download') {
              _handleDownload(context, ref);
            } else if (value == 'manage_highlights') {
              _showLessonHighlightManager();
            } else if (value == 'clear_highlights') {
              _clearLessonHighlights();
            }
          },
          itemBuilder: (BuildContext context) => <PopupMenuEntry<String>>[
            PopupMenuItem<String>(
              value: 'grid',
              child: ListTile(
                leading: Icon(Icons.grid_view_rounded, color: popupIconColor),
                title: Text(
                  'Quarterly View',
                  style: TextStyle(color: popupTextColor),
                ),
                contentPadding: EdgeInsets.zero,
              ),
            ),
            PopupMenuItem<String>(
              value: 'share',
              child: ListTile(
                leading: Icon(Icons.share, color: popupIconColor),
                title: Text(
                  'Share Lesson',
                  style: TextStyle(color: popupTextColor),
                ),
                contentPadding: EdgeInsets.zero,
              ),
            ),
            PopupMenuItem<String>(
              value: 'download',
              child: ListTile(
                leading: Icon(
                  Icons.download_for_offline_outlined,
                  color: popupIconColor,
                ),
                title: Text(
                  'Download Offline',
                  style: TextStyle(color: popupTextColor),
                ),
                contentPadding: EdgeInsets.zero,
              ),
            ),
            PopupMenuItem<String>(
              value: 'manage_highlights',
              child: ListTile(
                leading: Icon(Icons.format_paint, color: popupIconColor),
                title: Text(
                  'Highlighted Text',
                  style: TextStyle(color: popupTextColor),
                ),
                contentPadding: EdgeInsets.zero,
              ),
            ),
            PopupMenuItem<String>(
              value: 'clear_highlights',
              child: ListTile(
                leading: Icon(Icons.highlight_off, color: popupIconColor),
                title: Text(
                  'Clear Highlights',
                  style: TextStyle(color: popupTextColor),
                ),
                contentPadding: EdgeInsets.zero,
              ),
            ),
          ],
        ),
      ],
      bottom: PreferredSize(
        preferredSize: const Size.fromHeight(4.0),
        child: LinearProgressIndicator(
          value: (safeIndex + 1) / totalDays,
          backgroundColor: Colors.white.withOpacity(0.2),
          valueColor: const AlwaysStoppedAnimation<Color>(Colors.orangeAccent),
          minHeight: 4,
        ),
      ),
    );
  }

  // --- MAIN CONTENT BODY ---
  Widget _buildMainContent(
    WidgetRef ref,
    reader.Day activeDay,
    String? coverImage,
    bool isDark, {
    required int activeIndex,
    required int totalDays,
    String? forcedContent, // Optional parameter for single-page mode
  }) {
    final textSize = ref.watch(textSizeProvider);

    // This is the internal builder that actually renders the HTML
    Widget contentBuilder(
      String content,
      String date, {
      String? additionalReading,
    }) {
      final htmlTextColor = isDark
          ? const Color(0xFFE0E0E0)
          : const Color(0xFF2C3E50);
      final contentWithNotes = _injectLessonNotePlaceholders(
        content.isEmpty ? "<p>No content available.</p>" : content,
        dayKey: _lessonNoteDayKey(activeDay, activeIndex),
      );
      final contentWithFocusTarget = _injectFocusedLessonScrollTarget(
        _applyLessonHighlightsToHtml(contentWithNotes, isDark),
      );
      _restorePendingScrollPosition();
      _scheduleFocusedLessonHighlightScroll();

      return SingleChildScrollView(
        controller: _scrollController,
        // Add padding at the bottom so the content isn't hidden by the Audio Mini Player
        padding: _showAudioPlayer
            ? const EdgeInsets.only(bottom: 140)
            : EdgeInsets.zero,
        child: Column(
          children: [
            // Header Image (The blurred lesson cover)
            _buildHeaderImage(activeDay.title, coverImage),

            Center(
              child: Container(
                constraints: const BoxConstraints(maxWidth: 800),
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 100),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SelectionArea(
                      onSelectionChanged: _captureSelectedLessonText,
                      contextMenuBuilder: (context, selectableRegionState) {
                        final items = <ContextMenuButtonItem>[
                          ...selectableRegionState.contextMenuButtonItems,
                        ];
                        final selected = _selectedLessonText;
                        if (selected != null && selected.trim().length >= 3) {
                          items.insert(
                            0,
                            ContextMenuButtonItem(
                              label: 'Highlight',
                              onPressed: () {
                                ContextMenuController.removeAny();
                                _addLessonHighlight(selected);
                              },
                            ),
                          );
                        }
                        return AdaptiveTextSelectionToolbar.buttonItems(
                          anchors: selectableRegionState.contextMenuAnchors,
                          buttonItems: items,
                        );
                      },
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (date.isNotEmpty)
                            Text(
                              _buildHeaderDate(
                                date,
                                activeIndex,
                                totalDays,
                                dayTitle: activeDay.title,
                              ).toUpperCase(),
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                color: _quarterlyMetaColor(context),
                                letterSpacing: 1.2,
                              ),
                            ),
                          const SizedBox(height: 20),
                          // The actual lesson text rendered from HTML
                          HtmlWidget(
                            contentWithFocusTarget,
                            textStyle: TextStyle(
                              fontSize: textSize,
                              height: 1.7,
                              fontFamily: 'Georgia',
                              color: htmlTextColor,
                            ),
                            customStylesBuilder: (element) {
                              final className =
                                  element.attributes['class'] ?? '';
                              if (className.contains(
                                'adult-lesson-highlight',
                              )) {
                                return isDark
                                    ? {
                                        'background-color': '#7DD3FC',
                                        'color': '#082F49',
                                        'border-radius': '3px',
                                        'padding': '0 2px',
                                      }
                                    : {
                                        'background-color': '#BAE6FD',
                                        'color': '#06275C',
                                        'border-radius': '3px',
                                        'padding': '0 2px',
                                      };
                              }
                              if (element.localName == 'a') {
                                return {
                                  'color': isDark ? '#64B5F6' : '#1A73E8',
                                  'text-decoration': 'none',
                                  'font-weight': 'bold',
                                };
                              }
                              if (element.localName == 'blockquote') {
                                return {
                                  'margin': '10px 0',
                                  'padding': '10px 15px',
                                  'background-color': isDark
                                      ? '#2C2C2C'
                                      : '#F5F5F5',
                                  'border-left':
                                      '4px solid ${isDark ? '#64B5F6' : '#1A73E8'}',
                                  'font-style': 'italic',
                                };
                              }
                              return null;
                            },
                            customWidgetBuilder: (element) {
                              if (element.localName == 'lesson-note') {
                                final storageKey =
                                    element.attributes['data-key'] ?? '';
                                if (storageKey.isEmpty) return null;
                                return _LessonReaderNoteBox(
                                  storageKey: storageKey,
                                  isDark: isDark,
                                );
                              }
                              if (element.localName == 'lesson-scroll-target') {
                                return SizedBox(
                                  key: _focusedLessonTargetKey,
                                  width: 1,
                                  height: 1,
                                );
                              }
                              return null;
                            },
                            onTapUrl: (url) async {
                              try {
                                if (url.contains('bible')) {
                                  _showBibleVerse(
                                    context,
                                    url,
                                    activeDay,
                                    isDark,
                                  );
                                  return true;
                                }
                                final uri = Uri.tryParse(url);
                                if (uri != null && await canLaunchUrl(uri)) {
                                  await launchUrl(
                                    uri,
                                    mode: LaunchMode.externalApplication,
                                  );
                                  return true;
                                }
                              } catch (e) {
                                debugPrint("Bible link tap error: $e");
                              }
                              return false;
                            },
                          ),
                          _buildAdditionalReadingAccordion(
                            additionalReading,
                            isDark,
                            textSize,
                          ),
                          _buildLessonAttributionFooter(isDark),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      );
    }

    // 1. If we are in "Single Page" mode, use the content passed directly
    if (forcedContent != null) {
      _resetReadingProgressIfNeeded("forced|${widget.lessonIndex}");
      return contentBuilder(
        forcedContent,
        activeDay.date,
        additionalReading: activeDay.additionalReading,
      );
    }

    // 2. Standard Mode: Use the async provider to load the specific day's content
    final asyncDayContent = ref.watch(
      specificDayContentProvider(widget.lessonIndex),
    );

    return asyncDayContent.when(
      loading: () =>
          const AppSkeletonLoader(layout: SkeletonLayout.reader, itemCount: 10),

      // ✅ REPLACED RAW ERROR WITH BEAUTIFUL ERROR CARD
      error: (err, _) {
        if (activeDay.content.trim().isNotEmpty) {
          final linkedFallback = wrapBibleReferences(
            activeDay.content,
            _getApiBookId,
          );
          return contentBuilder(
            linkedFallback,
            activeDay.date,
            additionalReading: activeDay.additionalReading,
          );
        }
        return _buildErrorCard(context, ref, isDark);
      },

      data: (displayData) {
        // 1. Get the raw content from the API or fallback to activeDay
        final String rawContent =
            (displayData.content != null && displayData.content!.isNotEmpty)
            ? displayData.content!
            : activeDay.content;

        // 2. Process the content to make all Bible references clickable
        final String linkedContent = wrapBibleReferences(
          rawContent,
          _getApiBookId,
        );

        _resetReadingProgressIfNeeded(
          "day|${widget.lessonIndex}|${displayData.date ?? activeDay.date}",
        );
        // 3. Pass the processed linked content into your existing UI builder
        return contentBuilder(
          linkedContent,
          displayData.date ?? activeDay.date,
          additionalReading:
              displayData.additionalReading ?? activeDay.additionalReading,
        );
      },
    );
  }

  String _lessonNoteDayKey(reader.Day activeDay, int activeIndex) {
    final dayPart = activeDay.id.trim().isNotEmpty
        ? activeDay.id
        : activeDay.index.trim().isNotEmpty
        ? activeDay.index
        : '${activeIndex + 1}';
    return _safeLessonNoteKey('${widget.lessonIndex}_$dayPart');
  }

  String _safeLessonNoteKey(String value) {
    return value.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
  }

  String _injectLessonNotePlaceholders(String html, {required String dayKey}) {
    if (html.trim().isEmpty || html.contains('<lesson-note')) return html;

    var noteIndex = 0;
    var insertedAny = false;

    String noteTag() {
      final storageKey = 'lesson_notes_reader_${dayKey}_${noteIndex++}';
      return '<lesson-note data-key="$storageKey"></lesson-note>';
    }

    final sourcePromptPattern = RegExp(
      r'<p\b[^>]*>\s*<code\b[^>]*>.*?</code>\s*</p>',
      caseSensitive: false,
      dotAll: true,
    );
    var result = html.replaceAllMapped(sourcePromptPattern, (match) {
      final block = match.group(0) ?? '';
      if (!_isLikelyLessonQuestionPrompt(block)) return block;
      insertedAny = true;
      return '$block${noteTag()}';
    });

    if (noteIndex > 0) return result;

    final promptContainerPattern = RegExp(
      r'<(?:div|section)\b[^>]*(?:question|discussion|application|prompt|response|note)[^>]*>.*?</(?:div|section)>',
      caseSensitive: false,
      dotAll: true,
    );
    result = result.replaceAllMapped(promptContainerPattern, (match) {
      final block = match.group(0) ?? '';
      if (noteIndex >= 12 || !_isLikelyLessonQuestionPrompt(block)) {
        return block;
      }
      insertedAny = true;
      return '$block${noteTag()}';
    });

    if (noteIndex > 0) return result;

    if (_usesAdultOriginalLinePlacement()) return html;

    final blockquotePattern = RegExp(
      r'<blockquote\b[^>]*>.*?</blockquote>',
      caseSensitive: false,
      dotAll: true,
    );
    result = result.replaceAllMapped(blockquotePattern, (match) {
      final block = match.group(0) ?? '';
      if (!_isLikelyLessonQuestionPrompt(block)) return block;
      insertedAny = true;
      return '$block${noteTag()}';
    });

    if (noteIndex > 0) return result;

    final paragraphPattern = RegExp(
      r'<p\b[^>]*>.*?</p>',
      caseSensitive: false,
      dotAll: true,
    );
    result = result.replaceAllMapped(paragraphPattern, (match) {
      final block = match.group(0) ?? '';
      if (noteIndex >= 12 || !_isLikelyLessonQuestionPrompt(block)) {
        return block;
      }
      insertedAny = true;
      return '$block${noteTag()}';
    });

    if (!insertedAny) return html;
    return result;
  }

  bool _usesAdultOriginalLinePlacement() {
    final parts = widget.lessonIndex
        .split('/')
        .where((part) => part.trim().isNotEmpty)
        .toList();
    if (parts.length < 2) return false;
    return RegExp(r'^\d{4}-\d{2}$').hasMatch(parts[1]) && !_isInverseLesson();
  }

  bool _isLikelyLessonQuestionPrompt(String htmlBlock) {
    final text = _plainTextFromHtml(htmlBlock);
    if (text.length < 18 || text.length > 700) return false;

    final lower = text.toLowerCase();
    final hasQuestion = lower.contains('?');
    final startsWithPromptVerb = RegExp(
      r'^(read|write|discuss|reflect|compare|list|think|ask|pray|share)\b',
      caseSensitive: false,
    ).hasMatch(lower);
    final containsStudyAction =
        lower.contains('write down') ||
        lower.contains('what ') ||
        lower.contains('why ') ||
        lower.contains('how ') ||
        lower.contains('which ') ||
        lower.contains('discuss') ||
        lower.contains('reflect') ||
        lower.contains('pray for') ||
        lower.contains('ask god');

    return (hasQuestion && (startsWithPromptVerb || containsStudyAction)) ||
        lower.contains('write down') ||
        (startsWithPromptVerb && containsStudyAction);
  }

  String _plainTextFromHtml(String html) {
    return html
        .replaceAll(RegExp(r'<script\b[^>]*>.*?</script>', dotAll: true), ' ')
        .replaceAll(RegExp(r'<style\b[^>]*>.*?</style>', dotAll: true), ' ')
        .replaceAll(RegExp(r'<[^>]+>'), ' ')
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&amp;', '&')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&rsquo;', "'")
        .replaceAll('&ldquo;', '"')
        .replaceAll('&rdquo;', '"')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  Widget _buildLessonAttributionFooter(bool isDark) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 24),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: isDark
            ? colorScheme.surfaceContainerHighest.withValues(alpha: 0.24)
            : colorScheme.primaryContainer.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: colorScheme.outlineVariant.withValues(
            alpha: isDark ? 0.35 : 0.7,
          ),
        ),
      ),
      child: Text(
        'Content © General Conference of Seventh-day Adventists®\n'
        'Powered by Adventech API',
        textAlign: TextAlign.center,
        style: TextStyle(
          color: colorScheme.onSurface.withValues(alpha: 0.72),
          height: 1.45,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  Widget _buildAdditionalReadingAccordion(
    String? additionalReading,
    bool isDark,
    double textSize,
  ) {
    final html = additionalReading?.trim() ?? '';
    if (html.isEmpty) return const SizedBox.shrink();

    final colorScheme = Theme.of(context).colorScheme;
    final surfaceColor = isDark
        ? colorScheme.surfaceContainerHighest.withValues(alpha: 0.32)
        : colorScheme.primaryContainer.withValues(alpha: 0.22);
    final borderColor = isDark
        ? colorScheme.primary.withValues(alpha: 0.38)
        : colorScheme.primary.withValues(alpha: 0.22);

    return Padding(
      padding: const EdgeInsets.only(top: 28),
      child: Container(
        decoration: BoxDecoration(
          color: surfaceColor,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: borderColor),
        ),
        child: Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            tilePadding: const EdgeInsets.symmetric(
              horizontal: 18,
              vertical: 8,
            ),
            childrenPadding: const EdgeInsets.fromLTRB(18, 0, 18, 20),
            iconColor: colorScheme.primary,
            collapsedIconColor: colorScheme.primary,
            leading: Icon(
              Icons.auto_stories_outlined,
              color: colorScheme.primary,
            ),
            title: Text(
              'Additional Reading: Selected Quotes from Ellen G. White',
              style: TextStyle(
                color: isDark ? Colors.white : const Color(0xFF1F2937),
                fontWeight: FontWeight.w800,
                fontSize: 16,
              ),
            ),
            subtitle: Text(
              'Tap to read the companion quote for this day',
              style: TextStyle(
                color: isDark ? Colors.white70 : Colors.black54,
                fontSize: 13,
              ),
            ),
            children: [
              HtmlWidget(
                html,
                textStyle: TextStyle(
                  fontSize: textSize * 0.92,
                  height: 1.65,
                  fontFamily: 'Georgia',
                  color: isDark
                      ? const Color(0xFFE7E7E7)
                      : const Color(0xFF2C3E50),
                ),
                customStylesBuilder: (element) {
                  if (element.localName == 'a') {
                    return {
                      'color': isDark ? '#64B5F6' : '#1A73E8',
                      'text-decoration': 'none',
                      'font-weight': 'bold',
                    };
                  }
                  return null;
                },
                onTapUrl: (url) async {
                  final uri = Uri.tryParse(url);
                  if (uri != null && await canLaunchUrl(uri)) {
                    await launchUrl(uri, mode: LaunchMode.externalApplication);
                    return true;
                  }
                  return false;
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  // --- 🔴 NEW: OFFLINE/ERROR CARD UI ---
  Widget _buildErrorCard(BuildContext context, WidgetRef ref, bool isDark) {
    return Center(
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 24),
        padding: const EdgeInsets.all(32),
        constraints: const BoxConstraints(maxWidth: 400),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF1E1E1E) : Colors.white,
          borderRadius: BorderRadius.circular(20),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(isDark ? 0.3 : 0.05),
              blurRadius: 20,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: Colors.redAccent.withOpacity(0.1),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.cloud_off_rounded,
                size: 64,
                color: Colors.redAccent,
              ),
            ),
            const SizedBox(height: 24),
            Text(
              "Content Unavailable",
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.bold,
                color: isDark ? Colors.white : Colors.black87,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              "We couldn't load this day's lesson. Please check your internet connection.",
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 15,
                color: isDark ? Colors.grey[400] : Colors.grey[600],
                height: 1.5,
              ),
            ),
            const SizedBox(height: 30),
            SizedBox(
              width: double.infinity,
              height: 50,
              child: ElevatedButton.icon(
                onPressed: () {
                  // ✅ MAGIC HAPPENS HERE: Invalidating forces a retry
                  ref.invalidate(
                    specificDayContentProvider(widget.lessonIndex),
                  );
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: Theme.of(context).primaryColor,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  elevation: 0,
                ),
                icon: const Icon(Icons.refresh_rounded),
                label: const Text(
                  "Try Again",
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // --- TEXT SIZE SETTINGS MODAL ---
  void _showTextSettings(BuildContext context) {
    showAppBottomSheet(
      context: context,
      builder: (context) {
        return Consumer(
          builder: (context, ref, _) {
            final currentSize = ref.watch(textSizeProvider);
            return Container(
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surface,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(20),
                ),
              ),
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    "Text Size",
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
                  ),
                  Row(
                    children: [
                      const Icon(Icons.text_fields, size: 16),
                      Expanded(
                        child: Slider(
                          value: currentSize,
                          min: 14.0,
                          max: 30.0,
                          divisions: 8,
                          label: currentSize.toStringAsFixed(1),
                          onChanged: (val) {
                            ref.read(textSizeProvider.notifier).state = val;
                          },
                        ),
                      ),
                      const Icon(Icons.text_fields, size: 32),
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

  // --- DOWNLOAD HANDLER ---
  Future<void> _handleDownload(BuildContext context, WidgetRef ref) async {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text("Downloading lesson...")));
    try {
      final content = await ref.read(
        specificDayContentProvider(widget.lessonIndex).future,
      );
      final directory = await getApplicationDocumentsDirectory();
      final lang = ref.read(languageProvider);
      final fileName =
          "lesson_v2_${lang}_${widget.lessonIndex.replaceAll('/', '_')}.json";
      final file = File('${directory.path}/$fileName');
      final String jsonString = jsonEncode(content.toJson());
      await file.writeAsString(jsonString);

      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text("Saved for offline reading!"),
            backgroundColor: Colors.green,
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text("Download failed: $e"),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  // --- BIBLE VERSE POPUP ---
  void _showBibleVerse(
    BuildContext context,
    String url,
    reader.Day activeDay,
    bool isDark,
  ) {
    if (!mounted) return;

    // ✅ GET THE CURRENT LANGUAGE
    final String currentLang = ref.read(languageProvider);

    try {
      final String sanitizedUrl = url
          .replaceAll('ssv://', 'https://ss.app/')
          .replaceAll('bible://', 'https://ss.app/');

      final Uri? uri = Uri.tryParse(sanitizedUrl);
      if (uri == null) return;

      String verseReference =
          uri.queryParameters['verse'] ??
          (uri.pathSegments.isNotEmpty ? uri.pathSegments.last : "");

      try {
        verseReference = Uri.decodeComponent(verseReference);
      } catch (_) {
        // Keep raw value if URL decoding fails for malformed remote links.
      }
      verseReference = verseReference
          .replaceAll('+', ' ')
          .replaceAll('\u00A0', ' ')
          .replaceAll('—', '-')
          .replaceAll('–', '-')
          .trim();

      if (verseReference.isEmpty) return;

      // ✅ SELECT VERSION BASED ON LANGUAGE
      // If language is sw, use SUV. Otherwise, use what's in the URL or NKJV.
      final String version = currentLang == 'sw'
          ? "SUV"
          : (uri.queryParameters['version'] ?? "NKJV");

      if (!mounted) return;
      showAppBottomSheet(
        context: context,
        isScrollControlled: true,
        builder: (context) {
          return BibleVerseSheet(
            reference: verseReference,
            version: version,
            activeDay: activeDay,
            isDark: isDark,
            language: currentLang, // ✅ Pass the language here
          );
        },
      );
    } catch (e) {
      debugPrint("Show Bible verse sheet error: $e");
    }
  }

  // ✅ HELPER: Builds the header for the Bible Popup
  Widget _buildPopupHeader(String title, String version, bool isDark) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 10, 0),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                    color: isDark ? Colors.white : Colors.black87,
                  ),
                ),
                Text(
                  "Sabbath School Bible",
                  style: TextStyle(fontSize: 12, color: Colors.grey[500]),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: isDark ? Colors.white10 : Colors.grey[100],
              borderRadius: BorderRadius.circular(6),
              border: Border.all(
                color: isDark ? Colors.white10 : Colors.black12,
              ),
            ),
            child: Text(
              version,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: isDark ? Colors.orangeAccent : const Color(0xFF7D2D3B),
              ),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.close_rounded),
            onPressed: () => Navigator.pop(context),
          ),
        ],
      ),
    );
  }

  // ✅ HELPER: Builds the "Not Found" View with Navigation
  Widget _buildNotFoundView(
    BuildContext context,
    String reference,
    bool isDark,
  ) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.auto_stories_outlined, size: 60, color: Colors.grey[600]),
          const SizedBox(height: 16),
          Text(
            "Verse text not in local lesson.",
            style: TextStyle(color: isDark ? Colors.white60 : Colors.black54),
          ),
          const SizedBox(height: 20),
          ElevatedButton.icon(
            onPressed: () {
              Navigator.pop(context); // Close Popup
              _navigateToBibleReader(reference); // Navigate
            },
            icon: const Icon(Icons.open_in_new),
            label: const Text("Open in Bible Reader"),
            style: ElevatedButton.styleFrom(
              backgroundColor: isDark ? Colors.white10 : Colors.grey[200],
              foregroundColor: isDark ? Colors.white : Colors.black87,
              elevation: 0,
            ),
          ),
        ],
      ),
    );
  }

  /// ✅ LOGIC: Navigate to Bible Screen (Adventech Flow)
  void _navigateToBibleReader(String reference) {
    try {
      // Get current language from the provider
      final String currentLang = ref.read(languageProvider);

      final p = BibleReferenceParser.parse(reference, _getApiBookId);

      if (p.isEmpty) return;

      final String bookId = p['bookId'] ?? "";
      final int chapter = p['chapter'] ?? 1;
      // ✅ Set the version based on language
      final targetVersion = currentLang == 'sw'
          ? BibleVersion.suv
          : BibleVersion.nkjv;
      final String fullName = BibleApiService.displayBookName(
        bookId,
        version: targetVersion,
      );

      Navigator.push(
        context,
        AppTransitions.slideUp(
          BibleReaderScreen(
            chapterId: "$bookId.$chapter",
            reference: "$fullName $chapter",
            targetVerse: 1,
            version: targetVersion,
          ),
        ),
      );
    } catch (e) {
      debugPrint("Navigation Error: $e");
    }
  }

  void _openChapter(String bookId, int chapter, int verse, {String? fullName}) {
    final String displayTitle =
        fullName ?? (BibleApiService.englishNames[bookId] ?? bookId);

    Navigator.push(
      context,
      AppTransitions.slideUp(
        BibleReaderScreen(
          chapterId: "$bookId.$chapter",
          reference: "$displayTitle $chapter",
          targetVerse: verse,
        ),
      ),
    );
  }

  // ✅ CONSOLIDATED MAPPER: Maps messy input to API Keys
  String _getApiBookId(String rawName) {
    return BibleReferenceParser.resolveBookId(rawName);
  }

  // --- HEADER IMAGE ---
  Widget _buildHeaderImage(String title, String? imageUrl) {
    final imageContent = Container(
      height: 280,
      width: double.infinity,
      decoration: BoxDecoration(
        color: Colors.grey[900],
        image: (imageUrl != null && imageUrl.isNotEmpty)
            ? DecorationImage(
                image: NetworkImage(imageUrl),
                fit: BoxFit.cover,
                colorFilter: ColorFilter.mode(
                  Colors.black.withOpacity(0.5),
                  BlendMode.darken,
                ),
              )
            : null,
      ),
      child: Container(
        padding: const EdgeInsets.all(24),
        alignment: Alignment.bottomCenter,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Colors.transparent, Colors.black.withOpacity(0.8)],
          ),
        ),
        child: Text(
          title,
          textAlign: TextAlign.center,
          style: GoogleFonts.poppins(
            color: Colors.white,
            fontSize: 26,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );

    if (widget.heroTag != null) {
      return Hero(
        tag: widget.heroTag!,
        child: imageContent,
      );
    }
    return imageContent;
  }

  // --- NAVIGATION MENU ---
  Widget _buildNavigationMenu(
    BuildContext context,
    List<reader.Day> daysList,
    int activeIndex, {
    required String parentLessonIndex,
    required bool isDrawer,
    required bool isDark,
  }) {
    final bgColor = isDrawer
        ? (isDark ? const Color(0xFF1E1E1E) : Colors.white)
        : (isDark ? const Color(0xFF121212) : Colors.grey[5]);
    final textColor = isDark ? Colors.white : Colors.black87;
    final appColors = Theme.of(context).extension<AppColors>();

    final selectedColor = isDark
        ? appColors!.accent.withValues(alpha: 0.14)
        : appColors!.accent.withValues(alpha: 0.1);

    final highlightedIndex = _highlightedDayIndex;
    return Container(
      width: 300,
      color: bgColor,
      child: Column(
        children: [
          if (isDrawer) const SizedBox(height: 50),
          Container(
            padding: const EdgeInsets.all(20),
            child: Text(
              widget.lessonTitle,
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 18,
                color: textColor,
              ),
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: Builder(
              builder: (context) {
                final metaColor = _quarterlyMetaColor(context);
                final hasTalkingPoints = daysList.any(
                  (day) => day.title.toLowerCase().contains('talking points'),
                );
                final insideStoryIndex = daysList.indexWhere(
                  (day) => day.title.toLowerCase().contains('inside story'),
                );

                final children = <Widget>[];
                int displayNumber = 1;

                for (int index = 0; index < daysList.length; index++) {
                  final reader.Day day = daysList[index];
                  final bool isSelected = index == activeIndex;
                  final bool isHighlighted = highlightedIndex == index;
                  final currentDisplayNumber = displayNumber;
                  displayNumber++;

                  children.add(
                    ListTile(
                      selected: isSelected || isHighlighted,
                      selectedTileColor: isHighlighted ? selectedColor : null,
                      leading: Text(
                        "$currentDisplayNumber",
                        style: TextStyle(
                          color: isSelected || isHighlighted
                              ? metaColor
                              : Colors.grey,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      title: Text(
                        day.title,
                        style: TextStyle(
                          fontWeight: (isSelected || isHighlighted)
                              ? FontWeight.bold
                              : FontWeight.normal,
                          color: (isSelected || isHighlighted)
                              ? metaColor
                              : textColor,
                        ),
                      ),
                      subtitle:
                          _buildDayMetaText(day, index, daysList.length).isEmpty
                          ? null
                          : Text(
                              _buildDayMetaText(day, index, daysList.length),
                              style: TextStyle(
                                color: metaColor.withValues(alpha: 0.9),
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                      trailing: isHighlighted
                          ? Icon(Icons.star, color: metaColor)
                          : null,
                      onTap: () {
                        if (isDrawer) Navigator.pop(context);
                        _navigateToDay(context, daysList, index);
                      },
                    ),
                  );

                  children.add(
                    const Divider(height: 1, indent: 16, endIndent: 16),
                  );

                  if (!hasTalkingPoints && insideStoryIndex == index) {
                    final talkingDisplayNumber = displayNumber;
                    displayNumber++;
                    children.insert(
                      children.length - 1,
                      ListTile(
                        leading: Text(
                          "$talkingDisplayNumber",
                          style: const TextStyle(
                            color: Colors.grey,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        title: Text(
                          'Original Layout',
                          style: TextStyle(color: textColor),
                        ),
                        onTap: () {
                          if (isDrawer) Navigator.pop(context);
                          Navigator.push(
                            context,
                            AppTransitions.slideUp(
                              OriginalLessonLayoutScreen(
                                parentLessonIndex: parentLessonIndex,
                                lessonTitle: widget.lessonTitle,
                                initialTabTitle: widget.lessonTitle,
                              ),
                            ),
                          );
                        },
                      ),
                    );
                    children.insert(
                      children.length - 1,
                      const Divider(height: 1, indent: 16, endIndent: 16),
                    );
                  }
                }

                if (!hasTalkingPoints && insideStoryIndex == -1) {
                  children.add(
                    ListTile(
                      leading: Text(
                        "$displayNumber",
                        style: const TextStyle(
                          color: Colors.grey,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      title: Text(
                        'Original Layout',
                        style: TextStyle(color: textColor),
                      ),
                      onTap: () {
                        if (isDrawer) Navigator.pop(context);
                        Navigator.push(
                          context,
                          AppTransitions.slideUp(
                            OriginalLessonLayoutScreen(
                              parentLessonIndex: parentLessonIndex,
                              lessonTitle: widget.lessonTitle,
                              initialTabTitle: widget.lessonTitle,
                            ),
                          ),
                        );
                      },
                    ),
                  );
                }

                return ListView(padding: EdgeInsets.zero, children: children);
              },
            ),
          ),
        ],
      ),
    );
  }

  // --- BOTTOM NAV ---
  Widget _buildBottomNavigation(
    BuildContext context,
    List<reader.Day> daysList,
    int activeIndex,
    bool isDark,
  ) {
    final hasPrev = activeIndex > 0;
    final hasNext = activeIndex < daysList.length - 1;
    final bgColor = isDark ? const Color(0xFF1E1E1E) : Colors.white;

    return Container(
      decoration: BoxDecoration(
        color: bgColor,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.1),
            blurRadius: 10,
            offset: const Offset(0, -5),
          ),
        ],
      ),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              if (hasPrev)
                ElevatedButton.icon(
                  onPressed: () {
                    _stop();
                    _navigateToDay(context, daysList, activeIndex - 1);
                  },
                  icon: const Icon(Icons.arrow_back_ios, size: 14),
                  label: const Text("Prev"),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.grey[800],
                    foregroundColor: Colors.white,
                  ),
                )
              else
                const SizedBox(width: 10),

              IconButton(
                icon: Icon(
                  _highlightedDayIndex == activeIndex
                      ? Icons.star
                      : Icons.star_outline,
                ),
                tooltip: "Mark Day",
                onPressed: () => _showHighlightDaySheet(daysList, activeIndex),
              ),
              Text(
                "${activeIndex + 1} / ${daysList.length}",
                style: TextStyle(color: isDark ? Colors.grey : Colors.black54),
              ),

              if (hasNext)
                ElevatedButton.icon(
                  onPressed: () {
                    _stop();
                    _navigateToDay(context, daysList, activeIndex + 1);
                  },
                  icon: const Icon(Icons.arrow_forward_ios, size: 14),
                  label: const Text("Next"),
                  style:
                      ElevatedButton.styleFrom(
                        backgroundColor: AppTokens.interactiveBlueStrong(
                          Theme.of(context).brightness,
                        ),
                        foregroundColor: Colors.white,
                      ).copyWith(
                        padding: WidgetStateProperty.all(
                          const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 12,
                          ),
                        ),
                      ),
                )
              else
                const SizedBox(width: 10),
            ],
          ),
        ),
      ),
    );
  }
}

class _LessonReaderNoteBox extends StatefulWidget {
  final String storageKey;
  final bool isDark;

  const _LessonReaderNoteBox({required this.storageKey, required this.isDark});

  @override
  State<_LessonReaderNoteBox> createState() => _LessonReaderNoteBoxState();
}

class _LessonReaderNoteBoxState extends State<_LessonReaderNoteBox> {
  static const double _lineHeight = 30;
  final TextEditingController _controller = TextEditingController();
  Timer? _saveDebounce;
  bool _isLoaded = false;
  bool _isSaving = false;
  bool _isSaved = true;

  @override
  void initState() {
    super.initState();
    _loadNote();
  }

  @override
  void dispose() {
    _saveDebounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  Future<void> _loadNote() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    _controller.text = prefs.getString(widget.storageKey) ?? '';
    setState(() => _isLoaded = true);
  }

  void _scheduleSave() {
    _saveDebounce?.cancel();
    setState(() => _isSaved = false);
    _saveDebounce = Timer(const Duration(milliseconds: 900), _saveNote);
  }

  Future<void> _saveNote() async {
    if (_isSaving) return;
    setState(() => _isSaving = true);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(widget.storageKey, _controller.text);
      SyncService.scheduleAutoSync();
      if (!mounted) return;
      setState(() => _isSaved = true);
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    if (!_isLoaded) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: LinearProgressIndicator(
          minHeight: 2,
          color: colorScheme.primary,
        ),
      );
    }

    final paperColor = widget.isDark
        ? colorScheme.surfaceContainerHighest.withValues(alpha: 0.28)
        : colorScheme.surface;

    return SelectionContainer.disabled(
      child: Container(
        margin: const EdgeInsets.only(top: 0, bottom: 24),
        constraints: const BoxConstraints(minHeight: 116),
        decoration: BoxDecoration(
          color: paperColor,
          borderRadius: BorderRadius.circular(4),
          border: Border.all(
            color: colorScheme.outlineVariant.withValues(
              alpha: widget.isDark ? 0.35 : 0.85,
            ),
          ),
          boxShadow: widget.isDark
              ? null
              : [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.09),
                    blurRadius: 12,
                    offset: const Offset(0, 4),
                  ),
                ],
        ),
        clipBehavior: Clip.antiAlias,
        child: CustomPaint(
          painter: _LessonNoteLinesPainter(
            lineColor: colorScheme.outlineVariant.withValues(
              alpha: widget.isDark ? 0.35 : 0.72,
            ),
            marginColor: colorScheme.error.withValues(
              alpha: widget.isDark ? 0.25 : 0.30,
            ),
            lineHeight: _lineHeight,
          ),
          child: Column(
            children: [
              TextField(
                controller: _controller,
                minLines: 3,
                maxLines: null,
                keyboardType: TextInputType.multiline,
                textInputAction: TextInputAction.newline,
                onChanged: (_) => _scheduleSave(),
                style: theme.textTheme.bodyLarge?.copyWith(
                  color: colorScheme.onSurface,
                  fontSize: 17,
                  height: _lineHeight / 17,
                ),
                decoration: InputDecoration(
                  border: InputBorder.none,
                  filled: false,
                  isCollapsed: true,
                  contentPadding: const EdgeInsets.fromLTRB(50, 8, 14, 0),
                  hintText: '',
                  hintStyle: TextStyle(
                    color: colorScheme.onSurfaceVariant.withValues(alpha: 0.5),
                  ),
                ),
              ),
              Align(
                alignment: Alignment.centerRight,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
                  child: TextButton.icon(
                    onPressed: _isSaving ? null : _saveNote,
                    style: TextButton.styleFrom(
                      foregroundColor: colorScheme.primary,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                    ),
                    icon: _isSaving
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Icon(
                            _isSaved
                                ? Icons.check_rounded
                                : Icons.save_outlined,
                            size: 17,
                          ),
                    label: Text(_isSaved ? 'Saved' : 'Save'),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LessonNoteLinesPainter extends CustomPainter {
  final Color lineColor;
  final Color marginColor;
  final double lineHeight;

  const _LessonNoteLinesPainter({
    required this.lineColor,
    required this.marginColor,
    required this.lineHeight,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final linePaint = Paint()
      ..color = lineColor
      ..strokeWidth = 1;
    final marginPaint = Paint()
      ..color = marginColor
      ..strokeWidth = 1;

    for (var y = lineHeight; y < size.height; y += lineHeight) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), linePaint);
    }

    canvas.drawLine(const Offset(38, 0), Offset(38, size.height), marginPaint);
  }

  @override
  bool shouldRepaint(covariant _LessonNoteLinesPainter oldDelegate) {
    return oldDelegate.lineColor != lineColor ||
        oldDelegate.marginColor != marginColor ||
        oldDelegate.lineHeight != lineHeight;
  }
}

// ✅ NEW FULL SCREEN PLAYER WIDGET (With Playlist Support)
class FullScreenLessonPlayer extends StatelessWidget {
  final String lessonTitle;
  final String dayTitle;
  final String? coverImage;
  final bool isPlaying;
  final ValueListenable<double> progressListenable;
  final Duration estimatedDuration;
  final double speechRate;
  final List<reader.Day> daysList; // ✅ List of days for playlist
  final int activeIndex; // ✅ Current day index
  final Function(int) onDaySelected; // ✅ Callback for playlist click
  final VoidCallback onPlayPause;
  final VoidCallback onStop;
  final Function(double) onChangeSpeed;
  final VoidCallback onClose;

  const FullScreenLessonPlayer({
    super.key,
    required this.lessonTitle,
    required this.dayTitle,
    required this.coverImage,
    required this.daysList,
    required this.activeIndex,
    required this.isPlaying,
    required this.progressListenable,
    required this.estimatedDuration,
    required this.speechRate,
    required this.onPlayPause,
    required this.onStop,
    required this.onChangeSpeed,
    required this.onDaySelected,
    required this.onClose,
  });

  static String formatDuration(Duration duration) {
    final totalSeconds = duration.inSeconds.clamp(0, 86400);
    final minutes = (totalSeconds ~/ 60).toString();
    final seconds = (totalSeconds % 60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = colorScheme.surface;
    final textColor = colorScheme.onSurface;

    return Container(
      height: MediaQuery.of(context).size.height * 0.9,
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(25)),
      ),
      child: Column(
        children: [
          // Drag Handle
          Container(
            margin: const EdgeInsets.only(top: 12, bottom: 8),
            width: 50,
            height: 5,
            decoration: BoxDecoration(
              color: colorScheme.onSurface.withOpacity(0.22),
              borderRadius: BorderRadius.circular(10),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            child: Row(
              children: [
                Icon(Icons.graphic_eq_rounded, color: colorScheme.primary),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Audio player',
                    style: TextStyle(
                      color: textColor,
                      fontWeight: FontWeight.w800,
                      fontSize: 18,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Close player',
                  onPressed: onClose,
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
          ),

          // 🎵 Album Art (Using Week Cover)
          Container(
            height: 210,
            width: 210,
            margin: const EdgeInsets.only(top: 10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(26),
              color: colorScheme.primary.withOpacity(0.08),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(isDark ? 0.35 : 0.14),
                  blurRadius: 24,
                  offset: const Offset(0, 12),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(26),
              child: (coverImage != null && coverImage!.isNotEmpty)
                  ? Image.network(coverImage!, fit: BoxFit.cover)
                  : Container(
                      color: colorScheme.primary.withOpacity(0.12),
                      child: Icon(
                        Icons.menu_book_rounded,
                        size: 80,
                        color: colorScheme.primary,
                      ),
                    ),
            ),
          ),

          const SizedBox(height: 20),

          // Title Info
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Column(
              children: [
                Text(
                  dayTitle,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                    color: textColor,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  lessonTitle,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 16,
                    color: textColor.withOpacity(0.7),
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 20),

          // Progress Bar
          ValueListenableBuilder<double>(
            valueListenable: progressListenable,
            builder: (context, progress, _) {
              final elapsed = Duration(
                seconds: (estimatedDuration.inSeconds * progress).round(),
              );
              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Column(
                  children: [
                    LinearProgressIndicator(
                      value: progress,
                      backgroundColor: colorScheme.primary.withOpacity(0.12),
                      valueColor: AlwaysStoppedAnimation<Color>(
                        colorScheme.primary,
                      ),
                      minHeight: 6,
                      borderRadius: BorderRadius.circular(3),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Text(
                          formatDuration(elapsed),
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: textColor.withOpacity(0.65),
                          ),
                        ),
                        const Spacer(),
                        Text(
                          formatDuration(estimatedDuration),
                          style: TextStyle(
                            fontSize: 12,
                            color: textColor.withOpacity(0.55),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              );
            },
          ),

          const SizedBox(height: 20),

          // Controls
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  color: colorScheme.primary.withOpacity(0.10),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<double>(
                    value: speechRate,
                    dropdownColor: colorScheme.surface,
                    style: TextStyle(
                      color: textColor,
                      fontWeight: FontWeight.w700,
                    ),
                    icon: Icon(Icons.speed_rounded, color: colorScheme.primary),
                    items: [0.3, 0.5, 0.75, 1.0, 1.25, 1.5]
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
                ),
              ),

              CircleAvatar(
                radius: 35,
                backgroundColor: colorScheme.primary,
                child: IconButton(
                  icon: Icon(
                    isPlaying ? Icons.pause : Icons.play_arrow,
                    size: 35,
                  ),
                  color: Colors.white,
                  onPressed: onPlayPause,
                ),
              ),

              IconButton(
                icon: const Icon(Icons.stop_circle_outlined, size: 35),
                color: colorScheme.error,
                onPressed: onStop,
              ),
            ],
          ),

          const SizedBox(height: 20),
          Divider(color: colorScheme.outline.withOpacity(0.18)),

          // 📅 Playlist Header
          Padding(
            padding: const EdgeInsets.only(left: 20, top: 10),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                "THIS WEEK'S LESSONS",
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 1.2,
                  color: textColor.withOpacity(0.55),
                ),
              ),
            ),
          ),

          // 📅 Scrollable Playlist
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
              itemCount: daysList.length,
              itemBuilder: (context, index) {
                final day = daysList[index];
                final isCurrent = index == activeIndex;
                return ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                  leading: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: isCurrent
                          ? colorScheme.primary.withOpacity(0.14)
                          : Colors.transparent,
                      shape: BoxShape.circle,
                    ),
                    child: Text(
                      "${index + 1}",
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: isCurrent
                            ? colorScheme.primary
                            : textColor.withOpacity(0.5),
                      ),
                    ),
                  ),
                  title: Text(
                    day.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: isCurrent ? colorScheme.primary : textColor,
                      fontWeight: isCurrent
                          ? FontWeight.bold
                          : FontWeight.normal,
                    ),
                  ),
                  trailing: isCurrent
                      ? Icon(Icons.equalizer, color: colorScheme.primary)
                      : null,
                  onTap: () {
                    if (!isCurrent) {
                      onDaySelected(index);
                    }
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

String wrapBibleReferences(
  String rawHtml,
  String Function(String) bookResolver,
) {
  final matches = BibleReferenceParser.referenceCandidateRegex
      .allMatches(rawHtml)
      .toList();
  if (matches.isEmpty) return rawHtml;

  final out = StringBuffer();
  int cursor = 0;
  bool linkedAny = false;

  for (final match in matches) {
    final start = match.start;
    final end = match.end;
    final reference = (match.group(1) ?? '').trim();
    if (reference.isEmpty || start < cursor) continue;

    final insideTag =
        rawHtml.lastIndexOf('<', start) > rawHtml.lastIndexOf('>', start);
    if (insideTag) continue;

    final parsed = BibleReferenceParser.parse(reference, bookResolver);
    if (parsed.isEmpty) continue;

    final bookId = (parsed['bookId'] ?? '').toString();
    final chapter = parsed['chapter'];
    if (bookId.isEmpty || chapter == null) continue;

    out.write(rawHtml.substring(cursor, start));
    final encodedRef = Uri.encodeComponent(
      reference.replaceAll('.', '').trim(),
    );
    out.write(
      '<a href="ssv://bible?verse=$encodedRef" style="text-decoration:none; color:#1A73E8; font-weight:bold;">$reference</a>',
    );
    linkedAny = true;
    cursor = end;
  }

  if (!linkedAny) return rawHtml;
  if (cursor < rawHtml.length) {
    out.write(rawHtml.substring(cursor));
  }
  return out.toString();
}

// ✅ NEW WIDGET: Handles Local Search + Remote Fetching
// ✅ PLACE THIS AT THE VERY BOTTOM OF reader_screen.dart, OUTSIDE OF ANY OTHER CLASS

class BibleVerseSheet extends StatefulWidget {
  final String reference;
  final String version;
  final reader.Day activeDay;
  final bool isDark;
  final String language;

  const BibleVerseSheet({
    super.key,
    required this.reference,
    required this.version,
    required this.activeDay,
    required this.isDark,
    required this.language,
  });

  @override
  State<BibleVerseSheet> createState() => _BibleVerseSheetState();
}

class _BibleVerseSheetState extends State<BibleVerseSheet> {
  late Future<String> _contentFuture;
  String _rawTextForCopy = "";
  String displayTitle = "";
  late BibleVersion _selectedVersion;

  @override
  void initState() {
    super.initState();
    _selectedVersion = _resolveVersion(widget.version);
    _contentFuture = _loadContent();
  }

  BibleVersion _resolveVersion(String version) {
    final normalized = version.trim().toLowerCase();
    if (normalized.contains('suv') || normalized.contains('swahili')) {
      return BibleVersion.suv;
    }
    if (normalized.contains('luo') || normalized.contains('dholuo')) {
      return BibleVersion.luo;
    }
    if (normalized.contains('new king james') ||
        normalized.contains('nkjv') ||
        normalized == 'new king james version') {
      return BibleVersion.nkjv;
    }
    if (normalized.contains('king james') ||
        normalized == 'kjv' ||
        normalized == 'king james version') {
      return BibleVersion.kjv;
    }
    for (final candidate in BibleVersion.values) {
      if (candidate.name.toLowerCase() == normalized ||
          candidate.label.toLowerCase() == normalized) {
        return candidate;
      }
    }
    return BibleVersion.nkjv;
  }

  Future<String> _loadContent() async {
    final localMatch = widget.activeDay.bible?.firstWhere((v) {
      String local = v.name.replaceAll(RegExp(r'\s+'), '').toLowerCase();
      String target = widget.reference
          .replaceAll(RegExp(r'\s+'), '')
          .toLowerCase();
      return local == target ||
          target.contains(local) ||
          local.contains(target);
    }, orElse: () => reader.BibleVerse(name: "", content: ""));

    if (localMatch != null && localMatch.content.isNotEmpty) {
      if (mounted) setState(() => displayTitle = widget.reference);
      return localMatch.content;
    }
    return await _fetchFromApi(widget.reference);
  }

  Future<String> _fetchFromApi(String refString) async {
    try {
      final api = BibleApiService();
      final normalizedRef = refString
          .replaceAll('\u00A0', ' ')
          .replaceAll('—', '-')
          .replaceAll('–', '-')
          .trim();

      // 1. ✅ Parse using our language-aware mapper
      Map<String, dynamic> p = BibleReferenceParser.parse(
        normalizedRef,
        _getApiBookId,
      );
      if (p.isEmpty) {
        final firstRef = _extractFirstBibleReference(normalizedRef);
        if (firstRef.isNotEmpty) {
          p = BibleReferenceParser.parse(firstRef, _getApiBookId);
        }
      }
      if (p.isEmpty) return "<i>Reference Not Found</i>";

      String bookId = (p['bookId'] ?? '').toString();
      int chapter = p['chapter'] is int ? p['chapter'] as int : 1;
      String verseString = (p['verseString'] ?? '').toString();
      final BibleVersion apiVersion = _selectedVersion;
      final String fullName = BibleApiService.displayBookName(
        bookId,
        version: apiVersion,
      );

      if (mounted) {
        setState(
          () => displayTitle = verseString.isEmpty
              ? "$fullName $chapter"
              : "$fullName $chapter:$verseString",
        );
      }

      Set<int> targetVerses = BibleReferenceParser.expandVerseString(
        verseString,
      );

      // 3. Fetch from Database
      String chapterId = "$bookId.$chapter";
      final verses = await api.fetchChapterVerses(
        chapterId,
        version: apiVersion,
      );

      if (verses.isEmpty) {
        return widget.language == 'sw'
            ? "<i>Maandishi hayakupatikana kwa $fullName $chapter.</i>"
            : "<i>No verses found for $fullName $chapter.</i>";
      }

      StringBuffer buffer = StringBuffer();
      bool foundAny = false;

      for (var v in verses) {
        String rawNum = v['number']?.toString() ?? "";
        int vNum = int.tryParse(rawNum.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;

        if (targetVerses.isEmpty || targetVerses.contains(vNum)) {
          foundAny = true;
          buffer.write(
            "<p><sup style='color:#7D2D3B; font-weight:bold; font-size:0.8em;'>$vNum</sup> ${v['text']}</p>",
          );
        }
      }

      if (!foundAny) {
        return widget.language == 'sw'
            ? "<i>Mistari haikupatikana.</i>"
            : "<i>Verses not found.</i>";
      }

      return buffer.toString();
    } catch (e) {
      debugPrint("Bible Fetch Error: $e");
      return widget.language == 'sw'
          ? "<i>Hitilafu imetokea wakati wa kupakia.</i>"
          : "<i>Error loading content.</i>";
    }
  }

  String _extractFirstBibleReference(String input) {
    return BibleReferenceParser.extractFirstValidReference(
          input,
          _getApiBookId,
        ) ??
        '';
  }

  String _getApiBookId(String rawName) {
    return BibleReferenceParser.resolveBookId(rawName);
  }

  @override
  Widget build(BuildContext context) {
    final appColors = Theme.of(context).extension<AppColors>();
    return Container(
      height: MediaQuery.of(context).size.height * 0.65,
      decoration: BoxDecoration(
        color: widget.isDark ? const Color(0xFF1E1E1E) : Colors.white,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(25)),
      ),
      child: Column(
        children: [
          // Drag Handle
          Container(
            margin: const EdgeInsets.symmetric(vertical: 12),
            width: 40,
            height: 4,
            decoration: BoxDecoration(
              color: widget.isDark ? Colors.white24 : Colors.black12,
              borderRadius: BorderRadius.circular(2),
            ),
          ),

          // --- HEADER ---
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 10, 0),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        displayTitle.isEmpty ? widget.reference : displayTitle,
                        style: TextStyle(
                          fontSize:
                              22, // Slightly larger to match your Bible header style
                          fontWeight: FontWeight.bold,
                          fontFamily: 'Georgia', // Matching the Bible font
                          color: widget.isDark ? Colors.white : Colors.black87,
                        ),
                      ),
                      Text(
                        "Sabbath School Bible",
                        style: TextStyle(fontSize: 12, color: Colors.grey[500]),
                      ),
                    ],
                  ),
                ),
                PopupMenuButton<BibleVersion>(
                  tooltip: "Switch Bible Version",
                  icon: Icon(
                    Icons.tune,
                    size: 22,
                    color: widget.isDark ? Colors.white70 : Colors.black54,
                  ),
                  onSelected: (version) {
                    setState(() {
                      _selectedVersion = version;
                      _contentFuture = _loadContent();
                    });
                  },
                  itemBuilder: (context) => BibleVersion.values
                      .map(
                        (version) => PopupMenuItem<BibleVersion>(
                          value: version,
                          child: Row(
                            children: [
                              Expanded(child: Text(version.label)),
                              if (_selectedVersion == version)
                                Icon(
                                  Icons.check_circle,
                                  size: 18,
                                  color: widget.isDark
                                      ? appColors!.accent
                                      : const Color(0xFF7D2D3B),
                                ),
                            ],
                          ),
                        ),
                      )
                      .toList(),
                ),
                // COPY BUTTON
                IconButton(
                  icon: const Icon(Icons.copy_all_rounded, size: 22),
                  onPressed: () {
                    if (_rawTextForCopy.isNotEmpty) {
                      Clipboard.setData(
                        ClipboardData(
                          text: "$displayTitle\n\n$_rawTextForCopy\n\n${AppShareInfo.appLinkLine}",
                        ),
                      );
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text("Verses copied"),
                          duration: Duration(seconds: 1),
                        ),
                      );
                    }
                  },
                ),
                IconButton(
                  icon: const Icon(Icons.close_rounded),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
          ),
          const Divider(),

          // --- CONTENT AREA ---
          Expanded(
            child: FutureBuilder<String>(
              future: _contentFuture,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const AppSkeletonLoader(
                    layout: SkeletonLayout.reader,
                    itemCount: 5,
                    padding: EdgeInsets.fromLTRB(24, 10, 24, 20),
                  );
                }

                final htmlData = snapshot.data ?? "";
                _rawTextForCopy = htmlData
                    .replaceAll(RegExp(r'<p>'), '\n')
                    .replaceAll(RegExp(r'<[^>]*>'), '')
                    .trim();

                return Column(
                  children: [
                    Expanded(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(24, 10, 24, 20),
                        child: HtmlWidget(
                          htmlData,
                          // ✅ Updated Styling to match Screenshot 1
                          textStyle: TextStyle(
                            fontSize: 20, // Adjusted for readability
                            height:
                                1.5, // Line spacing similar to your Bible screen
                            fontFamily:
                                'Georgia', // Set this to the exact font name used in your app
                            color: widget.isDark
                                ? Colors.grey[300]
                                : const Color(0xFF212121),
                          ),
                          // Optional: Custom styling for superscripts if needed
                          customStylesBuilder: (element) {
                            if (element.localName == 'sup') {
                              return {
                                'color':
                                    '#7D2D3B', // Matching your accent color
                                'font-weight': 'bold',
                                'font-size': '0.7em',
                                'margin-right': '4px',
                              };
                            }
                            return null;
                          },
                        ),
                      ),
                    ),

                    // READ FULL CHAPTER BUTTON
                    Padding(
                      padding: const EdgeInsets.all(16.0),
                      child: SizedBox(
                        width: double.infinity,
                        child: ElevatedButton.icon(
                          icon: const Icon(Icons.menu_book_rounded),
                          // ✅ Switch label text based on language
                          label: Text(
                            widget.language == 'sw'
                                ? "SOMA SURA NZIMA"
                                : "READ FULL CHAPTER",
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: widget.isDark
                                ? appColors!.surface
                                : const Color(0xFFF5F5F5),
                            foregroundColor: widget.isDark
                                ? Colors.white
                                : const Color(0xFF7D2D3B),
                            elevation: 0,
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          onPressed: () {
                            Navigator.pop(context);

                            // Parse 'displayTitle' (e.g., "Yohana 3:16")
                            final p = BibleReferenceParser.parse(
                              displayTitle,
                              _getApiBookId,
                            );

                            if (p.isNotEmpty) {
                              // ✅ Determine the correct Bible Version for the full reader screen
                              final targetVersion = _selectedVersion;
                              final chapterReference =
                                  BibleApiService.displayBookName(
                                    (p['bookId'] ?? '').toString(),
                                    version: targetVersion,
                                  );

                              Navigator.push(
                                context,
                                AppTransitions.slideUp(
                                  BibleReaderScreen(
                                    chapterId: "${p['bookId']}.${p['chapter']}",
                                    reference:
                                        "$chapterReference ${p['chapter']}",
                                    targetVerse: 1,
                                    version: targetVersion,
                                  ),
                                ),
                              );
                            }
                          },
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
