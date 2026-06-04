import 'dart:typed_data';

import 'package:flutter/material.dart';
import '../models/mission_quarterly.dart';
import '../services/mission_quarterly_service.dart';
import 'mission_quarterly_reader_screen.dart';
import '../widgets/skeleton_loader.dart';
import '../widgets/app_ui.dart';
import '../widgets/connection_error_card.dart';
import '../theme/app_theme.dart';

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
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: buildStandardAppBar(
        context: context,
        title: _isSearching
            ? TextField(
                controller: _searchController,
                autofocus: true,
                style: const TextStyle(color: Colors.white),
                decoration: const InputDecoration(
                  hintText: 'Search mission quarterlies...',
                  hintStyle: TextStyle(color: Colors.white70),
                  border: InputBorder.none,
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
              builder: (_) => MissionQuarterlyReaderScreen(issue: issue),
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
    return Scaffold(
      appBar: buildStandardAppBar(
        context: context,
        title: _isSearching
            ? TextField(
                controller: _searchController,
                autofocus: true,
                style: const TextStyle(color: Colors.white),
                decoration: const InputDecoration(
                  hintText: 'Search quarterlies...',
                  hintStyle: TextStyle(color: Colors.white70),
                  border: InputBorder.none,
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
                        builder: (_) =>
                            MissionQuarterlyReaderScreen(issue: issue),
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
    if (oldWidget.issue.pdfUrl != widget.issue.pdfUrl) {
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
    final coverUrl = widget.issue.coverUrl.trim();
    final lower = coverUrl.toLowerCase();
    final quarterToken = 'q${widget.issue.quarter}';
    final yearToken = widget.issue.year.toString();
    final shortYearToken = yearToken.substring(2);
    final hasYear = lower.contains(yearToken) || lower.contains(shortYearToken);
    final hasQuarter = lower.contains(quarterToken);
    final looksQuarterSpecific = hasYear && hasQuarter;

    if (coverUrl.isEmpty || !looksQuarterSpecific) {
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
