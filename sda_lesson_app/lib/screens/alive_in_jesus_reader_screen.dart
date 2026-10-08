import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_html/flutter_html.dart';
import 'package:flutter_cached_pdfview/flutter_cached_pdfview.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:http/http.dart' as http;
import 'package:syncfusion_flutter_pdf/pdf.dart';
import '../providers/data_providers.dart';
import '../models/lesson_content.dart';
import '../services/app_resume_state_service.dart';
import '../services/pdf_lesson_cache_service.dart';
import '../services/reading_streak_service.dart';
import '../widgets/skeleton_loader.dart';
import '../widgets/vertical_reading_progress_bar.dart';
import 'package:path_provider/path_provider.dart';
import 'dart:async';
import 'dart:io';
import 'dart:convert';

class AliveInJesusReaderScreen extends ConsumerStatefulWidget {
  final String lessonId;
  final String title;
  final String? pdfUrl;
  final int initialPage;

  const AliveInJesusReaderScreen({
    super.key,
    required this.lessonId,
    required this.title,
    this.pdfUrl,
    this.initialPage = 0,
  });

  @override
  ConsumerState<AliveInJesusReaderScreen> createState() =>
      _AliveInJesusReaderScreenState();
}

class _AliveInJesusReaderScreenState
    extends ConsumerState<AliveInJesusReaderScreen> {
  bool _forcePdfMode = false;
  bool _forceTextMode = false;
  final ScrollController _textScrollController = ScrollController();
  final ValueNotifier<double> _readingProgressNotifier = ValueNotifier(0.0);
  int _pdfCurrentPage = 0;
  int _pdfTotalPages = 0;
  String? _lastProgressKey;
  String? _pdfTextUrl;
  Future<LessonContent>? _pdfTextFuture;
  String? _pdfFileUrl;
  Future<File>? _pdfFileFuture;
  String _streakCoverImage = '';
  double _pdfDownloadProgress = 0;
  final PdfLessonCacheService _pdfCacheService = const PdfLessonCacheService();
  final int _resumeSession = AppResumeStateService.claimResumeSession();

  @override
  void initState() {
    super.initState();
    _pdfCurrentPage = widget.initialPage.clamp(0, 2000);
    _recordReadingStreak(page: _pdfCurrentPage);
    _textScrollController.addListener(_updateTextProgress);
    _saveAliveInJesusResumeResource();
  }

  @override
  void dispose() {
    _textScrollController.removeListener(_updateTextProgress);
    _textScrollController.dispose();
    _readingProgressNotifier.dispose();
    unawaited(
      AppResumeStateService.clearResourceIfMatches(
        type: 'alive_in_jesus',
        idKey: 'lessonId',
        idValue: widget.lessonId,
        session: _resumeSession,
      ).catchError((_) {}),
    );
    super.dispose();
  }

  void _saveAliveInJesusResumeResource() {
    unawaited(
      AppResumeStateService.saveResource(
        AppResumeResource(
          type: 'alive_in_jesus',
          tabIndex: 2,
          payload: {
            'lessonId': widget.lessonId,
            'title': widget.title,
            'pdfUrl': widget.pdfUrl,
            'page': _pdfCurrentPage,
          },
          savedAt: DateTime.now(),
        ),
        session: _resumeSession,
      ).catchError((_) {}),
    );
  }

  void _updateTextProgress() {
    if (!_textScrollController.hasClients) return;
    final max = _textScrollController.position.maxScrollExtent;
    final offset = _textScrollController.offset.clamp(0.0, max);
    final progress = max <= 0 ? 1.0 : (offset / max);
    _readingProgressNotifier.value = progress.clamp(0.0, 1.0);
  }

  void _resetTextProgress() {
    _readingProgressNotifier.value = 0.0;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _updateTextProgress();
    });
  }

  void _resetTextProgressIfNeeded(String key) {
    if (_lastProgressKey == key) return;
    _lastProgressKey = key;
    _resetTextProgress();
  }

  void _updatePdfProgress(int? page, int? totalPages) {
    final total = (totalPages ?? _pdfTotalPages).clamp(0, 10000);
    final current = (page ?? _pdfCurrentPage).clamp(0, 10000);
    if (!mounted) return;
    _pdfTotalPages = total;
    _pdfCurrentPage = current;
    if (_pdfTotalPages <= 0) {
      _readingProgressNotifier.value = 0.0;
    } else {
      _readingProgressNotifier.value = ((_pdfCurrentPage + 1) / _pdfTotalPages)
          .clamp(0.0, 1.0);
    }
    _recordReadingStreak(page: _pdfCurrentPage);
    _saveAliveInJesusResumeResource();
  }

  void _recordReadingStreak({String? coverImage, int? page}) {
    final cleanCover = coverImage?.trim();
    if (cleanCover != null && cleanCover.isNotEmpty) {
      _streakCoverImage = cleanCover;
    }
    ReadingStreakService.recordReadInBackground(
      source: 'alive_in_jesus',
      resourceId: widget.lessonId,
      title: widget.title,
      coverImage: _streakCoverImage.isEmpty
          ? 'assets/Images/lesson.png'
          : _streakCoverImage,
      payload: {
        'lessonId': widget.lessonId,
        'title': widget.title,
        'pdfUrl': widget.pdfUrl,
        'coverImage': _streakCoverImage.isEmpty
            ? 'assets/Images/lesson.png'
            : _streakCoverImage,
        'page': page,
      },
    );
  }

  bool _isDayOrSegmentRequest(String lessonId) {
    final parts = lessonId.split('/').where((e) => e.isNotEmpty).toList();
    return parts.length >= 4;
  }

  String _baseLessonPath(String lessonId) {
    final parts = lessonId.split('/').where((e) => e.isNotEmpty).toList();
    if (parts.length >= 3) {
      return '${parts[0]}/${parts[1]}/${parts[2]}';
    }
    return lessonId;
  }

  String _compressDuplicateSegments(String raw) {
    final parts = raw.split('/').where((e) => e.isNotEmpty).toList();
    if (parts.isEmpty) return raw;

    final out = <String>[];
    for (final part in parts) {
      if (out.isNotEmpty && out.last == part) continue;
      out.add(part);
    }
    return out.join('/');
  }

  String _normalizeResourcePath(String raw) {
    final value = raw.trim();
    if (value.isEmpty) return value;

    String path = value;
    if (value.startsWith('http://') || value.startsWith('https://')) {
      final uri = Uri.tryParse(value);
      path = uri?.path ?? value;
    }

    path = path.replaceAll(RegExp(r'^/+|/+$'), '');
    final parts = path.split('/').where((e) => e.isNotEmpty).toList();
    if (parts.length >= 4 && parts[1].toLowerCase() == 'aij') {
      // Convert en/aij/2026-01-pr/01[/segment] -> en/2026-01-pr/01[/segment]
      final tail = parts.sublist(3).join('/');
      return tail.isEmpty
          ? '${parts[0]}/${parts[2]}'
          : '${parts[0]}/${parts[2]}/$tail';
    }
    return path;
  }

  Future<File?> _getCacheFile(String lessonId) async {
    try {
      final directory = await getApplicationDocumentsDirectory();
      final lang = ref.read(languageProvider);
      final safeId = lessonId.replaceAll('/', '_');
      final fileName = "${lang}_aij_$safeId.json";
      return File('${directory.path}/$fileName');
    } catch (e) {
      debugPrint("AIJ cache file error: $e");
      return null;
    }
  }

  Future<LessonContent?> _readCachedLesson(String lessonId) async {
    try {
      final file = await _getCacheFile(lessonId);
      if (file == null || !(await file.exists())) return null;
      final raw = await file.readAsString();
      final decoded = json.decode(raw);
      if (decoded is Map<String, dynamic>) {
        return LessonContent.fromJson(decoded);
      }
    } catch (e) {
      debugPrint("AIJ cache read error: $e");
    }
    return null;
  }

  Future<void> _writeCachedLesson(
    String lessonId,
    LessonContent content,
  ) async {
    try {
      final file = await _getCacheFile(lessonId);
      if (file == null) return;
      await file.writeAsString(jsonEncode(content.toJson()));
    } catch (e) {
      debugPrint("AIJ cache write error: $e");
    }
  }

  Future<File?> _getPdfTextCacheFile(String pdfUrl) async {
    try {
      final directory = await getApplicationDocumentsDirectory();
      final lang = ref.read(languageProvider);
      final safeId = _stableCacheKey(pdfUrl);
      return File('${directory.path}/${lang}_aij_pdf_text_$safeId.json');
    } catch (e) {
      debugPrint("AIJ PDF text cache file error: $e");
      return null;
    }
  }

  String _stableCacheKey(String value) =>
      _pdfCacheService.stableCacheKey(value);

  Future<File> _cachedPdfFileFuture(String pdfUrl) {
    if (_pdfFileUrl == pdfUrl && _pdfFileFuture != null) {
      return _pdfFileFuture!;
    }
    _pdfFileUrl = pdfUrl;
    _pdfDownloadProgress = 0;
    _pdfFileFuture = _getCachedOrDownloadPdf(pdfUrl);
    return _pdfFileFuture!;
  }

  Future<File> _getCachedOrDownloadPdf(String pdfUrl) async {
    return _pdfCacheService.getCachedOrDownload(
      pdfUrl,
      onProgress: (progress) {
        if (!mounted) return;
        setState(() => _pdfDownloadProgress = progress);
      },
    );
  }

  Future<LessonContent?> _readCachedPdfText(String pdfUrl) async {
    try {
      final file = await _getPdfTextCacheFile(pdfUrl);
      if (file == null || !(await file.exists())) return null;
      final raw = await file.readAsString();
      final decoded = json.decode(raw);
      if (decoded is Map<String, dynamic>) {
        return LessonContent.fromJson(decoded);
      }
    } catch (e) {
      debugPrint("AIJ PDF text cache read error: $e");
    }
    return null;
  }

  Future<void> _writeCachedPdfText(String pdfUrl, LessonContent content) async {
    try {
      final file = await _getPdfTextCacheFile(pdfUrl);
      if (file == null) return;
      await file.writeAsString(jsonEncode(content.toJson()));
    } catch (e) {
      debugPrint("AIJ PDF text cache write error: $e");
    }
  }

  Future<LessonContent> _pdfTextContentFuture(String pdfUrl) {
    if (_pdfTextUrl == pdfUrl && _pdfTextFuture != null) {
      return _pdfTextFuture!;
    }
    _pdfTextUrl = pdfUrl;
    _pdfTextFuture = _extractPdfTextContent(pdfUrl);
    return _pdfTextFuture!;
  }

  Future<LessonContent> _extractPdfTextContent(String pdfUrl) async {
    final cached = await _readCachedPdfText(pdfUrl);
    if (cached != null && (cached.content ?? '').trim().isNotEmpty) {
      return cached;
    }

    final response = await http
        .get(Uri.parse(pdfUrl))
        .timeout(const Duration(seconds: 45));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('PDF download failed (${response.statusCode})');
    }

    final document = PdfDocument(inputBytes: response.bodyBytes);
    String rawText;
    try {
      rawText = _extractPdfTextByPage(document);
    } finally {
      document.dispose();
    }

    final html = _pdfPlainTextToHtml(rawText);
    if (html.trim().isEmpty) {
      throw Exception('No extractable text found in this PDF.');
    }

    final content = LessonContent(
      id: pdfUrl,
      title: widget.title,
      content: html,
      pdf: pdfUrl,
      days: const <Day>[],
    );
    await _writeCachedPdfText(pdfUrl, content);
    return content;
  }

  String _extractPdfTextByPage(PdfDocument document) {
    final extractor = PdfTextExtractor(document);
    final pages = <String>[];

    for (var i = 0; i < document.pages.count; i++) {
      try {
        final pageText = extractor.extractText(
          startPageIndex: i,
          endPageIndex: i,
          layoutText: true,
        );
        if (pageText.trim().isNotEmpty) pages.add(pageText);
      } catch (_) {
        // If a single page fails, keep extracting the remaining pages.
      }
    }

    if (pages.isNotEmpty) return pages.join('\n\n');
    return extractor.extractText(layoutText: true);
  }

  String _pdfPlainTextToHtml(String rawText) {
    final normalized = rawText
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n')
        .replaceAll('\u00a0', ' ')
        .replaceAll(RegExp(r'[ \t]+'), ' ');
    final lines = normalized
        .split('\n')
        .map(_cleanPdfLine)
        .where((line) => !_shouldDropPdfLine(line))
        .toList();
    final html = StringBuffer();
    final paragraph = <String>[];
    const escape = HtmlEscape(HtmlEscapeMode.element);

    void flushParagraph() {
      final text = paragraph.join(' ').replaceAll(RegExp(r'\s+'), ' ').trim();
      paragraph.clear();
      if (text.isEmpty) return;
      html.writeln('<p>${escape.convert(text)}</p>');
    }

    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      if (line.isEmpty) {
        flushParagraph();
        continue;
      }

      if (_looksLikePdfHeading(line)) {
        flushParagraph();
        html.writeln('<h2>${escape.convert(line)}</h2>');
        continue;
      }

      if (paragraph.isNotEmpty && paragraph.last.endsWith('-')) {
        paragraph[paragraph.length - 1] =
            '${paragraph.last.substring(0, paragraph.last.length - 1)}$line';
      } else {
        paragraph.add(line);
      }

      final next = (i + 1) < lines.length ? lines[i + 1] : '';
      if (_shouldFlushPdfParagraph(line, next)) {
        flushParagraph();
      }
    }

    flushParagraph();
    return html.toString();
  }

  String _cleanPdfLine(String line) {
    return line.replaceAll(RegExp(r'\s+'), ' ').replaceAll('•', '-').trim();
  }

  bool _shouldDropPdfLine(String line) {
    if (line.isEmpty) return false;
    final lower = line.toLowerCase();
    if (RegExp(r'^\d{1,3}$').hasMatch(line)) return true;
    if (lower.contains('downloaded from')) return true;
    if (lower.contains('sabbath-school.adventech.io')) return true;
    if (lower.startsWith('http://') || lower.startsWith('https://')) {
      return true;
    }
    return false;
  }

  bool _looksLikePdfHeading(String line) {
    if (line.length > 100) return false;
    if (RegExp(
      r'^(lesson|student|teacher|parent|handouts|quarter|introduction|little devotions|memory text|read for|sabbath|sunday|monday|tuesday|wednesday|thursday|friday)\b',
      caseSensitive: false,
    ).hasMatch(line)) {
      return true;
    }
    if (RegExp(r'^\d+\s*[-.)]\s+[A-Z]').hasMatch(line)) return true;
    final letters = line.replaceAll(RegExp(r'[^A-Za-z]'), '');
    if (letters.length < 4) return false;
    return letters == letters.toUpperCase();
  }

  bool _shouldFlushPdfParagraph(String line, String next) {
    if (next.isEmpty) return true;
    if (_looksLikePdfHeading(next)) return true;
    if (RegExp(r'^[\-•]\s+').hasMatch(next)) return true;
    if (RegExp(r'^\d+\s*[-.)]\s+').hasMatch(next)) return true;
    if (RegExp(r'[.!?;:)"”’]$').hasMatch(line)) return true;

    // Short standalone PDF lines are usually captions or section labels, not
    // wrapped paragraphs. Keep them readable instead of merging them into
    // unrelated body text.
    if (line.length <= 36 && RegExp(r'^[A-Z]').hasMatch(next)) return true;
    return false;
  }

  String _resolveSectionTargetId(Day section) {
    final current = widget.lessonId.trim();
    final sectionId = section.id.trim();
    final sectionIndex = section.index.trim();

    if (sectionId.startsWith('en/') || sectionId.startsWith('sw/')) {
      return _normalizeResourcePath(sectionId);
    }
    if (sectionIndex.startsWith('en/') || sectionIndex.startsWith('sw/')) {
      return _normalizeResourcePath(sectionIndex);
    }

    final base = _baseLessonPath(current);
    final chosen = sectionId.isNotEmpty ? sectionId : sectionIndex;
    if (chosen.isEmpty) return current;

    final normalizedChosen = _compressDuplicateSegments(
      _normalizeResourcePath(chosen),
    );
    if (normalizedChosen.startsWith('en/') ||
        normalizedChosen.startsWith('sw/')) {
      return normalizedChosen;
    }

    if (_isDayOrSegmentRequest(current)) {
      // Replace current day/segment instead of appending repeatedly.
      final leaf =
          normalizedChosen.split('/').where((e) => e.isNotEmpty).isEmpty
          ? normalizedChosen
          : normalizedChosen.split('/').where((e) => e.isNotEmpty).last;
      if (leaf.isEmpty) return current;
      return '$base/$leaf';
    }
    return '$current/$normalizedChosen';
  }

  LessonContent _materializeDeepRequestContent(LessonContent content) {
    if (!_isDayOrSegmentRequest(widget.lessonId)) return content;
    if ((content.content ?? '').trim().isNotEmpty) return content;
    final days = content.days ?? const <Day>[];
    if (days.isEmpty) return content;

    final requested = widget.lessonId
        .split('/')
        .where((e) => e.isNotEmpty)
        .last
        .toLowerCase();
    if (requested.isEmpty) return content;

    Day? matched;
    for (final day in days) {
      final id = day.id.trim().toLowerCase();
      final index = day.index.trim().toLowerCase();
      if (id == requested ||
          index == requested ||
          id.endsWith('/$requested') ||
          index.endsWith('/$requested')) {
        matched = day;
        break;
      }
    }

    if (matched == null) {
      for (final day in days) {
        if (day.content.trim().isNotEmpty) {
          matched = day;
          break;
        }
      }
    }

    if (matched == null || matched.content.trim().isEmpty) return content;

    return LessonContent(
      lesson: content.lesson,
      days: content.days,
      id: content.id,
      title: matched.title.isNotEmpty ? matched.title : content.title,
      subtitle: content.subtitle,
      date: matched.date.isNotEmpty ? matched.date : content.date,
      content: matched.content,
      index: content.index,
      cover: content.cover,
      pdf: content.pdf,
    );
  }

  int _findCurrentDayIndex(List<Day> days) {
    final requested = widget.lessonId
        .split('/')
        .where((e) => e.isNotEmpty)
        .last
        .toLowerCase();
    if (requested.isEmpty) return 0;

    for (int i = 0; i < days.length; i++) {
      final id = days[i].id.trim().toLowerCase();
      final index = days[i].index.trim().toLowerCase();
      if (id == requested ||
          index == requested ||
          id.endsWith('/$requested') ||
          index.endsWith('/$requested')) {
        return i;
      }
    }
    return 0;
  }

  void _navigateToRelativeDay(List<Day> days, int index) {
    final safeIndex = index.clamp(0, days.length - 1);
    final day = days[safeIndex];
    final targetId = _resolveSectionTargetId(day);
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(
        builder: (context) =>
            AliveInJesusReaderScreen(lessonId: targetId, title: day.title),
      ),
    );
  }

  Widget _buildDayNavigationBar(
    List<Day> days,
    int activeIndex,
    Color primaryColor,
  ) {
    if (days.length <= 1) return const SizedBox.shrink();
    final hasPrev = activeIndex > 0;
    final hasNext = activeIndex < days.length - 1;

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
      decoration: BoxDecoration(
        color: Theme.of(context).scaffoldBackgroundColor,
        border: Border(
          top: BorderSide(color: primaryColor.withValues(alpha: 0.2)),
        ),
      ),
      child: SafeArea(
        top: false,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            if (hasPrev)
              ElevatedButton.icon(
                onPressed: () => _navigateToRelativeDay(days, activeIndex - 1),
                icon: const Icon(Icons.arrow_back_ios, size: 14),
                label: const Text("Prev"),
              )
            else
              const SizedBox(width: 80),
            Text(
              "${activeIndex + 1} / ${days.length}",
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
            ),
            if (hasNext)
              ElevatedButton.icon(
                onPressed: () => _navigateToRelativeDay(days, activeIndex + 1),
                icon: const Icon(Icons.arrow_forward_ios, size: 14),
                label: const Text("Next"),
              )
            else
              const SizedBox(width: 80),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final primaryColor = colorScheme.primary;
    final shouldFetchLesson = widget.lessonId.isNotEmpty;
    final asyncContent = shouldFetchLesson
        ? ref.watch(lessonContentProvider(widget.lessonId))
        : AsyncValue<LessonContent>.data(LessonContent(days: []));

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: AppBar(
        title: Text(
          widget.title,
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
        ),
        backgroundColor: primaryColor,
        foregroundColor: colorScheme.onPrimary,
        elevation: 0,
        actions: [
          asyncContent.maybeWhen(
            data: (content) {
              final hasPdf =
                  (content.pdf != null && content.pdf!.isNotEmpty) ||
                  (widget.pdfUrl != null && widget.pdfUrl!.isNotEmpty);
              if (hasPdf) {
                final explicitPdfOpen =
                    widget.pdfUrl != null &&
                    widget.pdfUrl!.trim().startsWith('http');
                final currentlyPdf =
                    _forcePdfMode || (explicitPdfOpen && !_forceTextMode);
                return TextButton.icon(
                  icon: Icon(
                    currentlyPdf ? Icons.article : Icons.picture_as_pdf,
                    color: colorScheme.onPrimary,
                  ),
                  label: Text(
                    currentlyPdf ? "Read as Text" : "Read PDF",
                    style: TextStyle(color: colorScheme.onPrimary),
                  ),
                  onPressed: () {
                    setState(() {
                      if (currentlyPdf) {
                        _forcePdfMode = false;
                        _forceTextMode = true;
                        _resetTextProgress();
                      } else {
                        _forcePdfMode = true;
                        _forceTextMode = false;
                        _readingProgressNotifier.value = 0.0;
                      }
                    });
                  },
                );
              }
              return const SizedBox.shrink();
            },
            orElse: () => const SizedBox.shrink(),
          ),
        ],
      ),
      body: asyncContent.when(
        loading: () {
          if (!shouldFetchLesson) {
            return const AppSkeletonLoader(
              layout: SkeletonLayout.reader,
              itemCount: 8,
            );
          }
          return FutureBuilder<LessonContent?>(
            future: _readCachedLesson(widget.lessonId),
            builder: (context, snapshot) {
              final cached = snapshot.data;
              if (cached != null) {
                return _buildReaderFallbackFromCache(cached);
              }
              return const AppSkeletonLoader(
                layout: SkeletonLayout.reader,
                itemCount: 8,
              );
            },
          );
        },
        error: (err, stack) {
          if (!shouldFetchLesson) {
            return Center(child: Text("Error: $err"));
          }
          return FutureBuilder<LessonContent?>(
            future: _readCachedLesson(widget.lessonId),
            builder: (context, snapshot) {
              final cached = snapshot.data;
              if (cached == null) {
                return Center(child: Text("Error: $err"));
              }
              return _buildReaderFallbackFromCache(cached);
            },
          );
        },
        data: (content) {
          if (shouldFetchLesson) {
            _writeCachedLesson(widget.lessonId, content);
          }
          final effectiveContent = _materializeDeepRequestContent(content);
          final String? pdfUrl =
              (effectiveContent.pdf != null &&
                  effectiveContent.pdf!.startsWith('http'))
              ? effectiveContent.pdf
              : (widget.pdfUrl != null && widget.pdfUrl!.startsWith('http'))
              ? widget.pdfUrl
              : null;

          if (!shouldFetchLesson && pdfUrl != null) {
            if (_forceTextMode) {
              return _buildPdfTextView(pdfUrl, primaryColor);
            }
            return _buildPdfViewer(pdfUrl);
          }

          final bool hasDays =
              effectiveContent.days != null &&
              effectiveContent.days!.isNotEmpty;
          final bool hasText =
              effectiveContent.content != null &&
              effectiveContent.content!.trim().isNotEmpty;
          final bool hasPdf = pdfUrl != null;
          final bool explicitPdfOpen =
              widget.pdfUrl != null && widget.pdfUrl!.trim().startsWith('http');
          final bool isDeepRequest = _isDayOrSegmentRequest(widget.lessonId);
          final bool preferReaderForDeepRequest = isDeepRequest && hasText;
          final int activeIndex = hasDays
              ? _findCurrentDayIndex(effectiveContent.days!)
              : 0;

          if ((_forcePdfMode || (explicitPdfOpen && !_forceTextMode)) &&
              hasPdf) {
            return _buildPdfViewer(pdfUrl);
          }

          if (_forceTextMode) {
            if (preferReaderForDeepRequest) {
              _resetTextProgressIfNeeded(
                "text|${widget.lessonId}|${effectiveContent.date ?? ''}",
              );
              return Column(
                children: [
                  Expanded(
                    child: _buildReaderView(effectiveContent, primaryColor),
                  ),
                  _buildDayNavigationBar(
                    effectiveContent.days!,
                    activeIndex,
                    primaryColor,
                  ),
                ],
              );
            }
            if (hasDays) {
              return _buildTableOfContents(
                context,
                effectiveContent.days!,
                primaryColor,
              );
            }
            if (hasText) {
              _resetTextProgressIfNeeded(
                "text|${widget.lessonId}|${effectiveContent.date ?? ''}",
              );
              return _buildReaderView(effectiveContent, primaryColor);
            }
            if (hasPdf) {
              return _buildPdfTextView(pdfUrl, primaryColor);
            }
            return _buildNoTextFallback(pdfUrl: pdfUrl);
          }

          if (preferReaderForDeepRequest) {
            _resetTextProgressIfNeeded(
              "text|${widget.lessonId}|${effectiveContent.date ?? ''}",
            );
            return Column(
              children: [
                Expanded(
                  child: _buildReaderView(effectiveContent, primaryColor),
                ),
                _buildDayNavigationBar(
                  effectiveContent.days!,
                  activeIndex,
                  primaryColor,
                ),
              ],
            );
          }

          if (hasDays) {
            return _buildTableOfContents(
              context,
              effectiveContent.days!,
              primaryColor,
            );
          }

          if (hasText) {
            _resetTextProgressIfNeeded(
              "text|${widget.lessonId}|${effectiveContent.date ?? ''}",
            );
            if (hasDays) {
              return Column(
                children: [
                  Expanded(
                    child: _buildReaderView(effectiveContent, primaryColor),
                  ),
                  _buildDayNavigationBar(
                    effectiveContent.days!,
                    activeIndex,
                    primaryColor,
                  ),
                ],
              );
            }
            return _buildReaderView(effectiveContent, primaryColor);
          }

          if (hasPdf) {
            return _buildPdfViewer(pdfUrl);
          }

          return Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  Icons.article_outlined,
                  size: 64,
                  color: colorScheme.onSurfaceVariant.withValues(alpha: 0.5),
                ),
                const SizedBox(height: 16),
                Text(
                  "No readable content found.",
                  style: TextStyle(
                    color: colorScheme.onSurfaceVariant,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildReaderFallbackFromCache(LessonContent cached) {
    final colorScheme = Theme.of(context).colorScheme;
    final primaryColor = colorScheme.primary;
    final effectiveContent = _materializeDeepRequestContent(cached);
    final bool hasDays =
        effectiveContent.days != null && effectiveContent.days!.isNotEmpty;
    final bool hasText =
        effectiveContent.content != null &&
        effectiveContent.content!.trim().isNotEmpty;
    final int activeIndex = hasDays
        ? _findCurrentDayIndex(effectiveContent.days!)
        : 0;
    if (hasDays) {
      return _buildTableOfContents(
        context,
        effectiveContent.days!,
        primaryColor,
      );
    }
    if (hasText) {
      _resetTextProgressIfNeeded(
        "cached|${widget.lessonId}|${effectiveContent.date ?? ''}",
      );
      if (hasDays) {
        return Column(
          children: [
            Expanded(child: _buildReaderView(effectiveContent, primaryColor)),
            _buildDayNavigationBar(
              effectiveContent.days!,
              activeIndex,
              primaryColor,
            ),
          ],
        );
      }
      return _buildReaderView(effectiveContent, primaryColor);
    }
    return _buildNoTextFallback();
  }

  // --- VIEW: READER (HTML Content) ---
  Widget _buildReaderView(LessonContent content, Color primaryColor) {
    _recordReadingStreak(coverImage: content.cover);
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bodyColor = isDark
        ? colorScheme.onSurface.withValues(alpha: 0.85)
        : colorScheme.onSurface;

    return Stack(
      children: [
        SingleChildScrollView(
          controller: _textScrollController,
          padding: const EdgeInsets.only(bottom: 50),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (content.cover != null && content.cover!.startsWith('http'))
                CachedNetworkImage(
                  imageUrl: content.cover!,
                  width: double.infinity,
                  height: 220,
                  fit: BoxFit.cover,
                  placeholder: (c, u) =>
                      Container(color: colorScheme.surfaceContainerHighest),
                  errorWidget: (c, u, e) => const SizedBox.shrink(),
                ),

              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20.0,
                  vertical: 24,
                ),
                child: Column(
                  children: [
                    Text(
                      content.title ?? widget.title,
                      textAlign: TextAlign.center,
                      style: textTheme.headlineSmall?.copyWith(
                        fontSize: 24,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 10),
                    if (content.date != null && content.date!.isNotEmpty)
                      Text(
                        content.date!,
                        style: TextStyle(
                          color: colorScheme.onSurfaceVariant,
                          fontWeight: FontWeight.bold,
                        ),
                      ),

                    const Divider(height: 30),

                    Html(
                      data: content.content ?? "",
                      style: {
                        "body": Style(
                          fontSize: FontSize(18.0),
                          lineHeight: const LineHeight(1.6),
                          color: bodyColor,
                          padding: HtmlPaddings.zero,
                          margin: Margins.zero,
                        ),
                        "h1": Style(
                          color: primaryColor,
                          fontSize: FontSize(22),
                        ),
                        "h2": Style(
                          color: primaryColor,
                          fontSize: FontSize(20),
                          margin: Margins.only(top: 20),
                        ),
                        "blockquote": Style(
                          backgroundColor: isDark
                              ? colorScheme.surfaceContainerHigh
                              : colorScheme.surfaceContainerLowest,
                          padding: HtmlPaddings.all(12),
                          border: Border(
                            left: BorderSide(color: primaryColor, width: 4),
                          ),
                        ),
                      },
                    ),
                  ],
                ),
              ),
            ],
          ),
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
  }

  // --- VIEW: TABLE OF CONTENTS ---
  Widget _buildTableOfContents(
    BuildContext context,
    List<Day> sections,
    Color primaryColor,
  ) {
    return ListView.separated(
      padding: const EdgeInsets.symmetric(vertical: 10),
      itemCount: sections.length,
      separatorBuilder: (_, _) => const Divider(height: 1),
      itemBuilder: (context, index) {
        final section = sections[index];
        return ListTile(
          leading: CircleAvatar(
            backgroundColor: primaryColor.withValues(alpha: 0.1),
            child: Text(
              "${index + 1}",
              style: TextStyle(
                color: primaryColor,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          title: Text(
            section.title,
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
          subtitle: (section.date.isNotEmpty) ? Text(section.date) : null,
          trailing: const Icon(Icons.arrow_forward_ios, size: 14),
          onTap: () {
            final targetId = _resolveSectionTargetId(section);
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (context) => AliveInJesusReaderScreen(
                  lessonId: targetId,
                  title: section.title,
                ),
              ),
            ).then((_) {
              // The section has been closed; this lesson is visible again.
              if (mounted) _saveAliveInJesusResumeResource();
            });
          },
        );
      },
    );
  }

  // --- VIEW: PDF VIEWER ---
  Widget _buildPdfViewer(String? url) {
    if (url == null || url.isEmpty) {
      return _buildNoTextFallback();
    }

    return Stack(
      children: [
        FutureBuilder<File>(
          future: _cachedPdfFileFuture(url),
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              final progress = _pdfDownloadProgress.clamp(0.0, 1.0);
              return Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 36),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.picture_as_pdf_rounded,
                        size: 52,
                        color: Theme.of(
                          context,
                        ).colorScheme.primary.withValues(alpha: 0.46),
                      ),
                      const SizedBox(height: 18),
                      Text(
                        progress > 0
                            ? 'Preparing PDF: ${(progress * 100).toStringAsFixed(0)}%'
                            : 'Preparing PDF...',
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                      const SizedBox(height: 12),
                      LinearProgressIndicator(
                        value: progress > 0 ? progress : null,
                      ),
                    ],
                  ),
                ),
              );
            }

            if (snapshot.hasError || !snapshot.hasData) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.error_outline_rounded, size: 44),
                      const SizedBox(height: 12),
                      Text(
                        'Could not load this PDF lesson.',
                        style: Theme.of(context).textTheme.titleMedium,
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '${snapshot.error ?? ''}',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      const SizedBox(height: 16),
                      FilledButton.icon(
                        onPressed: () {
                          setState(() {
                            _pdfFileUrl = null;
                            _pdfFileFuture = null;
                            _pdfDownloadProgress = 0;
                          });
                        },
                        icon: const Icon(Icons.refresh_rounded),
                        label: const Text('Try again'),
                      ),
                    ],
                  ),
                ),
              );
            }

            return KeyedSubtree(
              key: ValueKey('aij-pdf-file-${snapshot.data!.path}'),
              child: PDF(
                defaultPage: widget.initialPage.clamp(0, 2000),
                enableSwipe: true,
                swipeHorizontal: false,
                autoSpacing: true,
                pageFling: true,
                onRender: (pages) => _updatePdfProgress(0, pages),
                onPageChanged: (page, total) => _updatePdfProgress(page, total),
              ).fromPath(snapshot.data!.path),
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
  }

  Widget _buildPdfTextView(String pdfUrl, Color primaryColor) {
    return FutureBuilder<LessonContent>(
      future: _pdfTextContentFuture(pdfUrl),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const AppSkeletonLoader(
            layout: SkeletonLayout.reader,
            itemCount: 8,
          );
        }
        if (snapshot.hasError || !snapshot.hasData) {
          return _buildNoTextFallback(pdfUrl: pdfUrl);
        }
        _resetTextProgressIfNeeded("pdf-text|$pdfUrl");
        return _buildReaderView(snapshot.data!, primaryColor);
      },
    );
  }

  Widget _buildNoTextFallback({String? pdfUrl}) {
    final colorScheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24.0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.article_outlined,
              size: 52,
              color: colorScheme.primary.withValues(alpha: 0.55),
            ),
            const SizedBox(height: 14),
            Text(
              "Text could not be extracted from this PDF.",
              textAlign: TextAlign.center,
              style: TextStyle(
                color: colorScheme.onSurface,
                fontWeight: FontWeight.w700,
                fontSize: 16,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              "Open the PDF view for the original lesson layout.",
              textAlign: TextAlign.center,
              style: TextStyle(color: colorScheme.onSurfaceVariant),
            ),
            if (pdfUrl != null && pdfUrl.isNotEmpty) ...[
              const SizedBox(height: 18),
              FilledButton.icon(
                onPressed: () {
                  setState(() {
                    _forcePdfMode = true;
                    _forceTextMode = false;
                    _readingProgressNotifier.value = 0.0;
                  });
                },
                icon: const Icon(Icons.picture_as_pdf),
                label: const Text("Open PDF"),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
