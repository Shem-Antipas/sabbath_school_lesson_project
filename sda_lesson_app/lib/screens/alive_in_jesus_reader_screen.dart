import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_html/flutter_html.dart';
import 'package:flutter_cached_pdfview/flutter_cached_pdfview.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../providers/data_providers.dart';
import '../models/lesson_content.dart';
import '../widgets/skeleton_loader.dart';
import '../widgets/vertical_reading_progress_bar.dart';
import 'package:path_provider/path_provider.dart';
import 'dart:io';
import 'dart:convert';

class AliveInJesusReaderScreen extends ConsumerStatefulWidget {
  final String lessonId;
  final String title;
  final String? pdfUrl;

  const AliveInJesusReaderScreen({
    super.key,
    required this.lessonId,
    required this.title,
    this.pdfUrl,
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

  @override
  void initState() {
    super.initState();
    _textScrollController.addListener(_updateTextProgress);
  }

  @override
  void dispose() {
    _textScrollController.removeListener(_updateTextProgress);
    _textScrollController.dispose();
    _readingProgressNotifier.dispose();
    super.dispose();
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
    setState(() {
      _pdfTotalPages = total;
      _pdfCurrentPage = current;
      if (_pdfTotalPages <= 0) {
        _readingProgressNotifier.value = 0.0;
      } else {
        _readingProgressNotifier.value =
            ((_pdfCurrentPage + 1) / _pdfTotalPages).clamp(0.0, 1.0);
      }
    });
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
                return TextButton.icon(
                  icon: Icon(
                    _forcePdfMode ? Icons.article : Icons.picture_as_pdf,
                    color: colorScheme.onPrimary,
                  ),
                  label: Text(
                    _forcePdfMode ? "Read as Text" : "Read PDF",
                    style: TextStyle(color: colorScheme.onPrimary),
                  ),
                  onPressed: () {
                    setState(() {
                      if (_forcePdfMode) {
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
        loading: () => const AppSkeletonLoader(
          layout: SkeletonLayout.reader,
          itemCount: 8,
        ),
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
            return _buildPdfViewer(pdfUrl);
          }

          final bool hasDays =
              effectiveContent.days != null &&
              effectiveContent.days!.isNotEmpty;
          final bool hasText =
              effectiveContent.content != null &&
              effectiveContent.content!.trim().isNotEmpty;
          final bool hasPdf = pdfUrl != null;
          final bool isDeepRequest = _isDayOrSegmentRequest(widget.lessonId);
          final bool preferReaderForDeepRequest = isDeepRequest && hasText;
          final int activeIndex = hasDays
              ? _findCurrentDayIndex(effectiveContent.days!)
              : 0;

          if (_forcePdfMode && hasPdf) {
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
            return _buildNoTextFallback();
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
      separatorBuilder: (_, __) => const Divider(height: 1),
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
            );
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
        PDF(
          enableSwipe: true,
          swipeHorizontal: false,
          autoSpacing: true,
          pageFling: true,
          onRender: (pages) => _updatePdfProgress(0, pages),
          onPageChanged: (page, total) => _updatePdfProgress(page, total),
        ).fromUrl(
          url,
          placeholder: (progress) => Center(
            child: Text('Loading PDF: ${progress.toStringAsFixed(0)}%'),
          ),
          errorWidget: (error) =>
              const Center(child: Text("Could not load PDF.")),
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

  Widget _buildNoTextFallback() {
    final colorScheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24.0),
        child: Text(
          "Text view is not available for this PDF lesson yet.",
          textAlign: TextAlign.center,
          style: TextStyle(color: colorScheme.onSurfaceVariant),
        ),
      ),
    );
  }
}
