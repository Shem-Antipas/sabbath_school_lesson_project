import 'dart:typed_data';

import 'package:flutter/material.dart';
import '../models/mission_quarterly.dart';
import '../services/mission_quarterly_service.dart';
import 'mission_quarterly_reader_screen.dart';
import '../widgets/skeleton_loader.dart';
import '../widgets/app_ui.dart';
import '../widgets/connection_error_card.dart';
import '../theme/app_theme.dart';

Color _standardAppBarForeground(
  BuildContext context, {
  Color? backgroundColor,
}) {
  final theme = Theme.of(context);
  final bg =
      backgroundColor ??
      theme.appBarTheme.backgroundColor ??
      theme.colorScheme.primary;
  return ThemeData.estimateBrightnessForColor(bg) == Brightness.dark
      ? Colors.white
      : Colors.black;
}

bool _standardAppBarIsDark(BuildContext context, {Color? backgroundColor}) {
  final theme = Theme.of(context);
  final bg =
      backgroundColor ??
      theme.appBarTheme.backgroundColor ??
      theme.colorScheme.primary;
  return ThemeData.estimateBrightnessForColor(bg) == Brightness.dark;
}

Color _standardSearchFill(BuildContext context, {Color? backgroundColor}) {
  return _standardAppBarIsDark(context, backgroundColor: backgroundColor)
      ? Colors.white.withValues(alpha: 0.14)
      : Theme.of(context).colorScheme.surfaceContainerHighest;
}

Color _standardSearchText(BuildContext context, {Color? backgroundColor}) {
  return _standardAppBarIsDark(context, backgroundColor: backgroundColor)
      ? Colors.white
      : Theme.of(context).colorScheme.onSurface;
}

class MissionQuarterlyLibraryScreen extends StatefulWidget {
  const MissionQuarterlyLibraryScreen({super.key});

  @override
  State<MissionQuarterlyLibraryScreen> createState() =>
      _MissionQuarterlyLibraryScreenState();
}

class _MissionQuarterlyLibraryScreenState
    extends State<MissionQuarterlyLibraryScreen> {
  final MissionQuarterlyService _service = MissionQuarterlyService();
  late Future<Map<MissionQuarterlyAudience, List<MissionQuarterlyIssue>>>
  _future;
  bool _isSearching = false;
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    _future = _service.fetchLibrary();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _refresh() {
    setState(() {
      _future = _service.fetchLibrary(forceRefresh: true);
    });
  }

  @override
  Widget build(BuildContext context) {
    final appBarForeground = _standardAppBarForeground(context);
    final searchFill = _standardSearchFill(context);
    final searchText = _standardSearchText(context);
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: buildStandardAppBar(
        context: context,
        foregroundColor: appBarForeground,
        title: _isSearching
            ? TextField(
                controller: _searchController,
                autofocus: true,
                cursorColor: searchText,
                style: TextStyle(color: searchText),
                decoration: InputDecoration(
                  hintText: 'Search mission quarterlies...',
                  hintStyle: TextStyle(
                    color: searchText.withValues(alpha: 0.72),
                  ),
                  filled: true,
                  fillColor: searchFill,
                  border: InputBorder.none,
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                ),
                onChanged: (value) =>
                    setState(() => _searchQuery = value.trim().toLowerCase()),
              )
            : const Text(
                'Mission Quarterly',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
        actions: [
          IconButton(
            tooltip: _isSearching ? "Close Search" : "Search",
            icon: Icon(_isSearching ? Icons.close : Icons.search),
            onPressed: () {
              setState(() {
                if (_isSearching) {
                  _searchController.clear();
                  _searchQuery = '';
                }
                _isSearching = !_isSearching;
              });
            },
          ),
          IconButton(
            tooltip: "Refresh Library",
            icon: const Icon(Icons.refresh),
            onPressed: _refresh,
          ),
        ],
      ),
      body: FutureBuilder<Map<MissionQuarterlyAudience, List<MissionQuarterlyIssue>>>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const AppSkeletonLoader(
              layout: SkeletonLayout.cards,
              itemCount: 6,
            );
          }
          if (snapshot.hasError) {
            return ConnectionErrorCard(
              title: "Mission library unavailable",
              message:
                  "We could not load Mission Quarterly issues and there is no cached mission library on this device yet.",
              actionLabel: "Retry",
              onRetry: _refresh,
              onCancel: () {
                if (Navigator.canPop(context)) {
                  Navigator.pop(context);
                }
              },
            );
          }

          final data = snapshot.data ?? {};
          final adultAll =
              data[MissionQuarterlyAudience.adultYouth] ??
              const <MissionQuarterlyIssue>[];
          final childrenAll =
              data[MissionQuarterlyAudience.children] ??
              const <MissionQuarterlyIssue>[];

          final adult = _applySearch(adultAll);
          final children = _applySearch(childrenAll);

          if (adult.isEmpty && children.isEmpty) {
            return const AppEmptyState(
              icon: Icons.search_off_rounded,
              title: 'No Mission Quarterlies Found',
              subtitle:
                  'Try another search term or refresh to fetch the latest issues.',
            );
          }

          return ListView(
            padding: const EdgeInsets.symmetric(vertical: 16),
            children: [
              if (adult.isNotEmpty)
                _buildSection(
                  context,
                  'Adult & Youth Mission Quarterly',
                  adult,
                  Icons.groups_2_outlined,
                ),
              if (children.isNotEmpty)
                _buildSection(
                  context,
                  'Children Mission Quarterly',
                  children,
                  Icons.child_care_outlined,
                ),
            ],
          );
        },
      ),
    );
  }

  List<MissionQuarterlyIssue> _applySearch(List<MissionQuarterlyIssue> items) {
    if (_searchQuery.isEmpty) return items;
    return items.where((i) {
      final haystack = '${i.title} ${i.humanDate}'.toLowerCase();
      return haystack.contains(_searchQuery);
    }).toList();
  }

  Widget _buildMissionSectionHeader(
    BuildContext context, {
    required String title,
    required IconData icon,
    required VoidCallback onSeeAll,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    final titleColor = colorScheme.primary;

    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppTokens.spaceLg,
        vertical: AppTokens.spaceSm,
      ),
      child: Row(
        children: [
          Icon(icon, size: 22, color: titleColor),
          const SizedBox(width: AppTokens.spaceSm),
          Expanded(
            child: Text(
              title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w800,
                color: titleColor,
                letterSpacing: 0.7,
                height: 1.25,
              ),
            ),
          ),
          TextButton.icon(
            onPressed: onSeeAll,
            style: TextButton.styleFrom(
              foregroundColor: titleColor.withValues(alpha: 0.9),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            ),
            iconAlignment: IconAlignment.end,
            icon: const Icon(Icons.chevron_right, size: 18),
            label: const Text(
              'See All',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSection(
    BuildContext context,
    String title,
    List<MissionQuarterlyIssue> issues,
    IconData icon,
  ) {
    final preview = issues.take(4).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildMissionSectionHeader(
          context,
          title: title,
          icon: icon,
          onSeeAll: () {
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => _MissionQuarterlySectionScreen(
                  title: title,
                  issues: issues,
                  service: _service,
                ),
              ),
            );
          },
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppTokens.spaceLg),
          child: GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              crossAxisSpacing: AppTokens.spaceMd,
              mainAxisSpacing: AppTokens.spaceMd,
              childAspectRatio: AppGridSpecs.contentCardMiniAspectRatio,
            ),
            itemCount: preview.length,
            itemBuilder: (context, index) =>
                _buildCard(context, preview[index]),
          ),
        ),
        const SizedBox(height: AppTokens.spaceSm),
      ],
    );
  }

  Widget _buildCard(BuildContext context, MissionQuarterlyIssue issue) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final borderRadius = BorderRadius.circular(AppTokens.radiusMd);

    return Semantics(
      button: true,
      label: "Open ${issue.title}",
      child: InkWell(
        borderRadius: borderRadius,
        onTap: () {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) =>
                  _MissionQuarterlyTocScreen(issue: issue, service: _service),
            ),
          );
        },
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: ClipRRect(
                borderRadius: borderRadius,
                child: _MissionCover(issue: issue, service: _service),
              ),
            ),
            const SizedBox(height: AppTokens.spaceSm),
            Text(
              issue.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
            ),
            const SizedBox(height: AppTokens.spaceXs),
            Text(
              issue.humanDate,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: isDark ? Colors.grey[400] : Colors.grey[600],
                fontSize: 12,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MissionQuarterlySectionScreen extends StatefulWidget {
  final String title;
  final List<MissionQuarterlyIssue> issues;
  final MissionQuarterlyService service;

  const _MissionQuarterlySectionScreen({
    required this.title,
    required this.issues,
    required this.service,
  });

  @override
  State<_MissionQuarterlySectionScreen> createState() =>
      _MissionQuarterlySectionScreenState();
}

class _MissionQuarterlySectionScreenState
    extends State<_MissionQuarterlySectionScreen> {
  bool _isSearching = false;
  String _query = '';
  final TextEditingController _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<MissionQuarterlyIssue> _filtered() {
    if (_query.isEmpty) return widget.issues;
    return widget.issues.where((i) {
      final haystack = '${i.title} ${i.humanDate}'.toLowerCase();
      return haystack.contains(_query);
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final items = _filtered();
    final appBarForeground = _standardAppBarForeground(context);
    final searchFill = _standardSearchFill(context);
    final searchText = _standardSearchText(context);
    return Scaffold(
      appBar: buildStandardAppBar(
        context: context,
        foregroundColor: appBarForeground,
        title: _isSearching
            ? TextField(
                controller: _searchController,
                autofocus: true,
                cursorColor: searchText,
                style: TextStyle(color: searchText),
                decoration: InputDecoration(
                  hintText: 'Search quarterlies...',
                  hintStyle: TextStyle(
                    color: searchText.withValues(alpha: 0.72),
                  ),
                  filled: true,
                  fillColor: searchFill,
                  border: InputBorder.none,
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                ),
                onChanged: (value) =>
                    setState(() => _query = value.trim().toLowerCase()),
              )
            : Text(
                widget.title,
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 18,
                ),
              ),
        actions: [
          IconButton(
            tooltip: _isSearching ? "Close Search" : "Search",
            icon: Icon(_isSearching ? Icons.close : Icons.search),
            onPressed: () {
              setState(() {
                if (_isSearching) {
                  _searchController.clear();
                  _query = '';
                }
                _isSearching = !_isSearching;
              });
            },
          ),
        ],
      ),
      body: items.isEmpty
          ? const AppEmptyState(
              icon: Icons.search_off_rounded,
              title: 'No Matches',
              subtitle:
                  'No quarterly matched your search in this mission category.',
            )
          : GridView.builder(
              padding: const EdgeInsets.all(AppTokens.spaceMd),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                crossAxisSpacing: AppTokens.spaceMd,
                mainAxisSpacing: AppTokens.spaceMd,
                childAspectRatio: AppGridSpecs.contentCardMiniAspectRatio,
              ),
              itemCount: items.length,
              itemBuilder: (context, index) {
                final issue = items[index];
                return InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => _MissionQuarterlyTocScreen(
                          issue: issue,
                          service: widget.service,
                        ),
                      ),
                    );
                  },
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: _MissionCover(
                            issue: issue,
                            service: widget.service,
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        issue.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        issue.humanDate,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: Colors.grey[600], fontSize: 11),
                      ),
                    ],
                  ),
                );
              },
            ),
    );
  }
}

class _MissionQuarterlyTocScreen extends StatefulWidget {
  final MissionQuarterlyIssue issue;
  final MissionQuarterlyService service;

  const _MissionQuarterlyTocScreen({
    required this.issue,
    required this.service,
  });

  @override
  State<_MissionQuarterlyTocScreen> createState() =>
      _MissionQuarterlyTocScreenState();
}

class _MissionQuarterlyTocScreenState
    extends State<_MissionQuarterlyTocScreen> {
  final TextEditingController _searchController = TextEditingController();
  late Future<List<MissionQuarterlyTopic>> _topicsFuture;
  bool _isSearching = false;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _topicsFuture = widget.service.fetchTopicsForIssue(widget.issue);
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  MissionQuarterlyIssue get issue => widget.issue;
  MissionQuarterlyService get service => widget.service;

  bool get _canOpenFullIssue =>
      issue.hasOriginalPdf || issue.stories.any((story) => story.hasPdf);

  bool get _hasStoryPdfBundle => issue.stories.any((story) => story.hasPdf);

  void _openFullIssue(BuildContext context, {int initialPage = 0}) {
    final hasStoryPdfBundle = _hasStoryPdfBundle;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => MissionQuarterlyReaderScreen(
          issue: issue,
          initialPage: initialPage,
          openOriginalPdf: issue.hasOriginalPdf,
          openCombinedStoriesPdf: !issue.hasOriginalPdf && hasStoryPdfBundle,
        ),
      ),
    );
  }

  void _openTopic(BuildContext context, MissionQuarterlyTopic topic) {
    _openFullIssue(
      context,
      initialPage: (topic.page - 1).clamp(0, 2000).toInt(),
    );
  }

  void _openStory(BuildContext context, MissionQuarterlyStory story) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => MissionQuarterlyReaderScreen(
          issue: issue,
          initialStoryId: story.id,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final appBarForeground = _standardAppBarForeground(context);
    final searchFill = _standardSearchFill(context);
    final searchText = _standardSearchText(context);
    final sortedStories = [...issue.stories]
      ..sort((a, b) => a.weekNumber.compareTo(b.weekNumber));
    final visibleStories = _query.isEmpty
        ? sortedStories
        : sortedStories.where((story) {
            final haystack =
                'week ${story.weekNumber} ${story.title} ${story.date}'
                    .toLowerCase();
            return haystack.contains(_query);
          }).toList();

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: buildStandardAppBar(
        context: context,
        foregroundColor: appBarForeground,
        title: _isSearching
            ? TextField(
                controller: _searchController,
                autofocus: true,
                cursorColor: searchText,
                style: TextStyle(color: searchText),
                decoration: InputDecoration(
                  hintText: 'Search mission stories...',
                  hintStyle: TextStyle(
                    color: searchText.withValues(alpha: 0.72),
                  ),
                  filled: true,
                  fillColor: searchFill,
                  border: InputBorder.none,
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                ),
                onChanged: (value) =>
                    setState(() => _query = value.trim().toLowerCase()),
              )
            : Text(
                issue.humanDate,
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
        actions: [
          IconButton(
            tooltip: _isSearching ? 'Close search' : 'Search stories',
            icon: Icon(_isSearching ? Icons.close_rounded : Icons.search),
            onPressed: () {
              setState(() {
                if (_isSearching) {
                  _searchController.clear();
                  _query = '';
                }
                _isSearching = !_isSearching;
              });
            },
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          AppTokens.spaceLg,
          AppTokens.spaceLg,
          AppTokens.spaceLg,
          AppTokens.spaceXl,
        ),
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                child: SizedBox(
                  width: 108,
                  height: 144,
                  child: _MissionCover(issue: issue, service: service),
                ),
              ),
              const SizedBox(width: AppTokens.spaceMd),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      issue.title,
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                        height: 1.15,
                      ),
                    ),
                    const SizedBox(height: AppTokens.spaceXs),
                    Text(
                      issue.audience == MissionQuarterlyAudience.adultYouth
                          ? 'Adult & Youth Mission Quarterly'
                          : 'Children Mission Quarterly',
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: AppTokens.spaceMd),
                    if (_canOpenFullIssue)
                      Wrap(
                        spacing: AppTokens.spaceSm,
                        runSpacing: AppTokens.spaceSm,
                        children: [
                          FilledButton.icon(
                            onPressed: () => _openFullIssue(context),
                            icon: const Icon(Icons.menu_book_rounded),
                            label: const Text('View Full Mission Story'),
                          ),
                        ],
                      )
                    else if (sortedStories.isNotEmpty)
                      FilledButton.icon(
                        onPressed: () =>
                            _openStory(context, sortedStories.first),
                        icon: const Icon(Icons.play_arrow_rounded),
                        label: const Text('Start Week 1'),
                      ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: AppTokens.spaceXl),
          Row(
            children: [
              Icon(Icons.list_alt_rounded, color: colorScheme.primary),
              const SizedBox(width: AppTokens.spaceSm),
              Expanded(
                child: Text(
                  'Table of Contents',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                    color: colorScheme.primary,
                  ),
                ),
              ),
              FutureBuilder<List<MissionQuarterlyTopic>>(
                future: sortedStories.isEmpty ? _topicsFuture : null,
                builder: (context, snapshot) {
                  final topics =
                      snapshot.data ?? const <MissionQuarterlyTopic>[];
                  final count = sortedStories.isNotEmpty
                      ? (_query.isEmpty
                            ? '${sortedStories.length} studies'
                            : '${visibleStories.length} found')
                      : (_query.isEmpty
                            ? '${topics.length} studies'
                            : '${_filterTopics(topics).length} found');
                  return Text(
                    count,
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                      fontWeight: FontWeight.w700,
                    ),
                  );
                },
              ),
            ],
          ),
          const SizedBox(height: AppTokens.spaceMd),
          if (sortedStories.isEmpty)
            FutureBuilder<List<MissionQuarterlyTopic>>(
              future: _topicsFuture,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const AppSkeletonLoader(
                    layout: SkeletonLayout.list,
                    itemCount: 5,
                  );
                }

                final topics = _filterTopics(
                  snapshot.data ?? const <MissionQuarterlyTopic>[],
                );
                if (topics.isEmpty) {
                  return AppEmptyState(
                    icon: _query.isEmpty
                        ? Icons.schedule_rounded
                        : Icons.search_off_rounded,
                    title: _query.isEmpty
                        ? 'No Mission Stories Yet'
                        : 'No Matching Stories',
                    subtitle: _query.isEmpty
                        ? 'Published weekly stories are not bundled for this quarter yet.'
                        : 'Try another title, page, or date.',
                    compact: true,
                  );
                }

                return Column(
                  children: topics
                      .map(
                        (topic) => Padding(
                          padding: const EdgeInsets.only(
                            bottom: AppTokens.spaceSm,
                          ),
                          child: _MissionTopicTocTile(
                            topic: topic,
                            onTap: () => _openTopic(context, topic),
                          ),
                        ),
                      )
                      .toList(),
                );
              },
            )
          else if (visibleStories.isEmpty)
            AppEmptyState(
              icon: Icons.search_off_rounded,
              title: 'No Matching Stories',
              subtitle: 'Try another title, week number, or date.',
              compact: true,
            )
          else
            ...visibleStories.map(
              (story) => Padding(
                padding: const EdgeInsets.only(bottom: AppTokens.spaceSm),
                child: _MissionStoryTocTile(
                  story: story,
                  onTap: () => _openStory(context, story),
                ),
              ),
            ),
        ],
      ),
    );
  }

  List<MissionQuarterlyTopic> _filterTopics(
    List<MissionQuarterlyTopic> topics,
  ) {
    if (_query.isEmpty) return topics;
    return topics.where((topic) {
      final haystack = '${topic.title} ${topic.subtitle} page ${topic.page}'
          .toLowerCase();
      return haystack.contains(_query);
    }).toList();
  }
}

class _MissionStoryTocTile extends StatelessWidget {
  final MissionQuarterlyStory story;
  final VoidCallback onTap;

  const _MissionStoryTocTile({required this.story, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Material(
      color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.45),
      borderRadius: BorderRadius.circular(AppTokens.radiusMd),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(AppTokens.spaceMd),
          child: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: colorScheme.primaryContainer.withValues(alpha: 0.75),
                  borderRadius: BorderRadius.circular(AppTokens.radiusSm),
                ),
                child: Text(
                  '${story.weekNumber}',
                  style: TextStyle(
                    color: colorScheme.onPrimaryContainer,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: AppTokens.spaceMd),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      story.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      story.date.isEmpty
                          ? 'Tap to view full story'
                          : '${story.date} · Tap to view full story',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppTokens.spaceSm),
              Icon(
                Icons.chevron_right_rounded,
                color: colorScheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MissionTopicTocTile extends StatelessWidget {
  final MissionQuarterlyTopic topic;
  final VoidCallback onTap;

  const _MissionTopicTocTile({required this.topic, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Material(
      color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.45),
      borderRadius: BorderRadius.circular(AppTokens.radiusMd),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(AppTokens.spaceMd),
          child: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: colorScheme.primaryContainer.withValues(alpha: 0.75),
                  borderRadius: BorderRadius.circular(AppTokens.radiusSm),
                ),
                child: Text(
                  '${topic.page}',
                  style: TextStyle(
                    color: colorScheme.onPrimaryContainer,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: AppTokens.spaceMd),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      topic.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      topic.subtitle.trim().isEmpty
                          ? 'Page ${topic.page} · Tap to open'
                          : '${topic.subtitle} · Page ${topic.page}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppTokens.spaceSm),
              Icon(
                Icons.chevron_right_rounded,
                color: colorScheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MissionCover extends StatefulWidget {
  final MissionQuarterlyIssue issue;
  final MissionQuarterlyService service;

  const _MissionCover({required this.issue, required this.service});

  @override
  State<_MissionCover> createState() => _MissionCoverState();
}

class _MissionCoverState extends State<_MissionCover> {
  late Future<Uint8List?> _coverFuture;

  @override
  void initState() {
    super.initState();
    _coverFuture = widget.service.fetchIssueCoverImage(widget.issue);
  }

  @override
  void didUpdateWidget(covariant _MissionCover oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.issue.effectiveId != widget.issue.effectiveId ||
        oldWidget.issue.localCoverPath != widget.issue.localCoverPath ||
        oldWidget.issue.coverUrl != widget.issue.coverUrl) {
      _coverFuture = widget.service.fetchIssueCoverImage(widget.issue);
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Uint8List?>(
      future: _coverFuture,
      builder: (context, snapshot) {
        final bytes = snapshot.data;
        if (bytes != null && bytes.isNotEmpty) {
          return Image.memory(
            bytes,
            fit: BoxFit.cover,
            gaplessPlayback: true,
            errorBuilder: (_, __, ___) => _buildNetworkOrFallback(),
          );
        }
        return _buildNetworkOrFallback();
      },
    );
  }

  Widget _buildNetworkOrFallback() {
    final localCoverPath = widget.issue.localCoverPath.trim();
    final coverUrl = widget.issue.coverUrl.trim();
    if (localCoverPath.isNotEmpty) {
      return Image.asset(
        localCoverPath,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) {
          if (coverUrl.isNotEmpty) {
            return AppNetworkCoverImage(
              imageUrl: coverUrl,
              borderRadius: BorderRadius.zero,
              fallback: _fallbackCover(),
            );
          }
          return _fallbackCover();
        },
      );
    }

    if (coverUrl.isEmpty) {
      return _fallbackCover();
    }

    return AppNetworkCoverImage(
      imageUrl: coverUrl,
      borderRadius: BorderRadius.zero,
      fallback: _fallbackCover(),
    );
  }

  Widget _fallbackCover() {
    final seed =
        '${widget.issue.audience.name}-${widget.issue.year}-q${widget.issue.quarter}';
    final hash = seed.codeUnits.fold<int>(0, (a, b) => a + b);
    const palette = <List<Color>>[
      [Color(0xFF102A43), Color(0xFF2C7A7B)],
      [Color(0xFF1B365D), Color(0xFF4F46E5)],
      [Color(0xFF3B1F4A), Color(0xFF7C3AED)],
      [Color(0xFF0F4C5C), Color(0xFF2A9D8F)],
      [Color(0xFF4A1D2F), Color(0xFFC2410C)],
    ];
    final pair = palette[hash % palette.length];
    final c1 = pair[0];
    final c2 = pair[1];
    final audienceLabel =
        widget.issue.audience == MissionQuarterlyAudience.adultYouth
        ? 'ADULT & YOUTH'
        : 'CHILDREN';

    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [c1, c2],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              audienceLabel,
              style: const TextStyle(
                color: Colors.white70,
                fontSize: 9,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.5,
              ),
            ),
            const Spacer(),
            Text(
              widget.issue.title,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 14,
                fontWeight: FontWeight.bold,
                height: 1.2,
              ),
            ),
            const SizedBox(height: 8),
            const Row(
              children: [
                Icon(Icons.public, size: 14, color: Colors.white70),
                SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Mission Quarterly',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Colors.white70,
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
