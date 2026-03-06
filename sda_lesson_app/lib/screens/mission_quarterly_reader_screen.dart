import 'package:flutter/material.dart';
import 'package:flutter_cached_pdfview/flutter_cached_pdfview.dart';
import 'package:url_launcher/url_launcher.dart';
import '../models/mission_quarterly.dart';
import '../services/mission_quarterly_service.dart';
import '../widgets/skeleton_loader.dart';
import '../widgets/vertical_reading_progress_bar.dart';

class MissionQuarterlyReaderScreen extends StatefulWidget {
  final MissionQuarterlyIssue issue;

  const MissionQuarterlyReaderScreen({super.key, required this.issue});

  @override
  State<MissionQuarterlyReaderScreen> createState() =>
      _MissionQuarterlyReaderScreenState();
}

class _MissionQuarterlyReaderScreenState
    extends State<MissionQuarterlyReaderScreen> {
  final MissionQuarterlyService _service = MissionQuarterlyService();
  Future<List<MissionQuarterlyTopic>>? _tocFuture;
  int _defaultPage = 0; // flutter_cached_pdfview uses zero-based default page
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
  }

  Future<List<MissionQuarterlyTopic>> _ensureTocFuture() {
    return _tocFuture ??= _service.fetchTopicsForIssue(widget.issue);
  }

  Future<void> _openExternal(BuildContext context) async {
    final uri = Uri.tryParse(widget.issue.pdfUrl);
    if (uri == null) return;
    final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!launched && context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Could not open PDF link.')));
    }
  }

  void _showTopics() {
    final tocFuture = _ensureTocFuture();
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: colorScheme.surface,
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
                  height: 180,
                  child: Center(
                    child: Padding(
                      padding: EdgeInsets.all(20),
                      child: Text(
                        'No topic TOC detected in this PDF yet.',
                        textAlign: TextAlign.center,
                      ),
                    ),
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
                        fontSize: 16,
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
                              setState(() {
                                _defaultPage = (topic.page - 1).clamp(0, 2000);
                                _currentPage = _defaultPage;
                              });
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

  @override
  Widget build(BuildContext context) {
    final double progress = _totalPages <= 0
        ? 0.0
        : ((_currentPage + 1) / _totalPages).clamp(0.0, 1.0);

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
            tooltip: 'Open in browser',
            onPressed: () => _openExternal(context),
          ),
        ],
      ),
      body: KeyedSubtree(
        key: ValueKey('${widget.issue.pdfUrl}|$_defaultPage'),
        child: Stack(
          children: [
            PDF(
              defaultPage: _defaultPage,
              enableSwipe: true,
              swipeHorizontal: false,
              autoSpacing: true,
              pageFling: true,
              onRender: (pages) {
                if (!mounted) return;
                setState(() {
                  _totalPages = pages ?? 0;
                });
              },
              onPageChanged: (page, total) {
                if (!mounted) return;
                setState(() {
                  _currentPage = page ?? _currentPage;
                  _totalPages = total ?? _totalPages;
                });
              },
            ).fromUrl(
              widget.issue.pdfUrl,
              placeholder: (progress) => const AppSkeletonLoader(
                layout: SkeletonLayout.reader,
                itemCount: 9,
              ),
              errorWidget: (error) => Center(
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
                      const Text(
                        'Could not load this issue in-app.',
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 12),
                      ElevatedButton(
                        onPressed: () => _openExternal(context),
                        child: const Text('OPEN IN BROWSER'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            Positioned(
              right: 2,
              top: 0,
              bottom: 0,
              child: VerticalReadingProgressBar(
                progress: progress,
                color: Theme.of(context).colorScheme.primary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
