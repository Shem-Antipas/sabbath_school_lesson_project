import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_cached_pdfview/flutter_cached_pdfview.dart';
import 'package:url_launcher/url_launcher.dart';
import '../models/mission_quarterly.dart';
import '../services/mission_quarterly_service.dart';
import '../services/pdf_lesson_cache_service.dart';
import '../services/reading_streak_service.dart';
import '../widgets/skeleton_loader.dart';
import '../widgets/vertical_reading_progress_bar.dart';
import '../widgets/app_ui.dart';

class MissionQuarterlyReaderScreen extends StatefulWidget {
  final MissionQuarterlyIssue issue;
  final int initialPage;

  const MissionQuarterlyReaderScreen({
    super.key,
    required this.issue,
    this.initialPage = 0,
  });

  @override
  State<MissionQuarterlyReaderScreen> createState() =>
      _MissionQuarterlyReaderScreenState();
}

class _MissionQuarterlyReaderScreenState
    extends State<MissionQuarterlyReaderScreen> {
  final MissionQuarterlyService _service = MissionQuarterlyService();
  final PdfLessonCacheService _pdfCacheService = const PdfLessonCacheService(
    cacheFolderName: 'mission_quarterly_pdfs',
  );
  Future<List<MissionQuarterlyTopic>>? _tocFuture;
  late Future<File> _pdfFileFuture;
  PDFViewController? _pdfController;
  final ValueNotifier<double> _progressNotifier = ValueNotifier(0.0);
  bool _openedBrowserFallback = false;
  int _initialPage = 0; // flutter_cached_pdfview uses zero-based pages
  int _currentPage = 0;
  int _totalPages = 0;

  Color _appBarBackground(BuildContext context) {
    return Theme.of(context).appBarTheme.backgroundColor ??
        Theme.of(context).colorScheme.primary;
  }

  Color _appBarForeground(BuildContext context) {
    final bg = _appBarBackground(context);
    return ThemeData.estimateBrightnessForColor(bg) == Brightness.dark
        ? Colors.white
        : Colors.black;
  }

  @override
  void initState() {
    super.initState();
    _initialPage = widget.initialPage.clamp(0, 2000);
    _currentPage = _initialPage;
    _recordRead();
    _pdfFileFuture = _cachedPdfFileFuture();
  }

  @override
  void dispose() {
    _progressNotifier.dispose();
    super.dispose();
  }

  Future<List<MissionQuarterlyTopic>> _ensureTocFuture() {
    return _tocFuture ??= _service.fetchTopicsForIssue(widget.issue);
  }

  Future<File> _cachedPdfFileFuture() {
    return _pdfCacheService.getCachedOrDownload(
      widget.issue.pdfUrl,
      headers: MissionQuarterlyService.pdfRequestHeaders,
    );
  }

  Future<void> _openIssueLink(BuildContext context) async {
    final uri = Uri.tryParse(widget.issue.pdfUrl);
    if (uri == null) return;
    var launched = await launchUrl(uri, mode: LaunchMode.inAppBrowserView);
    if (!launched) {
      launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
    if (!launched && context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Could not open PDF link.')));
    }
  }

  bool _isCloudflarePdfError(Object? error) {
    return error.toString().contains('PDF download failed (525)');
  }

  void _openFallbackOnce(Object? error) {
    if (_openedBrowserFallback || !_isCloudflarePdfError(error)) return;
    _openedBrowserFallback = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _openIssueLink(context);
    });
  }

  void _showTopics() {
    final tocFuture = _ensureTocFuture();
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    showAppBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (context) {
        return SafeArea(
          child: FutureBuilder<List<MissionQuarterlyTopic>>(
            future: tocFuture,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const SizedBox(
                  height: 240,
                  child: AppSkeletonLoader(
                    layout: SkeletonLayout.list,
                    itemCount: 4,
                  ),
                );
              }

              final topics = snapshot.data ?? const <MissionQuarterlyTopic>[];
              if (topics.isEmpty) {
                return const SizedBox(
                  height: 220,
                  child: AppEmptyState(
                    icon: Icons.topic_outlined,
                    title: 'No Topic TOC Detected',
                    subtitle:
                        'This PDF has no detectable topic index yet. You can still read it normally.',
                    compact: true,
                  ),
                );
              }

              return SizedBox(
                height: MediaQuery.of(context).size.height * 0.75,
                child: Column(
                  children: [
                    const SizedBox(height: 10),
                    Container(
                      width: 46,
                      height: 5,
                      decoration: BoxDecoration(
                        color: colorScheme.onSurface.withValues(alpha: 0.35),
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Mission Topics',
                      style: textTheme.titleLarge?.copyWith(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Divider(color: colorScheme.outlineVariant),
                    Expanded(
                      child: ListView.separated(
                        itemCount: topics.length,
                        separatorBuilder: (_, __) => Divider(
                          height: 1,
                          color: colorScheme.outlineVariant,
                        ),
                        itemBuilder: (context, index) {
                          final topic = topics[index];
                          return ListTile(
                            leading: CircleAvatar(
                              backgroundColor: colorScheme.primaryContainer
                                  .withValues(alpha: 0.5),
                              child: Text(
                                '${topic.page}',
                                style: TextStyle(
                                  color: colorScheme.onPrimaryContainer,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                            title: Text(
                              topic.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: topic.subtitle.isEmpty
                                ? null
                                : Text(
                                    topic.subtitle,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                            trailing: Icon(
                              Icons.chevron_right,
                              color: colorScheme.onSurface.withValues(
                                alpha: 0.7,
                              ),
                            ),
                            onTap: () {
                              _goToPage((topic.page - 1).clamp(0, 2000));
                              Navigator.pop(context);
                            },
                          );
                        },
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        );
      },
    );
  }

  Future<void> _goToPage(int page) async {
    final target = page.clamp(0, 2000);
    _initialPage = target;
    _currentPage = target;
    _updatePdfProgress(target, _totalPages);
    final controller = _pdfController;
    if (controller != null) {
      await controller.setPage(target);
    }
  }

  void _updatePdfProgress(int? page, int? total) {
    _currentPage = page ?? _currentPage;
    _totalPages = total ?? _totalPages;
    _progressNotifier.value = _totalPages <= 0
        ? 0.0
        : ((_currentPage + 1) / _totalPages).clamp(0.0, 1.0);
    _recordRead();
  }

  void _recordRead() {
    ReadingStreakService.recordReadInBackground(
      source: 'mission',
      resourceId: widget.issue.pdfUrl,
      title: widget.issue.title,
      subtitle: widget.issue.humanDate,
      coverImage: widget.issue.coverUrl.trim().isEmpty
          ? 'assets/Images/mission-stories.png'
          : widget.issue.coverUrl,
      payload: {
        'audience': widget.issue.audience.name,
        'title': widget.issue.title,
        'year': widget.issue.year,
        'quarter': widget.issue.quarter,
        'humanDate': widget.issue.humanDate,
        'pdfUrl': widget.issue.pdfUrl,
        'sourceUrl': widget.issue.sourceUrl,
        'coverUrl': widget.issue.coverUrl.trim().isEmpty
            ? 'assets/Images/mission-stories.png'
            : widget.issue.coverUrl,
        'page': _currentPage,
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: _appBarBackground(context),
        foregroundColor: _appBarForeground(context),
        title: Text(
          widget.issue.title,
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.list_alt),
            tooltip: 'Topics',
            onPressed: _showTopics,
          ),
          IconButton(
            icon: const Icon(Icons.open_in_new),
            tooltip: 'Open issue',
            onPressed: () => _openIssueLink(context),
          ),
        ],
      ),
      body: Stack(
        children: [
          FutureBuilder<File>(
            future: _pdfFileFuture,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const AppSkeletonLoader(
                  layout: SkeletonLayout.reader,
                  itemCount: 9,
                );
              }

              if (snapshot.hasError || !snapshot.hasData) {
                _openFallbackOnce(snapshot.error);
                final isCloudflarePdfError = _isCloudflarePdfError(
                  snapshot.error,
                );
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(
                          Icons.picture_as_pdf,
                          size: 52,
                          color: Colors.grey,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          isCloudflarePdfError
                              ? 'Opening this Mission issue securely.'
                              : 'Could not load this issue in-app.',
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          isCloudflarePdfError
                              ? 'Adventist Mission is blocking direct app PDF downloads on this network, so this issue will open in the in-app browser view.'
                              : '${snapshot.error ?? ''}',
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 10,
                          runSpacing: 10,
                          alignment: WrapAlignment.center,
                          children: [
                            ElevatedButton.icon(
                              onPressed: () {
                                setState(() {
                                  _openedBrowserFallback = false;
                                  _pdfFileFuture = _cachedPdfFileFuture();
                                });
                              },
                              icon: const Icon(Icons.refresh_rounded),
                              label: const Text('TRY AGAIN'),
                            ),
                            OutlinedButton(
                              onPressed: () => _openIssueLink(context),
                              child: const Text('OPEN ISSUE'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              }

              return KeyedSubtree(
                key: ValueKey('mission-pdf-file-${snapshot.data!.path}'),
                child: PDF(
                  defaultPage: _initialPage,
                  enableSwipe: true,
                  swipeHorizontal: false,
                  autoSpacing: true,
                  pageFling: true,
                  onViewCreated: (controller) {
                    _pdfController = controller;
                  },
                  onRender: (pages) {
                    _updatePdfProgress(_currentPage, pages);
                  },
                  onPageChanged: (page, total) {
                    _updatePdfProgress(page, total);
                  },
                ).fromPath(snapshot.data!.path),
              );
            },
          ),
          Positioned(
            right: 2,
            top: 0,
            bottom: 0,
            child: ValueListenableBuilder<double>(
              valueListenable: _progressNotifier,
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
    );
  }
}
