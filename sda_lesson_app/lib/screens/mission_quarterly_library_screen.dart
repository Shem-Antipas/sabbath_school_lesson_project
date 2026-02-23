import 'dart:typed_data';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import '../models/mission_quarterly.dart';
import '../services/mission_quarterly_service.dart';
import 'mission_quarterly_reader_screen.dart';
import '../widgets/skeleton_loader.dart';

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
    _future = _service.fetchLibrary();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _refresh() {
    setState(() {
      _future = _service.fetchLibrary();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: AppBar(
        backgroundColor: _appBarBackground(context),
        foregroundColor: _appBarForeground(context),
        title: _isSearching
            ? TextField(
                controller: _searchController,
                autofocus: true,
                style: TextStyle(color: _appBarForeground(context)),
                decoration: InputDecoration(
                  hintText: 'Search mission quarterlies...',
                  hintStyle: TextStyle(
                    color: _appBarForeground(context).withValues(alpha: 0.75),
                  ),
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
          IconButton(icon: const Icon(Icons.refresh), onPressed: _refresh),
        ],
      ),
      body:
          FutureBuilder<
            Map<MissionQuarterlyAudience, List<MissionQuarterlyIssue>>
          >(
            future: _future,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const AppSkeletonLoader(
                  layout: SkeletonLayout.cards,
                  itemCount: 6,
                );
              }
              if (snapshot.hasError) {
                return Center(child: Text('Error: ${snapshot.error}'));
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
                return const Center(
                  child: Text('No mission quarterlies found.'),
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

  Widget _buildSection(
    BuildContext context,
    String title,
    List<MissionQuarterlyIssue> issues,
    IconData icon,
  ) {
    final preview = issues.take(4).toList();
    final primary = Theme.of(context).colorScheme.primary;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            children: [
              Icon(icon, color: primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                    color: primary,
                  ),
                ),
              ),
              InkWell(
                onTap: () {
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
                borderRadius: BorderRadius.circular(20),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: 2,
                  ),
                  child: Row(
                    children: [
                      Text(
                        'See All',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: primary.withValues(alpha: 0.8),
                        ),
                      ),
                      const SizedBox(width: 2),
                      Icon(
                        Icons.chevron_right,
                        size: 18,
                        color: primary.withValues(alpha: 0.8),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              crossAxisSpacing: 12,
              mainAxisSpacing: 12,
              childAspectRatio: 0.64,
            ),
            itemCount: preview.length,
            itemBuilder: (context, index) =>
                _buildCard(context, preview[index]),
          ),
        ),
        const SizedBox(height: 14),
      ],
    );
  }

  Widget _buildCard(BuildContext context, MissionQuarterlyIssue issue) {
    return InkWell(
      borderRadius: BorderRadius.circular(12),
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
              borderRadius: BorderRadius.circular(12),
              child: _MissionCover(issue: issue, service: _service),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            issue.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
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
      appBar: AppBar(
        backgroundColor: _appBarBackground(context),
        foregroundColor: _appBarForeground(context),
        title: _isSearching
            ? TextField(
                controller: _searchController,
                autofocus: true,
                style: TextStyle(color: _appBarForeground(context)),
                decoration: InputDecoration(
                  hintText: 'Search quarterlies...',
                  hintStyle: TextStyle(
                    color: _appBarForeground(context).withValues(alpha: 0.75),
                  ),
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
          ? const Center(child: Text('No mission quarterlies found.'))
          : GridView.builder(
              padding: const EdgeInsets.all(16),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                crossAxisSpacing: 14,
                mainAxisSpacing: 14,
                childAspectRatio: 0.64,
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

    return CachedNetworkImage(
      imageUrl: coverUrl,
      fit: BoxFit.cover,
      placeholder: (_, __) => Container(color: Colors.grey[200]),
      errorWidget: (_, __, ___) => _fallbackCover(),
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
