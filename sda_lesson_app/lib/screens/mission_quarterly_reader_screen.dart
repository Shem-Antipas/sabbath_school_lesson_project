import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_cached_pdfview/flutter_cached_pdfview.dart';
import 'package:flutter_html/flutter_html.dart';
import 'package:url_launcher/url_launcher.dart';
import '../models/mission_quarterly.dart';
import '../services/app_resume_state_service.dart';
import '../services/mission_quarterly_pdf_cache_service.dart';
import '../services/mission_quarterly_service.dart';
import '../services/reading_streak_service.dart';
import '../widgets/skeleton_loader.dart';
import '../widgets/vertical_reading_progress_bar.dart';
import '../widgets/app_ui.dart';

class MissionQuarterlyReaderScreen extends StatefulWidget {
  final MissionQuarterlyIssue issue;
  final int initialPage;
  final String? initialStoryId;
  final bool openOriginalPdf;
  final bool openCombinedStoriesPdf;

  const MissionQuarterlyReaderScreen({
    super.key,
    required this.issue,
    this.initialPage = 0,
    this.initialStoryId,
    this.openOriginalPdf = false,
    this.openCombinedStoriesPdf = false,
  });

  @override
  State<MissionQuarterlyReaderScreen> createState() =>
      _MissionQuarterlyReaderScreenState();
}

class _MissionQuarterlyReaderScreenState
    extends State<MissionQuarterlyReaderScreen> {
  final MissionQuarterlyService _service = MissionQuarterlyService();
  final MissionQuarterlyPdfCacheService _pdfCacheService =
      const MissionQuarterlyPdfCacheService();
  Future<List<MissionQuarterlyTopic>>? _tocFuture;
  Future<File>? _pdfFileFuture;
  Future<File>? _storyPdfFileFuture;
  Future<MissionQuarterlyStoryContent>? _storyContentFuture;
  MissionQuarterlyStory? _selectedStory;
  PDFViewController? _pdfController;
  final ValueNotifier<double> _progressNotifier = ValueNotifier(0.0);
  bool _openedBrowserFallback = false;
  bool _showingPdf = false;
  int _initialPage = 0; // flutter_cached_pdfview uses zero-based pages
  int _currentPage = 0;
  int _totalPages = 0;
  final int _resumeSession = AppResumeStateService.claimResumeSession();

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
    _initialPage = widget.initialPage.clamp(0, 2000).toInt();
    _currentPage = _initialPage;
    final initialStoryId = widget.initialStoryId?.trim();
    MissionQuarterlyStory? initialStory;
    if (initialStoryId != null && initialStoryId.isNotEmpty) {
      for (final story in widget.issue.stories) {
        if (story.id == initialStoryId) {
          initialStory = story;
          break;
        }
      }
    }

    if (initialStory != null) {
      _prepareSelectedStory(initialStory);
    } else if (widget.openCombinedStoriesPdf &&
        !widget.issue.hasOriginalPdf &&
        _hasStoryPdfBundle) {
      _showingPdf = true;
      _pdfFileFuture = _combinedStoryPdfFileFuture();
    } else if (widget.openOriginalPdf && widget.issue.hasOriginalPdf) {
      _showingPdf = true;
      _pdfFileFuture = _cachedPdfFileFuture();
    } else if (widget.issue.stories.isNotEmpty) {
      _prepareSelectedStory(widget.issue.stories.first);
    } else if (widget.issue.hasOriginalPdf) {
      _showingPdf = true;
      _pdfFileFuture = _cachedPdfFileFuture();
    }
    _recordRead();
    _saveMissionResumeResource();
  }

  bool get _hasStoryPdfBundle =>
      widget.issue.stories.any((story) => story.hasPdf);

  bool get _shouldShowStoryBundlePdf =>
      _showingPdf && !widget.issue.hasOriginalPdf && _hasStoryPdfBundle;

  @override
  void dispose() {
    _progressNotifier.dispose();
    unawaited(
      AppResumeStateService.clearResourceIfMatches(
        type: 'mission',
        idKey: 'issueId',
        idValue: widget.issue.effectiveId,
        session: _resumeSession,
      ).catchError((_) {}),
    );
    super.dispose();
  }

  Future<List<MissionQuarterlyTopic>> _ensureTocFuture() {
    return _tocFuture ??= _service.fetchTopicsForIssue(widget.issue);
  }

  Future<File> _cachedPdfFileFuture() {
    return _pdfCacheService.cacheIssuePdf(widget.issue);
  }

  Future<File> _cachedStoryPdfFileFuture(MissionQuarterlyStory story) {
    return _pdfCacheService.cacheStoryPdf(story);
  }

  Future<File> _combinedStoryPdfFileFuture() {
    return _pdfCacheService.cacheCombinedStoriesPdf(widget.issue);
  }

  Future<void> _openIssueLink(BuildContext context) async {
    await _openPdfLink(context, widget.issue.effectivePdfUrl.trim());
  }

  Future<void> _openPdfLink(BuildContext context, String pdfUrl) async {
    if (pdfUrl.isEmpty) return;
    final uri = Uri.tryParse(pdfUrl);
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

  void _openFallbackOnce(Object? error, {String pdfUrl = ''}) {
    if (_openedBrowserFallback || !_isCloudflarePdfError(error)) return;
    _openedBrowserFallback = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        final fallbackUrl = pdfUrl.trim().isNotEmpty
            ? pdfUrl.trim()
            : widget.issue.effectivePdfUrl.trim();
        _openPdfLink(context, fallbackUrl);
      }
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
                        separatorBuilder: (_, _) => Divider(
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
    final target = page.clamp(0, 2000).toInt();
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
    _saveMissionResumeResource();
    _recordRead();
  }

  void _recordRead() {
    final selectedStory = _selectedStory;
    ReadingStreakService.recordReadInBackground(
      source: 'mission',
      resourceId: selectedStory?.id ?? widget.issue.effectiveId,
      title: selectedStory?.title ?? widget.issue.title,
      subtitle: selectedStory == null
          ? widget.issue.humanDate
          : 'Week ${selectedStory.weekNumber} · ${widget.issue.title}',
      coverImage: widget.issue.coverUrl.trim().isEmpty
          ? (widget.issue.localCoverPath.trim().isEmpty
                ? 'assets/Images/mission-stories.png'
                : widget.issue.localCoverPath)
          : widget.issue.coverUrl,
      payload: {
        'audience': widget.issue.audience.name,
        'title': widget.issue.title,
        'year': widget.issue.year,
        'quarter': widget.issue.quarter,
        'humanDate': widget.issue.humanDate,
        'pdfUrl': widget.issue.effectivePdfUrl,
        'sourceUrl': widget.issue.sourceUrl,
        'coverUrl': widget.issue.coverUrl.trim().isEmpty
            ? widget.issue.localCoverPath.trim().isEmpty
                  ? 'assets/Images/mission-stories.png'
                  : widget.issue.localCoverPath
            : widget.issue.coverUrl,
        'page': _currentPage,
        if (selectedStory != null) ...{
          'storyId': selectedStory.id,
          'week': selectedStory.weekNumber,
          'storyDate': selectedStory.date,
          'storySourceUrl': selectedStory.sourceUrl,
          'storyPdfUrl': selectedStory.effectivePdfUrl,
        },
      },
    );
  }

  void _selectStory(MissionQuarterlyStory story) {
    setState(() {
      _prepareSelectedStory(story);
    });
    _recordRead();
    _saveMissionResumeResource();
  }

  void _prepareSelectedStory(MissionQuarterlyStory story) {
    final shouldOpenStoryPdf = story.hasPdf && !story.hasTextContent;
    _showingPdf = false;
    _selectedStory = story;
    _storyContentFuture = shouldOpenStoryPdf
        ? null
        : _service.fetchStoryContent(story);
    _storyPdfFileFuture = shouldOpenStoryPdf
        ? _cachedStoryPdfFileFuture(story)
        : null;
    _initialPage = 0;
    _currentPage = 0;
    _totalPages = 0;
    _progressNotifier.value = 0.0;
  }

  void _showStoryList() {
    final colorScheme = Theme.of(context).colorScheme;
    var isSearching = false;
    var query = '';
    showAppBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            final sortedStories = [...widget.issue.stories]
              ..sort((a, b) => a.weekNumber.compareTo(b.weekNumber));
            final visibleStories = query.isEmpty
                ? sortedStories
                : sortedStories.where((story) {
                    final haystack =
                        'week ${story.weekNumber} ${story.title} ${story.date}'
                            .toLowerCase();
                    return haystack.contains(query);
                  }).toList();

            return SafeArea(
              child: SizedBox(
                height: MediaQuery.of(context).size.height * 0.8,
                child: Column(
                  children: [
                    const SizedBox(height: 10),
                    Container(
                      width: 46,
                      height: 5,
                      decoration: BoxDecoration(
                        color: colorScheme.onSurface.withValues(alpha: 0.28),
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 14, 16, 10),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Mission Stories',
                                  style: Theme.of(context).textTheme.titleLarge
                                      ?.copyWith(
                                        fontSize: 19,
                                        fontWeight: FontWeight.w700,
                                      ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  widget.issue.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context).textTheme.bodySmall
                                      ?.copyWith(
                                        color: colorScheme.onSurfaceVariant,
                                        fontWeight: FontWeight.w600,
                                      ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            tooltip: isSearching ? 'Close search' : 'Search',
                            icon: Icon(
                              isSearching
                                  ? Icons.close_rounded
                                  : Icons.search_rounded,
                            ),
                            onPressed: () {
                              setSheetState(() {
                                isSearching = !isSearching;
                                if (!isSearching) query = '';
                              });
                            },
                          ),
                        ],
                      ),
                    ),
                    if (isSearching)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                        child: TextField(
                          autofocus: true,
                          decoration: InputDecoration(
                            hintText: 'Search week, title, or date',
                            prefixIcon: const Icon(Icons.search_rounded),
                            filled: true,
                            fillColor: colorScheme.surfaceContainerHighest
                                .withValues(alpha: 0.55),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14),
                              borderSide: BorderSide.none,
                            ),
                          ),
                          onChanged: (value) {
                            setSheetState(
                              () => query = value.trim().toLowerCase(),
                            );
                          },
                        ),
                      ),
                    if (widget.issue.hasOriginalPdf || _hasStoryPdfBundle)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                        child: SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            onPressed: () {
                              Navigator.pop(context);
                              _showOriginalPdf();
                            },
                            icon: const Icon(Icons.menu_book_rounded),
                            label: const Text('View Full Mission Story'),
                          ),
                        ),
                      ),
                    Expanded(
                      child: visibleStories.isEmpty
                          ? const AppEmptyState(
                              icon: Icons.search_off_rounded,
                              title: 'No Matching Stories',
                              subtitle: 'Try another week number or title.',
                              compact: true,
                            )
                          : ListView.builder(
                              padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                              itemCount: visibleStories.length,
                              itemBuilder: (context, index) {
                                final story = visibleStories[index];
                                final isSelected =
                                    story.id == _selectedStory?.id;
                                return Padding(
                                  padding: const EdgeInsets.only(bottom: 10),
                                  child: Material(
                                    color: isSelected
                                        ? colorScheme.primaryContainer
                                              .withValues(alpha: 0.72)
                                        : colorScheme.surfaceContainerHighest
                                              .withValues(alpha: 0.48),
                                    borderRadius: BorderRadius.circular(16),
                                    child: InkWell(
                                      borderRadius: BorderRadius.circular(16),
                                      onTap: () {
                                        Navigator.pop(context);
                                        _selectStory(story);
                                      },
                                      child: Padding(
                                        padding: const EdgeInsets.all(14),
                                        child: Row(
                                          children: [
                                            Container(
                                              width: 44,
                                              height: 44,
                                              alignment: Alignment.center,
                                              decoration: BoxDecoration(
                                                color: isSelected
                                                    ? colorScheme.primary
                                                    : colorScheme.primary
                                                          .withValues(
                                                            alpha: 0.12,
                                                          ),
                                                borderRadius:
                                                    BorderRadius.circular(13),
                                              ),
                                              child: Text(
                                                '${story.weekNumber}',
                                                style: TextStyle(
                                                  color: isSelected
                                                      ? colorScheme.onPrimary
                                                      : colorScheme.primary,
                                                  fontWeight: FontWeight.w700,
                                                ),
                                              ),
                                            ),
                                            const SizedBox(width: 12),
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  Text(
                                                    story.title,
                                                    maxLines: 2,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: Theme.of(context)
                                                        .textTheme
                                                        .titleSmall
                                                        ?.copyWith(
                                                          fontWeight:
                                                              FontWeight.w800,
                                                        ),
                                                  ),
                                                  if (story
                                                      .date
                                                      .isNotEmpty) ...[
                                                    const SizedBox(height: 4),
                                                    Text(
                                                      story.date,
                                                      style: Theme.of(context)
                                                          .textTheme
                                                          .bodySmall
                                                          ?.copyWith(
                                                            color: colorScheme
                                                                .onSurfaceVariant,
                                                            fontWeight:
                                                                FontWeight.w600,
                                                          ),
                                                    ),
                                                  ],
                                                ],
                                              ),
                                            ),
                                            const SizedBox(width: 10),
                                            Icon(
                                              isSelected
                                                  ? Icons.check_rounded
                                                  : Icons.chevron_right_rounded,
                                              color: isSelected
                                                  ? colorScheme.primary
                                                  : colorScheme
                                                        .onSurfaceVariant,
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _showOriginalPdf() {
    setState(() {
      final useStoryBundle =
          !widget.issue.hasOriginalPdf && _hasStoryPdfBundle;
      _showingPdf = true;
      _selectedStory = null;
      _initialPage = 0;
      _currentPage = 0;
      _totalPages = 0;
      _pdfFileFuture = useStoryBundle
          ? _combinedStoryPdfFileFuture()
          : _cachedPdfFileFuture();
      _progressNotifier.value = 0.0;
    });
    _saveMissionResumeResource();
  }

  void _saveMissionResumeResource() {
    final selectedStory = _selectedStory;
    final useStoryBundle = !widget.issue.hasOriginalPdf && _hasStoryPdfBundle;
    unawaited(
      AppResumeStateService.saveResource(
        AppResumeResource(
          type: 'mission',
          tabIndex: 2,
          payload: {
            'issueId': widget.issue.effectiveId,
            'audience': widget.issue.audience.name,
            'year': widget.issue.year,
            'quarter': widget.issue.quarter,
            'title': widget.issue.title,
            'page': _currentPage,
            'openOriginalPdf': _showingPdf && widget.issue.hasOriginalPdf,
            'openCombinedStoriesPdf': _showingPdf && useStoryBundle,
            if (selectedStory != null) 'storyId': selectedStory.id,
          },
          savedAt: DateTime.now(),
        ),
        session: _resumeSession,
      ).catchError((_) {}),
    );
  }

  Widget _buildBody(BuildContext context) {
    if (widget.issue.isPending) {
      return const AppEmptyState(
        icon: Icons.schedule_rounded,
        title: 'Mission Quarter Pending',
        subtitle:
            'This quarter has been prepared, but published stories are not available yet.',
        compact: true,
      );
    }

    if (widget.issue.hasStories && !_showingPdf) {
      return _buildStoryBody(context);
    }

    final showingStoryBundle = _shouldShowStoryBundlePdf;
    if (widget.issue.hasOriginalPdf || showingStoryBundle) {
      _pdfFileFuture ??= showingStoryBundle
          ? _combinedStoryPdfFileFuture()
          : _cachedPdfFileFuture();
      return _buildPdfBody(
        context,
        _pdfFileFuture!,
        pdfUrl: showingStoryBundle ? '' : widget.issue.effectivePdfUrl,
      );
    }

    return const AppEmptyState(
      icon: Icons.menu_book_outlined,
      title: 'No Mission Stories Yet',
      subtitle:
          'No bundled stories or Original PDF are configured for this quarter.',
      compact: true,
    );
  }

  Widget _buildStoryBody(BuildContext context) {
    final selectedStory = _selectedStory;
    final storyFuture = _storyContentFuture;
    if (selectedStory != null &&
        selectedStory.hasPdf &&
        !selectedStory.hasTextContent) {
      _storyPdfFileFuture ??= _cachedStoryPdfFileFuture(selectedStory);
      return _buildPdfBody(
        context,
        _storyPdfFileFuture!,
        pdfUrl: selectedStory.effectivePdfUrl,
      );
    }

    if (selectedStory == null || storyFuture == null) {
      return const AppEmptyState(
        icon: Icons.menu_book_outlined,
        title: 'No Mission Stories Yet',
        subtitle: 'This quarter does not have any published stories bundled.',
        compact: true,
      );
    }

    return Stack(
      children: [
        FutureBuilder<MissionQuarterlyStoryContent>(
          future: storyFuture,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const AppSkeletonLoader(
                layout: SkeletonLayout.reader,
                itemCount: 9,
              );
            }

            if (snapshot.hasError || !snapshot.hasData) {
              return AppEmptyState(
                icon: Icons.error_outline_rounded,
                title: 'Could Not Load Story',
                subtitle: '${snapshot.error ?? ''}',
                ctaLabel: 'Retry',
                onPressed: () => _selectStory(selectedStory),
                compact: true,
              );
            }

            final content = snapshot.data!;
            return NotificationListener<ScrollNotification>(
              onNotification: (notification) {
                final metrics = notification.metrics;
                final max = metrics.maxScrollExtent;
                _progressNotifier.value = max <= 0
                    ? 1.0
                    : (metrics.pixels / max).clamp(0.0, 1.0);
                return false;
              },
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 18, 24, 30),
                children: [
                  _buildStoryHero(context, selectedStory),
                  const SizedBox(height: 18),
                  Text(
                    'Week ${selectedStory.weekNumber}',
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(
                      color: Theme.of(context).colorScheme.primary,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    selectedStory.title,
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                      height: 1.12,
                    ),
                  ),
                  if (selectedStory.date.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(
                      selectedStory.date,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  Html(
                    data: _markdownToHtml(content.markdownContent),
                    style: {
                      'body': Style(
                        margin: Margins.zero,
                        padding: HtmlPaddings.zero,
                        color: Theme.of(context).colorScheme.onSurface,
                        fontSize: FontSize(17),
                        lineHeight: const LineHeight(1.55),
                      ),
                      'h1': Style(
                        color: Theme.of(context).colorScheme.primary,
                        fontSize: FontSize(22),
                        fontWeight: FontWeight.w800,
                      ),
                      'h2': Style(
                        color: Theme.of(context).colorScheme.primary,
                        fontSize: FontSize(20),
                        fontWeight: FontWeight.w800,
                      ),
                      'blockquote': Style(
                        padding: HtmlPaddings.only(left: 14),
                        margin: Margins.symmetric(vertical: 10),
                        border: Border(
                          left: BorderSide(
                            color: Theme.of(context).colorScheme.primary,
                            width: 3,
                          ),
                        ),
                      ),
                    },
                  ),
                  const AppContentAttribution(
                    text:
                        'Mission story content is bundled from published Adventist Mission article pages for offline reading.',
                  ),
                ],
              ),
            );
          },
        ),
        _buildProgressBar(context),
      ],
    );
  }

  Widget _buildStoryHero(BuildContext context, MissionQuarterlyStory story) {
    final local = story.localHeroImagePath.trim();
    final remote = story.heroImageUrl.trim();
    final fallback = widget.issue.localCoverPath.trim();
    if (local.isNotEmpty) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Image.asset(
          local,
          height: 190,
          width: double.infinity,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) {
            if (remote.isNotEmpty) {
              return AppNetworkCoverImage(
                imageUrl: remote,
                borderRadius: BorderRadius.zero,
                fallback: _buildQuarterCoverFallback(context),
              );
            }
            return _buildQuarterCoverFallback(context);
          },
        ),
      );
    }
    if (remote.isNotEmpty) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: AppNetworkCoverImage(
          imageUrl: remote,
          borderRadius: BorderRadius.zero,
          fallback: _buildQuarterCoverFallback(context),
        ),
      );
    }
    if (fallback.isNotEmpty) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Image.asset(
          fallback,
          height: 190,
          width: double.infinity,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => _buildQuarterCoverFallback(context),
        ),
      );
    }
    return _buildQuarterCoverFallback(context);
  }

  Widget _buildQuarterCoverFallback(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      height: 160,
      width: double.infinity,
      decoration: BoxDecoration(
        color: colorScheme.primaryContainer.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Icon(
        Icons.public_rounded,
        size: 42,
        color: colorScheme.onPrimaryContainer,
      ),
    );
  }

  String _markdownToHtml(String markdown) {
    final buffer = StringBuffer();
    final paragraph = StringBuffer();

    void flushParagraph() {
      final text = paragraph.toString().trim();
      if (text.isNotEmpty) {
        buffer.writeln('<p>${_inlineMarkdownToHtml(text)}</p>');
      }
      paragraph.clear();
    }

    for (final rawLine in markdown.split('\n')) {
      final line = rawLine.trimRight();
      final trimmed = line.trim();
      if (trimmed.isEmpty) {
        flushParagraph();
        continue;
      }
      if (trimmed.startsWith('# ')) {
        flushParagraph();
        buffer.writeln('<h1>${_escapeHtml(trimmed.substring(2).trim())}</h1>');
        continue;
      }
      if (trimmed.startsWith('## ')) {
        flushParagraph();
        buffer.writeln('<h2>${_escapeHtml(trimmed.substring(3).trim())}</h2>');
        continue;
      }
      if (trimmed.startsWith('>')) {
        flushParagraph();
        buffer.writeln(
          '<blockquote>${_inlineMarkdownToHtml(trimmed.substring(1).trim())}</blockquote>',
        );
        continue;
      }
      final imageMatch = RegExp(r'^!\[(.*?)\]\((.*?)\)$').firstMatch(trimmed);
      if (imageMatch != null) {
        flushParagraph();
        final alt = _escapeHtml(imageMatch.group(1) ?? '');
        final src = _escapeHtml(imageMatch.group(2) ?? '');
        if (src.isNotEmpty) buffer.writeln('<img src="$src" alt="$alt" />');
        continue;
      }
      if (paragraph.isNotEmpty) paragraph.write(' ');
      paragraph.write(trimmed);
    }
    flushParagraph();
    return buffer.toString();
  }

  String _inlineMarkdownToHtml(String value) {
    var out = _escapeHtml(value);
    out = out.replaceAllMapped(
      RegExp(r'\*\*(.+?)\*\*'),
      (match) => '<strong>${match.group(1)}</strong>',
    );
    out = out.replaceAllMapped(
      RegExp(r'\*(.+?)\*'),
      (match) => '<em>${match.group(1)}</em>',
    );
    return out;
  }

  String _escapeHtml(String value) {
    return value
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;')
        .replaceAll('"', '&quot;');
  }

  Widget _buildPdfBody(
    BuildContext context,
    Future<File> pdfFuture, {
    required String pdfUrl,
  }) {
    return Stack(
      children: [
        FutureBuilder<File>(
          future: pdfFuture,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const AppSkeletonLoader(
                layout: SkeletonLayout.reader,
                itemCount: 9,
              );
            }

            if (snapshot.hasError || !snapshot.hasData) {
              _openFallbackOnce(snapshot.error, pdfUrl: pdfUrl);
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
                                if (_showingPdf) {
                                  _pdfFileFuture = _hasStoryPdfBundle
                                      ? _combinedStoryPdfFileFuture()
                                      : _cachedPdfFileFuture();
                                } else if (_selectedStory != null) {
                                  _storyPdfFileFuture =
                                      _cachedStoryPdfFileFuture(
                                        _selectedStory!,
                                      );
                                }
                              });
                            },
                            icon: const Icon(Icons.refresh_rounded),
                            label: const Text('TRY AGAIN'),
                          ),
                          if (pdfUrl.trim().isNotEmpty)
                            OutlinedButton(
                              onPressed: () => _openPdfLink(context, pdfUrl),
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
        _buildProgressBar(context),
      ],
    );
  }

  Widget _buildProgressBar(BuildContext context) {
    return Positioned(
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
          if (widget.issue.hasStories)
            IconButton(
              icon: const Icon(Icons.list_alt),
              tooltip: 'Stories',
              onPressed: _showStoryList,
            )
          else if (widget.issue.hasOriginalPdf)
            IconButton(
              icon: const Icon(Icons.list_alt),
              tooltip: 'Topics',
              onPressed: _showTopics,
            ),
          if ((widget.issue.hasOriginalPdf || _hasStoryPdfBundle) &&
              !_showingPdf)
            IconButton(
              icon: const Icon(Icons.picture_as_pdf_rounded),
              tooltip: 'Full Mission Story',
              onPressed: _showOriginalPdf,
            ),
          if (widget.issue.effectivePdfUrl.trim().isNotEmpty && _showingPdf)
            IconButton(
              icon: const Icon(Icons.open_in_new),
              tooltip: 'Open issue',
              onPressed: () => _openIssueLink(context),
            ),
        ],
      ),
      body: _buildBody(context),
    );
  }
}
