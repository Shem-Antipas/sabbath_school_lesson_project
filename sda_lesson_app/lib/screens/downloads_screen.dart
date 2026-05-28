import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:hive/hive.dart';

import '../models/book_meta.dart';
import '../providers/app_refresh_providers.dart';
import '../utils/egw_cover_resolver.dart';
import 'donate_screen.dart';
import 'devotional_daily_list_screen.dart';
import 'devotionals_library_screen.dart';
import 'egw_book_detail_screen.dart';
import 'egw_library_screen.dart';

const String _downloadBoxName = 'devotionals_cache';
const String _libraryBoxName = 'library_list_box';
const String _egwManifestPrefix = 'egw_download_manifest_';
const String _devotionalManifestPrefix = 'download_manifest_';
const String _egwLibraryCacheKey = 'egw_library_books_en_v1';
const String _devotionalLibraryCacheKey = 'cached_devotional_books_list';

class DownloadedResource {
  final DownloadedResourceKind kind;
  final String id;
  final String title;
  final String subtitle;
  final double progress;
  final BookMeta? egwBook;
  final String? coverPath;

  const DownloadedResource({
    required this.kind,
    required this.id,
    required this.title,
    required this.subtitle,
    required this.progress,
    this.egwBook,
    this.coverPath,
  });
}

enum DownloadedResourceKind { egwBook, devotional }

class DownloadSummary {
  final List<DownloadedResource> egwResources;
  final List<DownloadedResource> devotionalResources;

  const DownloadSummary({
    required this.egwResources,
    required this.devotionalResources,
  });

  int get lessons => 0;
  int get hymns => 0;
  int get egwBooks => egwResources.length;
  int get devotionals => devotionalResources.length;
  int get total => egwBooks + devotionals;

  String get compactLabel {
    if (total == 0) {
      return 'EGW books and devotionals you save will appear below.';
    }
    return '$egwBooks EGW Books • $devotionals Devotionals';
  }

  double get progress {
    const expectedPersonalLibrarySize = 20;
    final capped = total.clamp(0, expectedPersonalLibrarySize);
    return capped == 0
        ? 0
        : (capped / expectedPersonalLibrarySize).clamp(0.08, 1.0);
  }
}

final downloadsSummaryProvider = FutureProvider<DownloadSummary>((ref) async {
  ref.watch(downloadRegistryChangesProvider);

  final cacheBox = await Hive.openBox(_downloadBoxName);
  final egwBooksById = await _loadCachedEgwBooks(cacheBox);
  final devotionalsById = await _loadCachedDevotionals();

  final egwResources = <DownloadedResource>[];
  final devotionalResources = <DownloadedResource>[];

  for (final dynamic key in cacheBox.keys) {
    final keyString = key.toString();
    final rawManifest = cacheBox.get(key);
    if (!_isCompletedManifest(rawManifest)) continue;

    if (keyString.startsWith(_egwManifestPrefix)) {
      final id = keyString.substring(_egwManifestPrefix.length);
      final manifest = _asStringMap(rawManifest);
      final book = egwBooksById[id];
      final title = _firstNonEmpty([
        manifest['bookTitle'],
        book?.title,
        'Downloaded EGW Book',
      ]);
      egwResources.add(
        DownloadedResource(
          kind: DownloadedResourceKind.egwBook,
          id: id,
          title: title,
          subtitle: _downloadStatusLabel(manifest, 'EGW book'),
          progress: _manifestProgress(manifest),
          egwBook: book,
          coverPath: book?.coverImage,
        ),
      );
    } else if (keyString.startsWith(_devotionalManifestPrefix)) {
      final id = keyString.substring(_devotionalManifestPrefix.length);
      final manifest = _asStringMap(rawManifest);
      final cached = devotionalsById[id];
      final title = _firstNonEmpty([
        manifest['bookTitle'],
        cached?['title'],
        'Downloaded Devotional',
      ]);
      final code = _firstNonEmpty([cached?['code'], manifest['bookCode']]);
      devotionalResources.add(
        DownloadedResource(
          kind: DownloadedResourceKind.devotional,
          id: id,
          title: title,
          subtitle: _downloadStatusLabel(
            manifest,
            'devotional',
            unitLabel: 'readings',
          ),
          progress: _manifestProgress(manifest),
          coverPath: _resolveDevotionalCoverPath(code, title),
        ),
      );
    }
  }

  egwResources.sort((a, b) => a.title.compareTo(b.title));
  devotionalResources.sort((a, b) => a.title.compareTo(b.title));

  return DownloadSummary(
    egwResources: egwResources,
    devotionalResources: devotionalResources,
  );
});

final downloadRegistryChangesProvider = StreamProvider<int>((ref) async* {
  final cacheBox = await Hive.openBox(_downloadBoxName);
  var version = 0;
  yield version;

  await for (final event in cacheBox.watch()) {
    final key = event.key.toString();
    final isDownloadManifest =
        key.startsWith(_egwManifestPrefix) ||
        key.startsWith(_devotionalManifestPrefix);
    final isLibraryMetadata =
        key == _egwLibraryCacheKey || key == _devotionalLibraryCacheKey;

    if (isDownloadManifest || isLibraryMetadata) {
      yield ++version;
      ReadingActivityBus.notifyChanged();
    }
  }
});

Future<Map<String, BookMeta>> _loadCachedEgwBooks(Box cacheBox) async {
  final raw = cacheBox.get(_egwLibraryCacheKey);
  final decoded = _decodeList(raw);
  final booksById = <String, BookMeta>{};

  for (final item in decoded) {
    if (item is! Map) continue;
    final data = Map<String, dynamic>.from(item);
    final id = (data['book_id'] ?? data['id'] ?? '').toString();
    if (id.isEmpty) continue;
    final code = (data['code'] ?? '').toString();
    booksById[id] = BookMeta(
      id: id,
      title: (data['title'] ?? 'Unknown Title').toString(),
      author: 'Ellen G. White',
      coverImage: EgwCoverResolver.resolve(bookId: id, code: code),
      filePath: '',
      tags: code.isEmpty ? const [] : [code],
    );
  }

  return booksById;
}

Future<Map<String, Map<String, String>>> _loadCachedDevotionals() async {
  try {
    final libraryBox = await Hive.openBox(_libraryBoxName);
    final decoded = _decodeList(libraryBox.get(_devotionalLibraryCacheKey));
    final booksById = <String, Map<String, String>>{};

    for (final item in decoded) {
      if (item is! Map) continue;
      final data = Map<String, dynamic>.from(item);
      final id = (data['book_id'] ?? data['id'] ?? '').toString();
      if (id.isEmpty) continue;
      booksById[id] = {
        'title': (data['title'] ?? 'Unknown Devotional').toString(),
        'code': (data['code'] ?? '').toString(),
      };
    }

    return booksById;
  } catch (_) {
    return const {};
  }
}

List<dynamic> _decodeList(dynamic raw) {
  if (raw is List) return raw;
  if (raw is String && raw.trim().isNotEmpty) {
    try {
      final decoded = jsonDecode(raw);
      return decoded is List ? decoded : const [];
    } catch (_) {
      return const [];
    }
  }
  return const [];
}

Map<String, dynamic> _asStringMap(dynamic value) {
  if (value is Map) return Map<String, dynamic>.from(value);
  return const {};
}

bool _isCompletedManifest(dynamic value) {
  final map = _asStringMap(value);
  if (map.isEmpty) return false;
  if (map['needsRedownload'] == true && map['cloudIsComplete'] == true) {
    return true;
  }
  final downloaded = (map['downloadedCount'] as num?)?.toInt() ?? 0;
  final failed = (map['failedCount'] as num?)?.toInt() ?? 0;
  final stopped = map['stopped'] == true;
  return map['isComplete'] == true && downloaded > 0 && failed == 0 && !stopped;
}

double _manifestProgress(Map<String, dynamic> manifest) {
  if (manifest['needsRedownload'] == true) return 0.08;
  final downloaded = (manifest['downloadedCount'] as num?)?.toDouble() ?? 0;
  final total = (manifest['totalChapters'] as num?)?.toDouble() ?? 0;
  if (total <= 0) return 1.0;
  return (downloaded / total).clamp(0.08, 1.0);
}

String _downloadStatusLabel(
  Map<String, dynamic> manifest,
  String fallbackType, {
  String unitLabel = 'chapters',
}) {
  if (manifest['needsRedownload'] == true) {
    return 'Saved to your account • tap to download again';
  }
  final downloaded = (manifest['downloadedCount'] as num?)?.toInt() ?? 0;
  final total = (manifest['totalChapters'] as num?)?.toInt() ?? 0;
  if (downloaded > 0 && total > 0) {
    return '$downloaded of $total $unitLabel saved';
  }
  if (downloaded > 0) return '$downloaded $unitLabel saved';
  return 'Downloaded $fallbackType';
}

String _firstNonEmpty(List<dynamic> values) {
  for (final value in values) {
    final text = value?.toString().trim() ?? '';
    if (text.isNotEmpty) return text;
  }
  return '';
}

String _resolveDevotionalCoverPath(String rawCode, String rawTitle) {
  final code = rawCode.trim().toUpperCase();
  final title = rawTitle.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), ' ');
  const base = 'assets/Images/egw/';
  const covers = {
    'AG': 'AG.jpg',
    'BLJ': 'BLJ.jpg',
    'CC': 'CC.jpg',
    'CTR': 'CTr.jpg',
    'FH': 'FH.jpg',
    'FLB': 'FLB.jpg',
    'HB': 'HB.jpg',
    'HP': 'HP.jpg',
    'LHU': 'LHU.jpg',
    'MAR': 'Mar.jpg',
    'ML': 'ML.jpg',
    'OFC': 'OFC.jpg',
    'OHC': 'OHC.jpg',
    'RC': 'RC.jpg',
    'RR': 'RRe.jpg',
    'RRE': 'RRe.jpg',
    'SD': 'SD.jpg',
    'SDG': 'SD.jpg',
    'TDG': 'TDG.jpg',
    'TMK': 'TMK.jpg',
    'UL': 'UL.jpg',
    'WGD': 'WGD.jpg',
    'YRP': 'YRP.jpg',
    'JNN': 'JNN.jpg',
    'JNAN': 'JNN.jpg',
  };

  if (title.contains('radiant religion')) return '${base}RRe.jpg';
  if (title.contains('with god at dawn')) return '${base}WGD.jpg';
  if (title.contains('sons and daughters of god')) return '${base}SD.jpg';
  if (title.contains('jesus') && title.contains('name above all names')) {
    return '${base}JNN.jpg';
  }
  if (code.isEmpty) return 'assets/Images/egw.png';
  return '$base${covers[code] ?? '$code.jpg'}';
}

class DownloadsScreen extends ConsumerWidget {
  const DownloadsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final summaryAsync = ref.watch(downloadsSummaryProvider);
    final background = isDark
        ? const Color(0xFF07111F)
        : const Color(0xFFF5F7FC);
    final foreground = theme.colorScheme.onSurface;

    return Scaffold(
      backgroundColor: background,
      body: CustomScrollView(
        physics: const BouncingScrollPhysics(),
        slivers: [
          SliverAppBar(
            pinned: true,
            expandedHeight: 150,
            elevation: 0,
            backgroundColor: background,
            foregroundColor: foreground,
            flexibleSpace: FlexibleSpaceBar(
              titlePadding: const EdgeInsetsDirectional.only(
                start: 24,
                bottom: 18,
              ),
              title: Text(
                'Downloads',
                style: GoogleFonts.poppins(fontWeight: FontWeight.w800),
              ),
              background: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: isDark
                        ? const [Color(0xFF07111F), Color(0xFF102A42)]
                        : const [Color(0xFFF5F7FC), Color(0xFFE8F2FF)],
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                  ),
                ),
                child: Align(
                  alignment: const Alignment(-0.82, 0.38),
                  child: Text(
                    'Downloaded EGW books and devotionals live here.',
                    style: GoogleFonts.poppins(
                      color: foreground.withValues(alpha: 0.62),
                      fontSize: 13,
                    ),
                  ),
                ),
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 120),
            sliver: summaryAsync.when(
              data: (summary) => SliverList(
                delegate: SliverChildListDelegate.fixed([
                  _StorageSummary(summary: summary),
                  const SizedBox(height: 18),
                  const _SupportMinistryCard(),
                  const SizedBox(height: 14),
                  if (summary.total == 0) const _EmptyDownloadsCard(),
                  _DownloadSectionTile(
                    icon: Icons.library_books_rounded,
                    title: 'EGW Books',
                    subtitle: '${summary.egwBooks} books downloaded',
                    resources: summary.egwResources,
                    fallbackScreen: const EGWLibraryScreen(),
                  ),
                  _DownloadSectionTile(
                    icon: Icons.local_florist_rounded,
                    title: 'Devotionals',
                    subtitle: '${summary.devotionals} devotionals downloaded',
                    resources: summary.devotionalResources,
                    fallbackScreen: const DevotionalsLibraryScreen(),
                  ),
                ]),
              ),
              loading: () => SliverList(
                delegate: SliverChildListDelegate.fixed([
                  const _StorageSummary(summary: null),
                  const SizedBox(height: 18),
                  const _SupportMinistryCard(),
                  const SizedBox(height: 14),
                  for (final title in const ['EGW Books', 'Devotionals'])
                    _LoadingDownloadSection(title: title),
                ]),
              ),
              error: (_, __) => const SliverList(
                delegate: SliverChildListDelegate.fixed([
                  _StorageSummary(summary: null),
                  SizedBox(height: 18),
                  _SupportMinistryCard(),
                  SizedBox(height: 14),
                  _EmptyDownloadsCard(
                    title: 'Could not read local downloads',
                    subtitle:
                        'Open EGW Books or Devotionals and try again. Your existing downloads are not deleted.',
                  ),
                ]),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SupportMinistryCard extends StatelessWidget {
  const _SupportMinistryCard();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(24),
        onTap: () {
          Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const DonateScreen()),
          );
        },
        child: Ink(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF151B2A) : const Color(0xFFFFFBF5),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(
              color: const Color(0xFFD99045).withValues(alpha: 0.28),
            ),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFFD99045).withValues(alpha: 0.12),
                blurRadius: 22,
                offset: const Offset(0, 12),
              ),
            ],
          ),
          child: Row(
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFF7D2D3B), Color(0xFFD99045)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(18),
                ),
                child: const Icon(Icons.favorite_rounded, color: Colors.white),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Support the Ministry',
                      style: GoogleFonts.poppins(
                        fontWeight: FontWeight.w800,
                        fontSize: 16,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Help keep Advent Study Hub growing.',
                      style: GoogleFonts.poppins(
                        fontSize: 12,
                        color: theme.colorScheme.onSurface.withValues(
                          alpha: 0.62,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                color: theme.colorScheme.onSurface.withValues(alpha: 0.5),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StorageSummary extends StatelessWidget {
  final DownloadSummary? summary;

  const _StorageSummary({required this.summary});

  @override
  Widget build(BuildContext context) {
    final label = summary == null
        ? 'Checking offline library...'
        : summary!.compactLabel;
    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(30),
        gradient: const LinearGradient(
          colors: [Color(0xFF123D64), Color(0xFF42A6B8)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF42A6B8).withValues(alpha: 0.22),
            blurRadius: 30,
            offset: const Offset(0, 18),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.offline_pin_rounded, color: Colors.white, size: 32),
          const SizedBox(height: 18),
          Text(
            'Available Offline',
            style: GoogleFonts.poppins(
              color: Colors.white,
              fontSize: 23,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            label,
            style: GoogleFonts.poppins(
              color: Colors.white.withValues(alpha: 0.78),
              fontWeight: FontWeight.w600,
            ),
          ),
          if (summary == null || summary!.total > 0) ...[
            const SizedBox(height: 20),
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(
                value: summary?.progress,
                minHeight: 8,
                backgroundColor: Colors.white.withValues(alpha: 0.18),
                valueColor: const AlwaysStoppedAnimation<Color>(Colors.white),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _DownloadSectionTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final List<DownloadedResource> resources;
  final Widget fallbackScreen;

  const _DownloadSectionTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.resources,
    required this.fallbackScreen,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        color: isDark
            ? Colors.white.withValues(alpha: 0.07)
            : Colors.white.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: Colors.white.withValues(alpha: isDark ? 0.09 : 0.52),
        ),
      ),
      child: Theme(
        data: theme.copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          tilePadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          leading: Container(
            width: 50,
            height: 50,
            decoration: BoxDecoration(
              color: theme.colorScheme.primary.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(17),
            ),
            child: Icon(icon, color: theme.colorScheme.primary),
          ),
          title: Text(
            title,
            style: GoogleFonts.poppins(
              fontWeight: FontWeight.w800,
              fontSize: 16,
            ),
          ),
          subtitle: Text(
            subtitle,
            style: GoogleFonts.poppins(
              fontSize: 12,
              color: theme.colorScheme.onSurface.withValues(alpha: 0.62),
            ),
          ),
          trailing: Icon(
            resources.isEmpty
                ? Icons.add_circle_outline_rounded
                : Icons.keyboard_arrow_down_rounded,
            color: theme.colorScheme.primary,
          ),
          children: [
            if (resources.isEmpty)
              _InlineEmptyState(
                title: 'Nothing downloaded yet',
                subtitle:
                    'Open $title to download resources for offline reading.',
                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => fallbackScreen),
                  );
                },
              )
            else
              for (final resource in resources)
                _DownloadedResourceRow(resource: resource),
          ],
        ),
      ),
    );
  }
}

class _DownloadedResourceRow extends StatelessWidget {
  final DownloadedResource resource;

  const _DownloadedResourceRow({required this.resource});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: () => _openResource(context, resource),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          children: [
            _ResourceCover(resource: resource),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    resource.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.poppins(
                      fontWeight: FontWeight.w800,
                      fontSize: 14,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    resource.subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.poppins(
                      fontSize: 11,
                      color: theme.colorScheme.onSurface.withValues(
                        alpha: 0.58,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(999),
                    child: LinearProgressIndicator(
                      value: resource.progress,
                      minHeight: 4,
                      backgroundColor:
                          theme.colorScheme.surfaceContainerHighest,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Icon(
              Icons.chevron_right_rounded,
              color: theme.colorScheme.onSurface.withValues(alpha: 0.54),
            ),
          ],
        ),
      ),
    );
  }

  void _openResource(BuildContext context, DownloadedResource resource) {
    if (resource.kind == DownloadedResourceKind.egwBook) {
      final book = resource.egwBook;
      if (book != null) {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => EGWBookDetailScreen(bookMeta: book),
          ),
        );
      } else {
        Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const EGWLibraryScreen()),
        );
      }
      return;
    }

    final now = DateTime.now();
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => DevotionalDailyListScreen(
          bookId: resource.id,
          bookTitle: resource.title,
          coverImagePath: resource.coverPath ?? 'assets/Images/egw.png',
          monthIndex: now.month,
          monthName: _monthNames[now.month - 1],
        ),
      ),
    );
  }
}

class _ResourceCover extends StatelessWidget {
  final DownloadedResource resource;

  const _ResourceCover({required this.resource});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final path = resource.coverPath;
    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: Container(
        width: 48,
        height: 58,
        color: theme.colorScheme.primary.withValues(alpha: 0.12),
        child: path == null || path.isEmpty
            ? Icon(_fallbackIcon, color: theme.colorScheme.primary)
            : Image.asset(
                path,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) =>
                    Icon(_fallbackIcon, color: theme.colorScheme.primary),
              ),
      ),
    );
  }

  IconData get _fallbackIcon => resource.kind == DownloadedResourceKind.egwBook
      ? Icons.library_books_rounded
      : Icons.local_florist_rounded;
}

class _InlineEmptyState extends StatelessWidget {
  final String title;
  final String subtitle;
  final VoidCallback onPressed;

  const _InlineEmptyState({
    required this.title,
    required this.subtitle,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: theme.colorScheme.primary.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: GoogleFonts.poppins(fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          Text(
            subtitle,
            style: GoogleFonts.poppins(
              fontSize: 12,
              color: theme.colorScheme.onSurface.withValues(alpha: 0.62),
            ),
          ),
          const SizedBox(height: 12),
          FilledButton.tonalIcon(
            onPressed: onPressed,
            icon: const Icon(Icons.add_rounded),
            label: const Text('Browse Library'),
          ),
        ],
      ),
    );
  }
}

class _EmptyDownloadsCard extends StatelessWidget {
  final String title;
  final String subtitle;

  const _EmptyDownloadsCard({
    this.title = 'No downloaded resources yet',
    this.subtitle =
        'Download EGW books or devotionals to read them without internet access.',
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(
          alpha: 0.55,
        ),
        borderRadius: BorderRadius.circular(24),
      ),
      child: Row(
        children: [
          Icon(Icons.cloud_download_outlined, color: theme.colorScheme.primary),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: GoogleFonts.poppins(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 4),
                Text(
                  subtitle,
                  style: GoogleFonts.poppins(
                    fontSize: 12,
                    color: theme.colorScheme.onSurface.withValues(alpha: 0.62),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _LoadingDownloadSection extends StatelessWidget {
  final String title;

  const _LoadingDownloadSection({required this.title});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark
            ? Colors.white.withValues(alpha: 0.07)
            : Colors.white.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(24),
      ),
      child: Row(
        children: [
          Container(
            width: 50,
            height: 50,
            decoration: BoxDecoration(
              color: theme.colorScheme.primary.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(17),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: GoogleFonts.poppins(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: LinearProgressIndicator(
                    value: 0.18,
                    minHeight: 5,
                    backgroundColor: theme.colorScheme.surfaceContainerHighest,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

const _monthNames = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];
