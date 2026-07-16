import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/book_meta.dart';
import '../services/bible_api_service.dart';
import '../services/egw_api_service.dart';
import '../services/highlight_sync_service.dart';
import '../utils/egw_cover_resolver.dart';
import '../utils/highlight_theme.dart';
import '../widgets/app_ui.dart';
import '../theme/app_colors.dart';
import '../widgets/skeleton_loader.dart';
import 'bible_reader_screen.dart';
import 'devotional_reader_screen.dart';
import 'egw_book_detail_screen.dart';
import 'reader_screen.dart';

class AllHighlightsScreen extends StatefulWidget {
  final String initialFilter;

  const AllHighlightsScreen({super.key, this.initialFilter = 'all'});

  @override
  State<AllHighlightsScreen> createState() => _AllHighlightsScreenState();
}

class _AllHighlightsScreenState extends State<AllHighlightsScreen> {
  late Future<List<_HighlightEntry>> _future;
  late String _filter;

  static const List<String> _monthNames = [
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

  static const Map<String, String> _devotionalCoverFileByCode = {
    'AG': 'AG.jpg',
    'BLJ': 'BLJ.jpg',
    'CC': 'CC.jpg',
    'CTR': 'CTr.jpg',
    'FH': 'FH.jpg',
    'FLB': 'FLB.jpg',
    'HB': 'HB.jpg',
    'HP': 'HP.jpg',
    'LHU': 'LHU.jpg',
    'MAR': 'MAR.jpg',
    'ML': 'ML.jpg',
    'OFC': 'OFC.jpg',
    'OHC': 'OHC.jpg',
    'RC': 'RC.jpg',
    'SD': 'SD.jpg',
    'TDG': 'TDG.jpg',
    'TMK': 'TMK.jpg',
    'UL': 'UL.jpg',
    'YRP': 'YRP.jpg',
    'RR': 'RRe.jpg',
    'RRE': 'RRe.jpg',
    'WGD': 'WGD.jpg',
    'SDG': 'SD.jpg',
    'JNN': 'JNN.jpg',
    'JNAN': 'JNN.jpg',
  };

  @override
  void initState() {
    super.initState();
    _filter = widget.initialFilter;
    _future = _loadHighlights(includeRemoteLookups: false);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _refreshHighlightsFromSync();
    });
  }

  Future<void> _refreshHighlightsFromSync() async {
    final refreshed = await _loadHighlights(includeRemoteLookups: true);
    if (!mounted) return;
    setState(() {
      _future = Future.value(refreshed);
    });
  }

  Future<List<_HighlightEntry>> _loadHighlights({
    bool includeRemoteLookups = true,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final entries = <_HighlightEntry>[];

    if (widget.initialFilter == 'bible') {
      await _collectBibleHighlights(
        entries,
        prefs,
        includeVerseLookup: includeRemoteLookups,
      );
    } else {
      await Future.wait([
        _collectEgwHighlights(
          entries,
          includeRemoteLookups: includeRemoteLookups,
        ),
        _collectDevotionalHighlights(
          entries,
          includeRemoteLookups: includeRemoteLookups,
        ),
        _collectLessonHighlights(
          entries,
          prefs,
          includeRemoteLookups: includeRemoteLookups,
        ),
        _collectBibleHighlights(
          entries,
          prefs,
          includeVerseLookup: includeRemoteLookups,
        ),
      ]);
    }

    entries.sort((a, b) => b.sortKey.compareTo(a.sortKey));
    return entries;
  }

  Future<void> _collectEgwHighlights(
    List<_HighlightEntry> entries, {
    bool includeRemoteLookups = true,
  }) async {
    final api = EgwApiService();
    final booksById = await _loadCachedEgwBooks();

    if (includeRemoteLookups) {
      try {
        final books = await api.fetchBooks().timeout(
          const Duration(seconds: 12),
        );
        for (final item in books) {
          if (item is! Map) continue;
          final code = (item['code'] ?? '').toString();
          final id = (item['book_id'] ?? item['id'] ?? '').toString();
          if (id.isEmpty) continue;
          booksById[id] = BookMeta(
            id: id,
            title: (item['title'] ?? 'EGW Book').toString(),
            author: 'Ellen G. White',
            coverImage: EgwCoverResolver.resolve(bookId: id, code: code),
            filePath: '',
            tags: [code],
          );
        }
      } catch (_) {
        // Local and cloud keys below still keep the highlights visible.
      }
    }

    final resourceIds = <String>{
      ...await _localJsonHighlightResourceIdsFor('egw'),
      if (includeRemoteLookups) ...booksById.keys,
      if (includeRemoteLookups)
        ...await HighlightSyncService.listCloudResourceIds('egw'),
    };

    for (final id in resourceIds) {
      final raw = await HighlightSyncService.loadJson(
        resourceType: 'egw',
        resourceId: id,
        localKey: 'highlights_$id',
      );
      if (raw == null || raw.trim().isEmpty) continue;

      try {
        final decoded = jsonDecode(raw);
        if (decoded is! List) continue;
        for (final item in decoded) {
          if (item is! Map) continue;
          final highlight = UserHighlight.fromJson(
            Map<String, dynamic>.from(item),
          );
          final book = booksById[id];
          final preview = _safePreview(
            highlight.previewText,
            fallback: 'Chapter ${highlight.chapterIndex + 1}',
          );
          entries.add(
            _HighlightEntry(
              type: 'egw',
              title: preview,
              subtitle:
                  '${book?.title ?? 'EGW Book'} • Chapter ${highlight.chapterIndex + 1}',
              colorHex: highlight.colorHex,
              sortKey:
                  'egw:$id:${highlight.chapterIndex}:${highlight.itemIndex}',
              onOpen: book == null
                  ? null
                  : (context) => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => EGWBookDetailScreen(
                          bookMeta: book,
                          initialChapterIndex: highlight.chapterIndex,
                          initialIndex: highlight.itemIndex,
                        ),
                      ),
                    ),
            ),
          );
        }
      } catch (_) {
        continue;
      }
    }
  }

  Future<void> _collectDevotionalHighlights(
    List<_HighlightEntry> entries, {
    bool includeRemoteLookups = true,
  }) async {
    final api = EgwApiService();
    final booksById = await _loadCachedDevotionalBooks();

    if (includeRemoteLookups) {
      try {
        final books = await api.fetchAllDevotionals().timeout(
          const Duration(seconds: 12),
        );
        for (final item in books) {
          if (item is! Map) continue;
          final id = (item['book_id'] ?? item['id'] ?? '').toString();
          if (id.isEmpty) continue;
          final title = (item['title'] ?? 'Devotional').toString();
          final code = (item['code'] ?? '').toString();
          booksById[id] = _DevotionalBookInfo(
            id: id,
            title: title,
            coverImagePath: _resolveDevotionalCoverPath(code, title),
          );
        }
      } catch (_) {
        // Continue with cloud/local IDs if the EGW API is slow.
      }
    }

    final resourceIds = <String>{
      ...await _localJsonHighlightResourceIdsFor('devotional'),
      if (includeRemoteLookups) ...booksById.keys,
      if (includeRemoteLookups)
        ...await HighlightSyncService.listCloudResourceIds('devotional'),
    };

    for (final id in resourceIds) {
      final raw = await HighlightSyncService.loadJson(
        resourceType: 'devotional',
        resourceId: id,
        localKey: 'highlights_$id',
      );
      if (raw == null || raw.trim().isEmpty) continue;

      try {
        final decoded = jsonDecode(raw);
        if (decoded is! List) continue;
        for (final item in decoded) {
          if (item is! Map) continue;
          final highlight = DevotionalHighlight.fromJson(
            Map<String, dynamic>.from(item),
          );
          final book = booksById[id];
          final monthIndex = highlight.month.clamp(0, 11);
          entries.add(
            _HighlightEntry(
              type: 'devotional',
              title: _safePreview(
                highlight.previewText,
                fallback: 'Day ${highlight.day}',
              ),
              subtitle:
                  '${book?.title ?? 'Devotional'} • ${_monthNames[monthIndex]} ${highlight.day}',
              colorHex: highlight.colorHex,
              sortKey:
                  'devotional:$id:${highlight.month}:${highlight.day}:${highlight.paragraphIndex}',
              onOpen: book == null
                  ? null
                  : (context) => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => DevotionalReaderScreen(
                          bookId: book.id,
                          bookTitle: book.title,
                          coverImagePath: book.coverImagePath,
                          monthIndex: monthIndex,
                          monthName: _monthNames[monthIndex],
                          initialDay: highlight.day,
                          initialParagraphIndex: highlight.paragraphIndex,
                        ),
                      ),
                    ),
            ),
          );
        }
      } catch (_) {
        continue;
      }
    }
  }

  Future<void> _collectLessonHighlights(
    List<_HighlightEntry> entries,
    SharedPreferences prefs, {
    bool includeRemoteLookups = true,
  }) async {
    const prefix = 'lesson_text_highlights_';
    final sourcesByLocalKey = <String, _LessonHighlightSource>{};

    for (final key in prefs.getKeys().where((key) => key.startsWith(prefix))) {
      sourcesByLocalKey[key] = _LessonHighlightSource(
        resourceId: key,
        localKey: key,
      );
    }

    if (includeRemoteLookups) {
      final cloudIds = await HighlightSyncService.listCloudResourceIds(
        'lesson',
      );
      for (final id in cloudIds) {
        final localKey = id.startsWith(prefix) ? id : '$prefix$id';
        sourcesByLocalKey.putIfAbsent(
          localKey,
          () => _LessonHighlightSource(resourceId: id, localKey: localKey),
        );
      }
    }

    for (final source in sourcesByLocalKey.values) {
      final highlights = includeRemoteLookups
          ? await HighlightSyncService.loadStringList(
              resourceType: 'lesson',
              resourceId: source.resourceId,
              localKey: source.localKey,
            )
          : prefs.getStringList(source.localKey) ?? const <String>[];
      if (highlights.isEmpty) continue;
      final lessonIndex = _lessonIndexFromHighlightKey(source.localKey);

      for (var i = 0; i < highlights.length; i++) {
        final text = highlights[i].trim();
        if (text.isEmpty) continue;
        entries.add(
          _HighlightEntry(
            type: 'lesson',
            title: _safePreview(text),
            subtitle: 'Sabbath School Lesson',
            colorHex: AppHighlightTheme.yellowStorageHex,
            sortKey: 'lesson:$lessonIndex:$i',
            onOpen: (context) => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => ReaderScreen(
                  lessonIndex: lessonIndex,
                  lessonTitle: 'Highlighted Lesson',
                  initialHighlightedText: text,
                ),
              ),
            ),
          ),
        );
      }
    }
  }

  Future<void> _collectBibleHighlights(
    List<_HighlightEntry> entries,
    SharedPreferences prefs, {
    bool includeVerseLookup = true,
  }) async {
    const prefix = 'bible_highlights_';
    final api = BibleApiService();

    for (final key in prefs.getKeys().where((key) => key.startsWith(prefix))) {
      final rest = key.substring(prefix.length);
      final divider = rest.indexOf('_');
      if (divider <= 0) continue;

      final versionName = rest.substring(0, divider);
      final chapterId = rest.substring(divider + 1);
      final version = _versionFromName(versionName);
      if (version == null || chapterId.isEmpty) continue;

      final stored = prefs.getStringList(key) ?? const <String>[];
      if (stored.isEmpty) continue;

      List<Map<String, String>> verses = const [];
      if (includeVerseLookup) {
        try {
          verses = await api.fetchChapterVerses(chapterId, version: version);
        } catch (_) {
          verses = const [];
        }
      }

      for (final rawIndex in stored) {
        final verseIndex = int.tryParse(rawIndex);
        if (verseIndex == null) continue;
        final verseNumber = verseIndex + 1;
        final verse = verseIndex >= 0 && verseIndex < verses.length
            ? verses[verseIndex]
            : null;
        final reference = _referenceFromChapterId(chapterId, verseNumber);
        final text = (verse?['text'] ?? '').trim();

        entries.add(
          _HighlightEntry(
            type: 'bible',
            title: text.isEmpty ? reference : _safePreview(text),
            subtitle: '$reference • ${version.label}',
            colorHex: '0xFFFFB74D',
            sortKey: 'bible:${version.name}:$chapterId:$verseIndex',
            onOpen: (context) => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => BibleReaderScreen(
                  chapterId: chapterId,
                  reference: reference,
                  targetVerse: verseNumber,
                  version: version,
                ),
              ),
            ),
          ),
        );
      }
    }
  }

  BibleVersion? _versionFromName(String name) {
    for (final version in BibleVersion.values) {
      if (version.name == name) return version;
    }
    return null;
  }

  String _referenceFromChapterId(String chapterId, int verse) {
    final lastDot = chapterId.lastIndexOf('.');
    if (lastDot == -1) return '$chapterId:$verse';
    return '${chapterId.substring(0, lastDot)} ${chapterId.substring(lastDot + 1)}:$verse';
  }

  String _resolveDevotionalCoverPath(String rawCode, String rawTitle) {
    final normalizedCode = rawCode.trim().toUpperCase();
    final normalizedTitle = rawTitle.toLowerCase().trim();
    if (normalizedTitle.contains('radiant religion')) {
      return 'assets/Images/egw/RRe.jpg';
    }
    if (normalizedTitle.contains('with god at dawn')) {
      return 'assets/Images/egw/WGD.jpg';
    }
    if (normalizedTitle.contains('sons and daughters of god')) {
      return 'assets/Images/egw/SD.jpg';
    }
    if (normalizedTitle.contains('jesus') &&
        normalizedTitle.contains('name above all names')) {
      return 'assets/Images/egw/JNN.jpg';
    }
    final fileName =
        _devotionalCoverFileByCode[normalizedCode] ?? '$normalizedCode.jpg';
    return normalizedCode.isEmpty
        ? 'assets/Images/egw.png'
        : 'assets/Images/egw/$fileName';
  }

  String _lessonIndexFromHighlightKey(String key) {
    const prefix = 'lesson_text_highlights_';
    final raw = key.startsWith(prefix) ? key.substring(prefix.length) : key;
    final duplicatedLang = RegExp(r'^[a-z]{2}_([a-z]{2}/.+)$').firstMatch(raw);
    if (duplicatedLang != null) {
      return duplicatedLang.group(1)!;
    }

    final storageLang = RegExp(r'^[a-z]{2}_(.+)$').firstMatch(raw);
    if (storageLang != null) {
      return storageLang.group(1)!;
    }

    return raw;
  }

  Future<Set<String>> _localJsonHighlightResourceIdsFor(
    String sourceType,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    const prefix = 'highlights_';
    final ids = <String>{};

    for (final key in prefs.getKeys().where((key) => key.startsWith(prefix))) {
      final id = key.substring(prefix.length);
      if (id.trim().isEmpty) continue;
      final raw = prefs.getString(key);
      if (raw == null || raw.trim().isEmpty) continue;

      try {
        final decoded = jsonDecode(raw);
        if (decoded is! List || decoded.isEmpty || decoded.first is! Map) {
          continue;
        }
        final first = Map<String, dynamic>.from(decoded.first as Map);
        final isDevotional =
            first.containsKey('bookId') &&
            first.containsKey('month') &&
            first.containsKey('day');
        final isEgw =
            first.containsKey('chapterIndex') &&
            first.containsKey('itemIndex') &&
            !isDevotional;

        if ((sourceType == 'devotional' && isDevotional) ||
            (sourceType == 'egw' && isEgw)) {
          ids.add(id);
        }
      } catch (_) {
        continue;
      }
    }

    return ids;
  }

  Future<Map<String, BookMeta>> _loadCachedEgwBooks() async {
    final booksById = <String, BookMeta>{};
    try {
      final box = await Hive.openBox('devotionals_cache');
      final raw = box.get('egw_library_books_en_v1');
      final decoded = raw is String ? jsonDecode(raw) : raw;
      if (decoded is! List) return booksById;

      for (final item in decoded.whereType<Map>()) {
        final json = Map<String, dynamic>.from(item);
        final id = (json['book_id'] ?? json['id'] ?? '').toString();
        if (id.isEmpty) continue;
        final code = (json['code'] ?? '').toString();
        booksById[id] = BookMeta(
          id: id,
          title: (json['title'] ?? 'EGW Book').toString(),
          author: 'Ellen G. White',
          coverImage: EgwCoverResolver.resolve(bookId: id, code: code),
          filePath: '',
          tags: [code],
        );
      }
    } catch (_) {
      // Cached metadata is a convenience; highlights still render generically.
    }
    return booksById;
  }

  Future<Map<String, _DevotionalBookInfo>> _loadCachedDevotionalBooks() async {
    final booksById = <String, _DevotionalBookInfo>{};
    try {
      final box = await Hive.openBox('library_list_box');
      final raw = box.get('cached_devotional_books_list');
      final decoded = raw is String ? jsonDecode(raw) : raw;
      if (decoded is! List) return booksById;

      for (final item in decoded.whereType<Map>()) {
        final json = Map<String, dynamic>.from(item);
        final id = (json['book_id'] ?? json['id'] ?? '').toString();
        if (id.isEmpty) continue;
        final title = (json['title'] ?? 'Devotional').toString();
        final code = (json['code'] ?? '').toString();
        final imagePath = (json['imagePath'] ?? '').toString().trim();
        booksById[id] = _DevotionalBookInfo(
          id: id,
          title: title,
          coverImagePath: imagePath.isNotEmpty
              ? imagePath
              : _resolveDevotionalCoverPath(code, title),
        );
      }
    } catch (_) {
      // Cached metadata is a convenience; highlights still render generically.
    }
    return booksById;
  }

  String _safePreview(String text, {String fallback = 'Highlight'}) {
    final cleaned = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (cleaned.isEmpty) return fallback;
    return cleaned.length > 120 ? '${cleaned.substring(0, 120)}...' : cleaned;
  }

  @override
  Widget build(BuildContext context) {
    final appColors = Theme.of(context).extension<AppColors>();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF101216) : const Color(0xFFF7F8FC);
    final filters = widget.initialFilter == 'bible'
        ? const [('bible', 'Bible')]
        : const [
            ('all', 'All'),
            ('lesson', 'Lessons'),
            ('bible', 'Bible'),
            ('egw', 'EGW'),
            ('devotional', 'Devotionals'),
          ];

    return Scaffold(
      backgroundColor: bg,
      appBar: buildStandardAppBar(
        context: context,
        title: const Text('My Highlights'),
        backgroundColor: appColors!.accent,
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () => setState(
              () => _future = _loadHighlights(includeRemoteLookups: true),
            ),
          ),
        ],
      ),
      body: FutureBuilder<List<_HighlightEntry>>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting &&
              !snapshot.hasData) {
            return const AppSkeletonLoader(
              layout: SkeletonLayout.list,
              itemCount: 8,
            );
          }

          final allEntries = snapshot.data ?? const <_HighlightEntry>[];
          final entries = _filter == 'all'
              ? allEntries
              : allEntries.where((entry) => entry.type == _filter).toList();

          if (allEntries.isEmpty) {
            return const AppEmptyState(
              icon: Icons.highlight_outlined,
              title: 'No Highlights Yet',
              subtitle:
                  'Highlight lessons, Bible verses, EGW books, or devotionals and they will appear here.',
            );
          }

          return Column(
            children: [
              SizedBox(
                height: 58,
                child: ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                  scrollDirection: Axis.horizontal,
                  itemBuilder: (context, index) {
                    final item = filters[index];
                    final selected = _filter == item.$1;
                    return ChoiceChip(
                      selected: selected,
                      label: Text(item.$2),
                      onSelected: (_) => setState(() => _filter = item.$1),
                    );
                  },
                  separatorBuilder: (_, __) => const SizedBox(width: 8),
                  itemCount: filters.length,
                ),
              ),
              Expanded(
                child: entries.isEmpty
                    ? AppEmptyState(
                        icon: Icons.search_off_rounded,
                        title: 'No ${_labelForFilter(_filter)} Highlights',
                        subtitle:
                            'Switch to All or add highlights in this section.',
                        compact: true,
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                        itemCount: entries.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 10),
                        itemBuilder: (context, index) {
                          final entry = entries[index];
                          final color = _parseColor(entry.colorHex);
                          return Card(
                            elevation: 0,
                            color: isDark
                                ? const Color(0xFF181B22)
                                : Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: ListTile(
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 10,
                              ),
                              onTap: entry.onOpen == null
                                  ? null
                                  : () => entry.onOpen!(context),
                              leading: Container(
                                width: 44,
                                height: 44,
                                decoration: BoxDecoration(
                                  color: color.withValues(alpha: 0.26),
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                child: Icon(
                                  _iconForType(entry.type),
                                  color: color,
                                ),
                              ),
                              title: Text(
                                entry.title,
                                maxLines: 3,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              subtitle: Padding(
                                padding: const EdgeInsets.only(top: 6),
                                child: Text(entry.subtitle),
                              ),
                              trailing: entry.onOpen == null
                                  ? null
                                  : const Icon(Icons.chevron_right_rounded),
                            ),
                          );
                        },
                      ),
              ),
            ],
          );
        },
      ),
    );
  }

  String _labelForFilter(String filter) {
    switch (filter) {
      case 'lesson':
        return 'Lesson';
      case 'bible':
        return 'Bible';
      case 'egw':
        return 'EGW';
      case 'devotional':
        return 'Devotional';
      default:
        return '';
    }
  }

  IconData _iconForType(String type) {
    switch (type) {
      case 'lesson':
        return Icons.menu_book_rounded;
      case 'bible':
        return Icons.book_rounded;
      case 'egw':
        return Icons.auto_stories_rounded;
      case 'devotional':
        return Icons.local_florist_rounded;
      default:
        return Icons.highlight_rounded;
    }
  }

  Color _parseColor(String hex) {
    final value = int.tryParse(hex);
    return value == null ? Colors.amber : Color(value);
  }
}

class _HighlightEntry {
  final String type;
  final String title;
  final String subtitle;
  final String colorHex;
  final String sortKey;
  final void Function(BuildContext context)? onOpen;

  const _HighlightEntry({
    required this.type,
    required this.title,
    required this.subtitle,
    required this.colorHex,
    required this.sortKey,
    this.onOpen,
  });
}

class _DevotionalBookInfo {
  final String id;
  final String title;
  final String coverImagePath;

  const _DevotionalBookInfo({
    required this.id,
    required this.title,
    required this.coverImagePath,
  });
}

class _LessonHighlightSource {
  final String resourceId;
  final String localKey;

  const _LessonHighlightSource({
    required this.resourceId,
    required this.localKey,
  });
}
