import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../providers/data_providers.dart';
import '../services/analytics_service.dart';
import '../theme/app_theme.dart';
import '../widgets/app_ui.dart';
import '../widgets/skeleton_loader.dart';
import 'alive_in_jesus_reader_screen.dart';
import 'reader_screen.dart';

class LessonListScreen extends ConsumerStatefulWidget {
  final String quarterlyId;
  final String quarterlyTitle;

  const LessonListScreen({
    super.key,
    required this.quarterlyId,
    required this.quarterlyTitle,
  });

  @override
  ConsumerState<LessonListScreen> createState() => _LessonListScreenState();
}

class _LessonListScreenState extends ConsumerState<LessonListScreen> {
  final Set<String> _downloadingLessonIds = <String>{};
  bool _isDownloadingAll = false;
  double _downloadAllProgress = 0;
  int _downloadAllTotal = 0;
  int _downloadAllCompleted = 0;

  String _normalizedQuarterlyId() {
    return widget.quarterlyId.contains('/')
        ? widget.quarterlyId.split('/').last
        : widget.quarterlyId;
  }

  String _normalizedLessonId(dynamic lesson, int index) {
    final lessonId = (lesson.id ?? '${index + 1}').toString();
    if (lessonId.contains('/')) {
      return lessonId.split('/').last.padLeft(2, '0');
    }
    return lessonId.padLeft(2, '0');
  }

  bool _isPdfStyleQuarterly() {
    final qid = widget.quarterlyId.toLowerCase();
    final title = widget.quarterlyTitle.toLowerCase();
    return qid.contains('-cc') ||
        title.contains('cornerstone') ||
        qid.contains('-rt') ||
        title.contains('real time') ||
        title.contains('real-time') ||
        qid.contains('-pp') ||
        title.contains('powerpoint') ||
        title.contains('junior');
  }

  String? _formatDateRange(dynamic lesson) {
    if (lesson.startDate == null || lesson.startDate.isEmpty) {
      return null;
    }

    try {
      final startDate = _parseDate(lesson.startDate);
      if (startDate == null) return null;

      DateTime? endDate;
      if (lesson.endDate != null && lesson.endDate.isNotEmpty) {
        endDate = _parseDate(lesson.endDate);
      }

      // If no end date, assume 7-day lesson (Sabbath to Sabbath)
      endDate ??= startDate.add(const Duration(days: 6));

      // Format: "Jan 1 - 7, 2026" if same month, or "Jan 1 - Feb 7, 2026" if different
      final dateFormat = DateFormat('MMM d');
      final yearFormat = DateFormat('yyyy');

      final startFormatted = dateFormat.format(startDate);
      final startYear = yearFormat.format(startDate);
      final endFormatted = dateFormat.format(endDate);
      final endYear = yearFormat.format(endDate);

      if (startDate.month == endDate.month && startDate.year == endDate.year) {
        // Same month: "Jan 1 - 7, 2026"
        final endDay = endDate.day;
        return '$startFormatted - $endDay, $startYear';
      } else {
        // Different months: "Jan 1 - Feb 7, 2026"
        return '$startFormatted - $endFormatted, $endYear';
      }
    } catch (_) {
      return null;
    }
  }

  DateTime? _parseDate(String rawDate) {
    if (rawDate.isEmpty) return null;

    final cleaned = rawDate.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (cleaned.isEmpty) return null;

    // Try ISO format first
    final isoParsed = DateTime.tryParse(cleaned);
    if (isoParsed != null) return isoParsed;

    // Try common date formats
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
      } catch (_) {
        continue;
      }
    }

    return null;
  }

  String _lessonIndexForDay(dynamic lesson, int index, int day) {
    final lang = ref.read(languageProvider);
    final cleanQuarterlyId = _normalizedQuarterlyId();
    final lessonId = _normalizedLessonId(lesson, index);
    if (_isPdfStyleQuarterly()) {
      return '$lang/$cleanQuarterlyId/$lessonId';
    }
    return '$lang/$cleanQuarterlyId/$lessonId/${day.toString().padLeft(2, '0')}';
  }

  Future<void> _openLesson(dynamic lesson, int index) async {
    AnalyticsService().logReadLesson(
      lessonTitle: lesson.title ?? 'Lesson ${index + 1}',
      date: widget.quarterlyId,
    );

    if (!mounted) return;
    if (_isPdfStyleQuarterly()) {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => AliveInJesusReaderScreen(
            lessonId: _lessonIndexForDay(lesson, index, 1),
            title: lesson.title ?? 'Lesson ${index + 1}',
          ),
        ),
      );
      return;
    }

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => ReaderScreen(
          lessonIndex: _lessonIndexForDay(lesson, index, 1),
          lessonTitle: lesson.title ?? 'Lesson ${index + 1}',
        ),
      ),
    );
  }

  Future<void> _downloadLessonWeek(dynamic lesson, int index) async {
    final lessonId =
        '${_normalizedQuarterlyId()}::${_normalizedLessonId(lesson, index)}';
    if (_downloadingLessonIds.contains(lessonId)) return;

    setState(() => _downloadingLessonIds.add(lessonId));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Downloading ${lesson.title ?? 'lesson'} for offline reading...',
        ),
      ),
    );

    // ✅ Prefetch parent lesson structure (list of days)
    final parentIndex = _lessonIndexForDay(lesson, index, 1).split('/').sublist(0, 3).join('/');
    try {
      await ref.read(lessonContentProvider(parentIndex).future);
    } catch (_) {}

    final int totalItems = _isPdfStyleQuarterly() ? 1 : 7;
    int successCount = 0;
    for (int day = 1; day <= totalItems; day++) {
      try {
        await ref.read(
          specificDayContentProvider(
            _lessonIndexForDay(lesson, index, day),
          ).future,
        );
        successCount++;
      } catch (_) {
        // Keep going so partial downloads still help offline use.
      }
    }

    if (!mounted) return;
    setState(() => _downloadingLessonIds.remove(lessonId));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: successCount == 7 ? Colors.green : Colors.orange,
        content: Text(
          successCount == totalItems
              ? 'Saved full week for offline reading.'
              : 'Saved $successCount of $totalItems items for offline reading.',
        ),
      ),
    );
  }

  Future<void> _downloadAllLessons(List<dynamic> lessons) async {
    if (_isDownloadingAll) return;

    setState(() {
      _isDownloadingAll = true;
      _downloadAllTotal = lessons.length;
      _downloadAllCompleted = 0;
      _downloadAllProgress = 0;
    });

    if (!mounted) return;
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => _DownloadAllProgressDialog(
        stream: Stream.periodic(
          const Duration(milliseconds: 200),
          (_) => _downloadAllProgress,
        ),
        onCancel: () {},
      ),
    );

    for (int i = 0; i < lessons.length; i++) {
      if (!_isDownloadingAll) break;
      await _downloadLessonWeek(lessons[i], i);
      if (!mounted) {
        _isDownloadingAll = false;
        return;
      }
      setState(() {
        _downloadAllCompleted = i + 1;
        _downloadAllProgress = (i + 1) / lessons.length;
      });
    }

    if (!mounted) return;
    setState(() => _isDownloadingAll = false);
    Navigator.of(context).pop();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: Colors.green,
        content: Text(
          _downloadAllCompleted == lessons.length
              ? 'All ${lessons.length} lessons downloaded for offline reading.'
              : 'Downloaded $_downloadAllCompleted of ${lessons.length} lessons.',
        ),
      ),
    );
  }

  Future<void> _showLessonActions(dynamic lesson, int index) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.chrome_reader_mode_outlined),
              title: const Text('Read in app'),
              onTap: () => Navigator.pop(context, 'read'),
            ),
            ListTile(
              leading: const Icon(Icons.download_for_offline_outlined),
              title: const Text('Download week offline'),
              onTap: () => Navigator.pop(context, 'download'),
            ),
          ],
        ),
      ),
    );

    switch (action) {
      case 'read':
        if (!mounted) return;
        if (_isPdfStyleQuarterly()) {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (context) => AliveInJesusReaderScreen(
                lessonId: _lessonIndexForDay(lesson, index, 1),
                title: lesson.title ?? 'Lesson ${index + 1}',
              ),
            ),
          );
          break;
        }
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (context) => ReaderScreen(
              lessonIndex: _lessonIndexForDay(lesson, index, 1),
              lessonTitle: lesson.title ?? 'Lesson ${index + 1}',
            ),
          ),
        );
        break;
      case 'download':
        await _downloadLessonWeek(lesson, index);
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final asyncLessons = ref.watch(lessonsProvider(widget.quarterlyId));

    return Scaffold(
      appBar: buildStandardAppBar(
        context: context,
        title: Text(widget.quarterlyTitle),
        actions: [
          if (asyncLessons is AsyncData && asyncLessons.hasValue)
            IconButton(
              icon: _isDownloadingAll
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.download_rounded),
              tooltip: 'Download All Lessons',
              onPressed: _isDownloadingAll
                  ? null
                  : () => _downloadAllLessons(
                        asyncLessons.value ?? [],
                      ),
            ),
        ],
      ),
      body: Center(
        child: Container(
          constraints: const BoxConstraints(maxWidth: 1200),
          padding: const EdgeInsets.symmetric(horizontal: AppTokens.spaceLg),
          child: asyncLessons.when(
            data: (lessons) {
              final rawQuarterlyCover =
                  'https://sabbath-school.adventech.io/api/v1/en/quarterlies/${widget.quarterlyId}/cover.png';

              return GridView.builder(
                padding: const EdgeInsets.symmetric(vertical: 30),
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: 280,
                  crossAxisSpacing: 20,
                  mainAxisSpacing: 20,
                  childAspectRatio: AppGridSpecs.contentCardAspectRatio,
                ),
                itemCount: lessons.length,
                itemBuilder: (context, index) {
                  final lesson = lessons[index];
                  String imageUrl = lesson.cover ?? rawQuarterlyCover;

                  if (!imageUrl.startsWith('http')) {
                    imageUrl =
                        'https://sabbath-school.adventech.io/api/v1/en/quarterlies/${widget.quarterlyId}/lessons/${lesson.id}/cover.png';
                  }

                  return _buildLessonCard(context, lesson, imageUrl, index);
                },
              );
            },
            loading: () =>
                const AppSkeletonLoader(layout: SkeletonLayout.cards),
            error: (err, stack) => AppEmptyState(
              icon: Icons.cloud_off_rounded,
              title: 'Connection Lost',
              subtitle:
                  "We couldn't load lessons right now. Check your internet and try again.",
              ctaLabel: 'Try Again',
              onPressed: () =>
                  ref.invalidate(lessonsProvider(widget.quarterlyId)),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLessonCard(
    BuildContext context,
    dynamic lesson,
    String imageUrl,
    int index,
  ) {
    final lessonId =
        '${_normalizedQuarterlyId()}::${_normalizedLessonId(lesson, index)}';
    final isDownloading = _downloadingLessonIds.contains(lessonId);

    return Semantics(
      button: true,
      label: 'Open ${lesson.title ?? "Lesson ${index + 1}"}',
      child: InkWell(
        onTap: () => _openLesson(lesson, index),
        onLongPress: () => _showLessonActions(lesson, index),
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
            child: Stack(
              children: [
                Positioned.fill(
                  child: AppNetworkCoverImage(
                    imageUrl: imageUrl,
                    borderRadius: BorderRadius.zero,
                    fallback: Container(
                      color: Colors.blueGrey[900],
                      child: const Icon(
                        Icons.broken_image,
                        color: Colors.white24,
                      ),
                    ),
                  ),
                ),
                Positioned.fill(
                  child: Container(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        stops: const [0.4, 1.0],
                        colors: [
                          Colors.transparent,
                          Colors.black.withValues(alpha: 0.9),
                        ],
                      ),
                    ),
                  ),
                ),
                if (isDownloading)
                  const Positioned(
                    top: 12,
                    right: 12,
                    child: SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(strokeWidth: 2.2),
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.all(12.0),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.end,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          'LESSON ${index + 1}',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        lesson.title ?? 'Lesson',
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          height: 1.2,
                        ),
                      ),
                      if (_formatDateRange(lesson) case String dateRange) ...[
                        const SizedBox(height: 6),
                        Text(
                          dateRange,
                          textAlign: TextAlign.center,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.w500,
                            height: 1.2,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DownloadAllProgressDialog extends StatelessWidget {
  final Stream<double> stream;
  final VoidCallback onCancel;

  const _DownloadAllProgressDialog({
    required this.stream,
    required this.onCancel,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: const Text('Downloading All Lessons'),
      content: StreamBuilder<double>(
        stream: stream,
        builder: (context, snapshot) {
          final progress = snapshot.data ?? 0;
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              LinearProgressIndicator(value: progress > 0 ? progress : null),
              const SizedBox(height: 16),
              Text(
                '${(progress * 100).toInt()}% complete',
                style: TextStyle(color: theme.colorScheme.onSurface),
              ),
            ],
          );
        },
      ),
    );
  }
}
