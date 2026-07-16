import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:hive_flutter/hive_flutter.dart';
import '../services/egw_api_service.dart';
import '../services/highlight_sync_service.dart';
import '../services/sync_service.dart';
import 'devotional_daily_list_screen.dart';
import 'devotional_reader_screen.dart'
    show DevotionalHighlight, DevotionalReaderScreen;
import '../utils/global_devotional_search.dart';
import '../widgets/app_ui.dart';
import '../widgets/connection_error_card.dart';
import '../widgets/skeleton_loader.dart';
import '../theme/app_colors.dart';

// ✅ Local Model
class DevotionalBook {
  final String id;
  final String title;
  final String code;
  final String imagePath;

  DevotionalBook({
    required this.id,
    required this.title,
    required this.code,
    required this.imagePath,
  });
}

class _LibraryHighlightEntry {
  final DevotionalBook book;
  final DevotionalHighlight highlight;

  _LibraryHighlightEntry({required this.book, required this.highlight});

  String get preview {
    final text = highlight.previewText.trim();
    if (text.isNotEmpty) return text;
    return "Day ${highlight.day}";
  }
}

class DevotionalsLibraryScreen extends StatefulWidget {
  const DevotionalsLibraryScreen({super.key});

  @override
  State<DevotionalsLibraryScreen> createState() =>
      _DevotionalsLibraryScreenState();
}

class _DevotionalsLibraryScreenState extends State<DevotionalsLibraryScreen> {
  final EgwApiService _apiService = EgwApiService();
  static const String _downloadManifestPrefix = 'download_manifest_';
  static const List<String> _requiredDevotionalTitles = [
    'Radiant Religion',
    'With God at Dawn',
    'Sons and Daughters of God',
    'Jesus, Name Above All Names',
  ];
  static const String _egwCoverBasePath = 'assets/Images/egw/';
  static const String _defaultDevotionalCoverPath = 'assets/Images/egw.png';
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
    // Additional EGW devotionals / aliases
    'RR': 'RRe.jpg',
    'RRE': 'RRe.jpg',
    'WGD': 'WGD.jpg',
    'SDG': 'SD.jpg',
    'JNN': 'JNN.jpg',
    'JNAN': 'JNN.jpg',
  };
  static const Set<String> _blockedDevotionalTitles = {'royalty and ruin'};

  List<DevotionalBook> _books = [];
  bool _isLoading = true;

  Set<String> _downloadedBooks = {};
  final Set<String> _downloadingBooks = {};
  final Set<String> _pausedBooks = {};
  final Set<String> _stopRequestedBooks = {};
  final Map<String, double> _downloadProgress = {};
  Map<String, Map<String, dynamic>> _downloadManifests = {};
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

  String _normalizeLabel(String value) {
    return value.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();
  }

  bool _shouldExcludeBook(String titleRaw, String codeRaw) {
    final normalizedTitle = _normalizeLabel(titleRaw);
    if (_blockedDevotionalTitles.contains(normalizedTitle)) return true;
    // Defensive alias exclusion in case this title arrives with a code variant.
    final normalizedCode = codeRaw.trim().toUpperCase();
    return normalizedCode == 'RRUIN';
  }

  String _resolveDevotionalCoverPath(String rawCode, String rawTitle) {
    final normalizedCode = rawCode.trim().toUpperCase();
    final normalizedTitle = _normalizeLabel(rawTitle);

    if (normalizedTitle.contains('radiant religion')) {
      return '${_egwCoverBasePath}RRe.jpg';
    }
    if (normalizedTitle.contains('with god at dawn')) {
      return '${_egwCoverBasePath}WGD.jpg';
    }
    if (normalizedTitle.contains('sons and daughters of god')) {
      return '${_egwCoverBasePath}SD.jpg';
    }
    if (normalizedTitle.contains('jesus') &&
        normalizedTitle.contains('name above all names')) {
      return '${_egwCoverBasePath}JNN.jpg';
    }

    if (normalizedCode.isEmpty) return 'assets/Images/egw.png';

    final fileName =
        _devotionalCoverFileByCode[normalizedCode] ?? '$normalizedCode.jpg';
    return '$_egwCoverBasePath$fileName';
  }

  bool _cacheContainsRequiredDevotionals(List<DevotionalBook> books) {
    final normalizedTitles = books
        .map(
          (b) => b.title.toLowerCase().replaceAll(RegExp(r'\s+'), ' ').trim(),
        )
        .toSet();

    for (final requiredTitle in _requiredDevotionalTitles) {
      final normalized = requiredTitle
          .toLowerCase()
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      if (!normalizedTitles.contains(normalized)) return false;
    }
    return true;
  }

  bool _cacheHasRequiredDevotionalCovers(List<DevotionalBook> books) {
    final normalizedRequired = _requiredDevotionalTitles
        .map(_normalizeLabel)
        .toSet();

    final requiredBooks = books
        .where((b) => normalizedRequired.contains(_normalizeLabel(b.title)))
        .toList();

    if (requiredBooks.length < _requiredDevotionalTitles.length) return false;
    return requiredBooks.every(
      (b) => b.imagePath != _defaultDevotionalCoverPath,
    );
  }

  @override
  void initState() {
    super.initState();
    _loadDownloadedStatus();
    _fetchDevotionals();
  }

  Future<void> _loadDownloadedStatus() async {
    final Box cacheBox = await Hive.openBox('devotionals_cache');
    final Set<String> completed = {};
    final Map<String, Map<String, dynamic>> manifests = {};

    for (final dynamic key in cacheBox.keys) {
      if (key is! String || !key.startsWith(_downloadManifestPrefix)) {
        continue;
      }

      final dynamic rawManifest = cacheBox.get(key);
      if (rawManifest is! Map) continue;

      final String bookId = key.substring(_downloadManifestPrefix.length);
      final manifest = Map<String, dynamic>.from(rawManifest);

      final dynamic rawToc = cacheBox.get('toc_list_$bookId');
      final int tocContentCount = _countContentReadingsFromCachedToc(rawToc);
      final bool hasFullYear = tocContentCount >= 360;
      if (!hasFullYear) {
        manifest['isComplete'] = false;
        manifest['tocContentCount'] = tocContentCount;
        await cacheBox.put(key, manifest);
      }

      manifests[bookId] = manifest;
      if (manifest['isComplete'] == true) {
        completed.add(bookId);
      }
    }

    if (mounted) {
      setState(() {
        _downloadedBooks = completed;
        _downloadManifests = manifests;
      });
    }
  }

  bool _isNonContentTocItem(String title) {
    const monthNames = [
      "January",
      "February",
      "March",
      "April",
      "May",
      "June",
      "July",
      "August",
      "September",
      "October",
      "November",
      "December",
    ];
    final lowerTitle = title.toLowerCase();
    return monthNames.contains(title) ||
        lowerTitle.contains("preface") ||
        lowerTitle.contains("foreword") ||
        lowerTitle.contains("introduction") ||
        lowerTitle == "contents";
  }

  List<Map<String, dynamic>> _flattenTocEntries(List<dynamic> source) {
    final List<Map<String, dynamic>> flat = [];
    final Set<String> seen = {};

    void visit(dynamic node) {
      if (node is! Map) return;
      final item = Map<String, dynamic>.from(node);
      final title = (item['title'] ?? "").toString().trim();
      final hasAnyId =
          item['id'] != null ||
          item['para_id'] != null ||
          item['chapter_id'] != null;
      final looksLikeTocNode = title.isNotEmpty || hasAnyId;

      if (looksLikeTocNode) {
        final key =
            "$title|${item['id'] ?? ''}|${item['para_id'] ?? ''}|${item['chapter_id'] ?? ''}";
        if (!seen.contains(key)) {
          seen.add(key);
          flat.add(item);
        }
      }

      for (final value in item.values) {
        if (value is Map) {
          visit(value);
        } else if (value is List) {
          for (final child in value) {
            visit(child);
          }
        }
      }
    }

    for (final entry in source) {
      visit(entry);
    }
    return flat;
  }

  int _countContentReadingsFromCachedToc(dynamic rawToc) {
    try {
      List<dynamic> toc = [];
      if (rawToc is String) {
        final decoded = jsonDecode(rawToc);
        if (decoded is List) toc = decoded;
      } else if (rawToc is List) {
        toc = rawToc;
      }

      final flatToc = _flattenTocEntries(toc);
      int count = 0;
      for (final item in flatToc) {
        final title = (item['title'] ?? "").toString().trim();
        if (_isNonContentTocItem(title)) continue;
        count++;
      }
      return count;
    } catch (_) {
      return 0;
    }
  }

  int _extractChapterId(Map<String, dynamic> item) {
    int parseInt(dynamic value) => int.tryParse((value ?? '').toString()) ?? 0;

    int chapterId = parseInt(item['id']);
    if (chapterId > 0) return chapterId;

    chapterId = parseInt(item['chapter_id']);
    if (chapterId > 0) return chapterId;

    final String pId = (item['para_id'] ?? '').toString();
    if (pId.isNotEmpty) {
      final values = RegExp(r'\d+')
          .allMatches(pId)
          .map((m) => int.tryParse(m.group(0) ?? '') ?? 0)
          .where((n) => n > 0)
          .toList();
      if (values.isNotEmpty) return values.last;
    }

    final String pathLike =
        (item['path'] ?? item['url'] ?? item['href'] ?? item['link'] ?? '')
            .toString();
    if (pathLike.isNotEmpty) {
      final chapterMatch = RegExp(r'/chapter/(\d+)').firstMatch(pathLike);
      if (chapterMatch != null) {
        final byPath = int.tryParse(chapterMatch.group(1) ?? '') ?? 0;
        if (byPath > 0) return byPath;
      }
      final trailingNumber = RegExp(r'(\d+)(?:\D*)$').firstMatch(pathLike);
      if (trailingNumber != null) {
        final byTrailing = int.tryParse(trailingNumber.group(1) ?? '') ?? 0;
        if (byTrailing > 0) return byTrailing;
      }
    }

    return 0;
  }

  bool _isValidChapterContent(String rawHtml) {
    final content = rawHtml.trim();
    if (content.isEmpty) return false;

    final lower = content.toLowerCase();
    return !lower.startsWith('error ') &&
        !lower.contains('chapter request failed') &&
        !lower.contains('connection error') &&
        !lower.contains('no text content found.');
  }

  Future<String> _fetchChapterWithRetry(
    String bookId,
    int chapterId, {
    int retries = 2,
  }) async {
    int attempt = 0;
    while (true) {
      try {
        return await _apiService.fetchChapterContent(bookId, chapterId);
      } catch (e) {
        if (attempt >= retries) rethrow;
        await Future.delayed(Duration(milliseconds: 400 * (attempt + 1)));
        attempt++;
      }
    }
  }

  void _pauseDownload(String bookId) {
    if (!_downloadingBooks.contains(bookId)) return;
    setState(() => _pausedBooks.add(bookId));
  }

  void _resumeDownload(String bookId) {
    if (!_downloadingBooks.contains(bookId)) return;
    setState(() => _pausedBooks.remove(bookId));
  }

  void _stopDownload(String bookId) {
    if (!_downloadingBooks.contains(bookId)) return;
    setState(() {
      _stopRequestedBooks.add(bookId);
      _pausedBooks.remove(bookId);
    });
  }

  Future<void> _showDownloadOptions(
    DevotionalBook book, {
    required bool isDownloading,
    required bool isPaused,
    required bool isDownloaded,
    required bool isPartial,
  }) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (context) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!isDownloading)
                ListTile(
                  leading: Icon(isPartial ? Icons.play_arrow : Icons.download),
                  title: Text(isPartial ? "Continue Download" : "Download"),
                  onTap: () => Navigator.pop(context, "start"),
                ),
              if (isDownloading && !isPaused)
                ListTile(
                  leading: const Icon(Icons.pause_circle_outline),
                  title: const Text("Pause Download"),
                  onTap: () => Navigator.pop(context, "pause"),
                ),
              if (isDownloading && isPaused)
                ListTile(
                  leading: const Icon(Icons.play_circle_outline),
                  title: const Text("Resume Download"),
                  onTap: () => Navigator.pop(context, "resume"),
                ),
              if (isDownloading)
                ListTile(
                  leading: const Icon(
                    Icons.stop_circle_outlined,
                    color: Colors.red,
                  ),
                  title: const Text("Stop Download"),
                  onTap: () => Navigator.pop(context, "stop"),
                ),
              if (!isDownloading && (isDownloaded || isPartial))
                ListTile(
                  leading: const Icon(Icons.delete_outline, color: Colors.red),
                  title: const Text("Delete Download"),
                  onTap: () => Navigator.pop(context, "delete"),
                ),
            ],
          ),
        );
      },
    );

    switch (action) {
      case "start":
        _downloadBookContent(book);
        break;
      case "pause":
        _pauseDownload(book.id);
        break;
      case "resume":
        _resumeDownload(book.id);
        break;
      case "stop":
        _stopDownload(book.id);
        break;
      case "delete":
        _deleteBookDownloads(book);
        break;
    }
  }

  Future<bool> _hasNetworkConnection() async {
    final List<ConnectivityResult> results = await Connectivity()
        .checkConnectivity();
    return !results.contains(ConnectivityResult.none);
  }

  Future<bool> _hasOfflineDataForBook(String bookId) async {
    if (_downloadedBooks.contains(bookId)) return true;

    final manifest = _downloadManifests[bookId];
    if (manifest != null && (manifest['downloadedCount'] ?? 0) > 0) {
      return true;
    }

    final Box cacheBox = await Hive.openBox('devotionals_cache');
    if (cacheBox.containsKey('toc_list_$bookId')) {
      final tocCount = _countContentReadingsFromCachedToc(
        cacheBox.get('toc_list_$bookId'),
      );
      if (tocCount > 0) return true;
    }

    final chapterPrefix = 'dev_${bookId}_chap_';
    final datePrefix = 'dev_${bookId}_m';
    for (final dynamic key in cacheBox.keys) {
      if (key is! String) continue;
      if (key.startsWith(chapterPrefix) || key.startsWith(datePrefix)) {
        return true;
      }
    }
    return false;
  }

  Future<bool> _showOfflineNoDataModal(DevotionalBook book) async {
    if (!mounted) return false;
    final result = await showModernConnectionDialog<bool>(
      context: context,
      title: 'Download needed',
      message:
          "You're offline and ${book.title} is not downloaded yet. Connect once to download this devotional for offline reading.",
      secondaryLabel: 'Close',
      primaryLabel: 'Download',
      secondaryValue: false,
      primaryValue: true,
      showPrimary: true,
    );
    return result == true;
  }

  Future<void> _openBookIfAvailable(
    DevotionalBook book, {
    required bool isDownloading,
    required bool isPaused,
    required bool isDownloaded,
    required bool isPartial,
  }) async {
    final bool hasOfflineData = await _hasOfflineDataForBook(book.id);
    if (hasOfflineData) {
      if (!mounted) return;
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => MonthSelectionScreen(book: book),
        ),
      );
      return;
    }

    final bool hasInternet = await _hasNetworkConnection();
    if (hasInternet) {
      if (!mounted) return;
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => MonthSelectionScreen(book: book),
        ),
      );
      return;
    }

    final openDownloadOptions = await _showOfflineNoDataModal(book);
    if (openDownloadOptions) {
      await _showDownloadOptions(
        book,
        isDownloading: isDownloading,
        isPaused: isPaused,
        isDownloaded: isDownloaded,
        isPartial: isPartial,
      );
    }
  }

  Future<void> _deleteBookDownloads(DevotionalBook book) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text("Delete Offline Download?"),
        content: Text("Remove cached chapters for ${book.title}?"),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text("Cancel"),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text("Delete"),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    final Box cacheBox = await Hive.openBox('devotionals_cache');
    final List<dynamic> keysToDelete = [];
    final String chapterPrefix = 'dev_${book.id}_chap_';
    final String datePrefix = 'dev_${book.id}_m';

    for (final dynamic key in cacheBox.keys) {
      if (key is! String) continue;
      if (key == 'toc_list_${book.id}' ||
          key == '$_downloadManifestPrefix${book.id}' ||
          key.startsWith(chapterPrefix) ||
          key.startsWith(datePrefix)) {
        keysToDelete.add(key);
      }
    }

    for (final dynamic key in keysToDelete) {
      await cacheBox.delete(key);
    }

    if (mounted) {
      setState(() {
        _downloadedBooks.remove(book.id);
        _downloadingBooks.remove(book.id);
        _pausedBooks.remove(book.id);
        _stopRequestedBooks.remove(book.id);
        _downloadProgress.remove(book.id);
        _downloadManifests.remove(book.id);
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text("${book.title} offline download removed."),
          backgroundColor: Theme.of(context).extension<AppColors>()?.textSecondary ?? Colors.blueGrey,
        ),
      );
    }
  }

  Future<void> _clearAllDevotionalDownloads() async {
    if (_downloadingBooks.isNotEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text("Pause or stop active downloads first."),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }

    final Box cacheBox = await Hive.openBox('devotionals_cache');
    final List<String> keysToDelete = [];
    for (final dynamic key in cacheBox.keys) {
      if (key is! String) continue;
      if (key.startsWith('toc_list_') ||
          key.startsWith(_downloadManifestPrefix) ||
          key.startsWith('dev_')) {
        keysToDelete.add(key);
      }
    }

    if (keysToDelete.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text("No devotional downloads to clear."),
          backgroundColor: Theme.of(context).extension<AppColors>()?.textSecondary ?? Colors.blueGrey,
        ),
      );
      return;
    }

    if (!mounted) return;
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text("Clear All Devotional Downloads?"),
        content: Text(
          "This will remove ${keysToDelete.length} cached devotional items.",
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text("Cancel"),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text("Clear"),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    for (final key in keysToDelete) {
      await cacheBox.delete(key);
    }

    if (!mounted) return;
    setState(() {
      _downloadedBooks.clear();
      _downloadingBooks.clear();
      _pausedBooks.clear();
      _stopRequestedBooks.clear();
      _downloadProgress.clear();
      _downloadManifests.clear();
    });

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text("Cleared ${keysToDelete.length} devotional cache items."),
        backgroundColor: Theme.of(context).extension<AppColors>()?.textSecondary ?? Colors.blueGrey,
      ),
    );
  }

  Future<List<_LibraryHighlightEntry>> _collectHighlights() async {
    final entries = <_LibraryHighlightEntry>[];
    for (final book in _books) {
      final raw = await HighlightSyncService.loadJson(
        resourceType: 'devotional',
        resourceId: book.id,
        localKey: 'highlights_${book.id}',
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
          entries.add(_LibraryHighlightEntry(book: book, highlight: highlight));
        }
      } catch (_) {
        continue;
      }
    }

    entries.sort((a, b) {
      final bookCmp = a.book.title.compareTo(b.book.title);
      if (bookCmp != 0) return bookCmp;
      final monthCmp = a.highlight.month.compareTo(b.highlight.month);
      if (monthCmp != 0) return monthCmp;
      final dayCmp = a.highlight.day.compareTo(b.highlight.day);
      if (dayCmp != 0) return dayCmp;
      return a.highlight.paragraphIndex.compareTo(b.highlight.paragraphIndex);
    });
    return entries;
  }

  void _openHighlightEntry(_LibraryHighlightEntry entry) {
    final int safeMonthIndex = entry.highlight.month.clamp(0, 11);
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => DevotionalReaderScreen(
          bookId: entry.book.id,
          bookTitle: entry.book.title,
          coverImagePath: entry.book.imagePath,
          monthIndex: safeMonthIndex,
          monthName: _monthNames[safeMonthIndex],
          initialDay: entry.highlight.day,
          initialParagraphIndex: entry.highlight.paragraphIndex,
        ),
      ),
    );
  }

  void _showHighlightsSheet() {
    showAppBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (context) {
        return FutureBuilder<List<_LibraryHighlightEntry>>(
          future: _collectHighlights(),
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const SizedBox(
                height: 280,
                child: AppSkeletonLoader(
                  layout: SkeletonLayout.list,
                  itemCount: 4,
                ),
              );
            }

            final highlights = snapshot.data ?? const [];
            if (highlights.isEmpty) {
              return const SizedBox(
                height: 280,
                child: AppEmptyState(
                  icon: Icons.highlight_outlined,
                  title: "No Highlights Yet",
                  subtitle:
                      "Highlights you save in devotionals will appear here.",
                  compact: true,
                ),
              );
            }

            return SafeArea(
              child: SizedBox(
                height: MediaQuery.of(context).size.height * 0.72,
                child: Column(
                  children: [
                    const SizedBox(height: 12),
                    Container(
                      width: 42,
                      height: 4,
                      decoration: BoxDecoration(
                        color: Colors.grey[500],
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      "Devotional Highlights",
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                      ),
                    ),
                    const Divider(height: 20),
                    Expanded(
                      child: ListView.separated(
                        itemCount: highlights.length,
                        separatorBuilder: (_, __) => const Divider(height: 1),
                        itemBuilder: (context, index) {
                          final entry = highlights[index];
                          return ListTile(
                            onTap: () {
                              Navigator.pop(context);
                              _openHighlightEntry(entry);
                            },
                            leading: const Icon(Icons.highlight_outlined),
                            title: Text(
                              entry.preview,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text(
                              "${entry.book.title} • Day ${entry.highlight.day}",
                            ),
                            trailing: const Icon(Icons.open_in_new),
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

  // ✅ FIX 1: Safely Handle Old & New Cache Formats
  Future<void> _fetchDevotionals() async {
    if (!mounted) return;
    setState(() => _isLoading = true);

    try {
      final Box libraryBox = await Hive.openBox('library_list_box');
      const String cacheKey = 'cached_devotional_books_list';

      if (libraryBox.containsKey(cacheKey)) {
        try {
          final dynamic cachedData = libraryBox.get(cacheKey);
          List<dynamic> decoded = [];

          // Rescue the old format or parse the new JSON string!
          if (cachedData is String) {
            decoded = jsonDecode(cachedData);
          } else if (cachedData is List) {
            decoded = cachedData;
          }

          final mappedBooks = decoded
              .map((item) {
                final Map<String, dynamic> data = Map<String, dynamic>.from(
                  item,
                );
                return DevotionalBook(
                  id: data['id'].toString(),
                  title: data['title'] ?? 'Unknown',
                  code: (data['code'] ?? '').toString(),
                  imagePath: _resolveDevotionalCoverPath(
                    (data['code'] ?? '').toString(),
                    (data['title'] ?? '').toString(),
                  ),
                );
              })
              .where((book) => book.code.toUpperCase() != 'NL')
              .where((book) => !_shouldExcludeBook(book.title, book.code))
              .toList();

          final hasRequiredTitles = _cacheContainsRequiredDevotionals(
            mappedBooks,
          );
          final hasRequiredCovers = _cacheHasRequiredDevotionalCovers(
            mappedBooks,
          );
          if (!hasRequiredTitles) {
            debugPrint(
              "Cached devotionals missing required titles; refreshing from API.",
            );
          }
          if (hasRequiredTitles && !hasRequiredCovers) {
            debugPrint(
              "Cached devotionals missing required covers; refreshing from API.",
            );
          }

          if (mounted && hasRequiredTitles && hasRequiredCovers) {
            setState(() {
              _books = mappedBooks;
              _isLoading = false;
            });
          }
          if (hasRequiredTitles && hasRequiredCovers) return;
        } catch (e) {
          debugPrint("Cache decode failed, falling back to API: $e");
        }
      }

      final List<dynamic> booksData = await _apiService.fetchAllDevotionals();

      final mappedBooks = booksData
          .map((item) {
            final String code = (item['code'] ?? '').toString();
            return DevotionalBook(
              id: item['book_id'].toString(),
              title: item['title'] ?? 'Unknown',
              code: code,
              imagePath: _resolveDevotionalCoverPath(
                code,
                (item['title'] ?? '').toString(),
              ),
            );
          })
          .where((book) => book.code.toUpperCase() != 'NL')
          .where((book) => !_shouldExcludeBook(book.title, book.code))
          .toList();

      final List<Map<String, String>> dataToCache = mappedBooks
          .map(
            (b) => {
              'id': b.id,
              'title': b.title,
              'code': b.code,
              'imagePath': b.imagePath,
            },
          )
          .toList();

      await libraryBox.put(cacheKey, jsonEncode(dataToCache));

      if (mounted) {
        setState(() {
          _books = mappedBooks;
          _isLoading = false;
        });
      }
    } catch (e) {
      debugPrint("UI Error: $e");
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _downloadBookContent(DevotionalBook book) async {
    if (_downloadingBooks.contains(book.id) ||
        _downloadedBooks.contains(book.id)) {
      return;
    }

    setState(() {
      _downloadingBooks.add(book.id);
      _downloadProgress[book.id] = 0.0;
    });

    try {
      final List<dynamic> toc = await _apiService.fetchTableOfContents(book.id);
      if (toc.isEmpty) {
        throw Exception("Could not fetch chapters for ${book.title}.");
      }

      final Box cacheBox = await Hive.openBox('devotionals_cache');

      // Save TOC for offline list screen
      await cacheBox.put('toc_list_${book.id}', jsonEncode(toc));

      final List<Map<String, dynamic>> flatToc = _flattenTocEntries(toc);
      final int totalReadings = flatToc.where((item) {
        final title = (item['title'] ?? "").toString().trim();
        if (_isNonContentTocItem(title)) return false;
        return _extractChapterId(item) > 0;
      }).length;

      int totalChapters = 0;
      int downloaded = 0;
      int failed = 0;
      int unresolved = 0;
      int processedReadings = 0;
      final List<int> failedChapterIds = [];

      final daysInMonth = [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31];
      final monthNames = [
        "January",
        "February",
        "March",
        "April",
        "May",
        "June",
        "July",
        "August",
        "September",
        "October",
        "November",
        "December",
      ];
      int currentMonthIndex = 0;
      int currentDay = 1;

      for (final tocItem in flatToc) {
        String title = (tocItem['title'] ?? "").toString().trim();

        // 1. SKIP NON-CONTENT ITEMS
        if (_isNonContentTocItem(title)) {
          continue;
        }

        while (_pausedBooks.contains(book.id) &&
            !_stopRequestedBooks.contains(book.id)) {
          await Future.delayed(const Duration(milliseconds: 250));
        }

        if (_stopRequestedBooks.contains(book.id)) {
          break;
        }

        // 2. SMART SYNC CALENDAR
        for (int m = 0; m < monthNames.length; m++) {
          String mName = monthNames[m];
          RegExp dateRegex = RegExp(
            "$mName\\s+(\\d{1,2})\\b",
            caseSensitive: false,
          );
          final match = dateRegex.firstMatch(title);
          if (match != null) {
            currentMonthIndex = m;
            currentDay = int.parse(match.group(1)!);
            break;
          }
        }

        // 3. EXACT ID EXTRACTION
        int chapterId = _extractChapterId(tocItem);
        final String keyDate =
            "dev_${book.id}_m${currentMonthIndex + 1}_d$currentDay";

        if (chapterId == 0) {
          unresolved++;
          continue;
        } else {
          totalChapters++;
          final String keyChap = "dev_${book.id}_chap_$chapterId";

          if (cacheBox.containsKey(keyChap) || cacheBox.containsKey(keyDate)) {
            downloaded++;
          } else {
            try {
              // 4. FETCH AND SAVE
              String rawHtml = await _fetchChapterWithRetry(book.id, chapterId);
              if (!_isValidChapterContent(rawHtml)) {
                throw Exception("Invalid chapter payload");
              }

              final Map<String, dynamic> dataToSave = {
                'title': title,
                'content': rawHtml,
              };

              // 🚀 Save under EXACT keys the reader will use
              await cacheBox.put(keyChap, dataToSave);
              await cacheBox.put(keyDate, dataToSave);
              downloaded++;
            } catch (_) {
              failed++;
              failedChapterIds.add(chapterId);
            }
          }
        }

        // Advance Calendar for every daily reading item to stay aligned with provider.
        currentDay++;
        if (currentDay > daysInMonth[currentMonthIndex]) {
          currentDay = 1;
          currentMonthIndex++;
          if (currentMonthIndex > 11) currentMonthIndex = 0;
        }

        processedReadings++;

        if (mounted) {
          setState(() {
            _downloadProgress[book.id] = totalReadings == 0
                ? 0.0
                : processedReadings / totalReadings;
          });
        }
      }

      final bool wasStopped = _stopRequestedBooks.contains(book.id);
      final bool isComplete =
          !wasStopped && totalChapters > 0 && failed == 0 && unresolved == 0;
      final manifest = <String, dynamic>{
        'bookId': book.id,
        'bookTitle': book.title,
        'downloadedCount': downloaded,
        'failedCount': failed,
        'unresolvedCount': unresolved,
        'totalChapters': totalChapters,
        'failedChapterIds': failedChapterIds,
        'stopped': wasStopped,
        'isComplete': isComplete,
        'updatedAt': DateTime.now().toIso8601String(),
      };
      await cacheBox.put('$_downloadManifestPrefix${book.id}', manifest);
      SyncService.syncNow().catchError((_) {});

      if (isComplete) {
        _downloadedBooks.add(book.id);
      } else {
        _downloadedBooks.remove(book.id);
      }
      _downloadManifests[book.id] = manifest;

      if (mounted && !wasStopped) {
        setState(() {
          _downloadProgress[book.id] = 1.0;
        });
      }

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              wasStopped
                  ? "${book.title}: download stopped at $processedReadings/$totalReadings."
                  : isComplete
                  ? "${book.title} downloaded for offline reading."
                  : "${book.title}: downloaded $downloaded/$totalChapters, failed $failed, unresolved $unresolved.",
            ),
            backgroundColor: wasStopped
                ? (Theme.of(context).extension<AppColors>()?.textSecondary ?? Colors.blueGrey)
                : (isComplete ? Colors.green : Colors.orange),
          ),
        );
      }
    } catch (e) {
      debugPrint("Download Failed for ${book.title}: $e");
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text("Download interrupted. Check your connection."),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _downloadingBooks.remove(book.id);
          _pausedBooks.remove(book.id);
          _stopRequestedBooks.remove(book.id);
          _downloadProgress.remove(book.id);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final appColors = Theme.of(context).extension<AppColors>();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDark ? const Color(0xFF121212) : const Color(0xFFFBFBFD);

    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        title: const Text(
          "Devotionals",
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
        ),
        backgroundColor: appColors!.accent,
        foregroundColor: Colors.white,
        elevation: 0,
        centerTitle: true,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: Colors.white),
          onPressed: () => Navigator.pop(context),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.highlight_outlined, color: Colors.white),
            tooltip: "Highlights",
            onPressed: _showHighlightsSheet,
          ),
          IconButton(
            icon: const Icon(Icons.delete_sweep_rounded, color: Colors.white),
            tooltip: "Clear Downloads",
            onPressed: _clearAllDevotionalDownloads,
          ),
          IconButton(
            icon: const Icon(Icons.search, color: Colors.white),
            onPressed: () => showSearch(
              context: context,
              delegate: GlobalDevotionalSearchDelegate(
                _books,
                downloadedBookIds: _downloadedBooks,
              ),
            ),
          ),
        ],
      ),
      body: _isLoading
          ? const AppSkeletonLoader(layout: SkeletonLayout.cards, itemCount: 6)
          : _books.isEmpty
          ? ConnectionErrorCard(
              title: "Devotionals need internet",
              message:
                  "We could not load devotional books and no cached devotional library is available on this device yet.",
              actionLabel: "Retry",
              onRetry: _fetchDevotionals,
              onCancel: () {
                if (Navigator.canPop(context)) {
                  Navigator.pop(context);
                }
              },
            )
          : GridView.builder(
              padding: const EdgeInsets.all(16),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                childAspectRatio: 0.65,
                crossAxisSpacing: 16,
                mainAxisSpacing: 16,
              ),
              itemCount: _books.length,
              itemBuilder: (context, index) {
                return _buildBookCard(context, _books[index], isDark, appColors);
              },
            ),
    );
  }

  Widget _buildBookCard(
    BuildContext context,
    DevotionalBook book,
    bool isDark,
    AppColors? appColors,
  ) {
    final bool isDownloaded = _downloadedBooks.contains(book.id);
    final bool isDownloading = _downloadingBooks.contains(book.id);
    final bool isPaused = _pausedBooks.contains(book.id);
    final Map<String, dynamic>? manifest = _downloadManifests[book.id];
    final bool isPartial =
        !isDownloaded &&
        manifest != null &&
        ((manifest['downloadedCount'] ?? 0) > 0 ||
            (manifest['failedCount'] ?? 0) > 0);
    final String? statusLabel = isPaused
        ? "Paused"
        : (isDownloading ? "Downloading" : (isPartial ? "Partial" : null));
    final double progress = _downloadProgress[book.id] ?? 0.0;

    return GestureDetector(
      onTap: () => _openBookIfAvailable(
        book,
        isDownloading: isDownloading,
        isPaused: isPaused,
        isDownloaded: isDownloaded,
        isPartial: isPartial,
      ),
      child: Container(
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF1E1E1E) : Colors.white,
          borderRadius: BorderRadius.circular(12),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.1),
              blurRadius: 8,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: ClipRRect(
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(12),
                ),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Image.asset(
                      book.imagePath,
                      fit: BoxFit.cover,
                      errorBuilder: (context, error, stackTrace) => Container(
                        color: const Color(0xFF5D4037),
                        child: Center(
                          child: Text(
                            book.code,
                            style: const TextStyle(
                              color: Colors.white24,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ),
                    ),

                    Positioned(
                      top: 8,
                      right: 8,
                      child: GestureDetector(
                        onTap: () {
                          _showDownloadOptions(
                            book,
                            isDownloading: isDownloading,
                            isPaused: isPaused,
                            isDownloaded: isDownloaded,
                            isPartial: isPartial,
                          );
                        },
                        child: CircleAvatar(
                          radius: 18,
                          backgroundColor: Colors.black.withValues(alpha: 0.7),
                          child: isDownloading
                              ? Stack(
                                  alignment: Alignment.center,
                                  children: [
                                    CircularProgressIndicator(
                                      value: progress > 0 ? progress : null,
                                      color: isPaused
                                          ? Colors.orangeAccent
                                          : Colors.greenAccent,
                                      strokeWidth: 3,
                                    ),
                                    isPaused
                                        ? const Icon(
                                            Icons.pause,
                                            size: 14,
                                            color: Colors.white,
                                          )
                                        : Text(
                                            "${(progress * 100).toInt()}",
                                            style: const TextStyle(
                                              fontSize: 10,
                                              color: Colors.white,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                  ],
                                )
                              : Icon(
                                  isDownloaded
                                      ? Icons.check_circle
                                      : (isPartial
                                            ? Icons.warning_amber_rounded
                                            : Icons.cloud_download),
                                  color: isDownloaded
                                      ? Colors.greenAccent
                                      : (isPartial
                                            ? Colors.orangeAccent
                                            : Colors.white),
                                  size: 20,
                                ),
                        ),
                      ),
                    ),
                    if (statusLabel != null)
                      Positioned(
                        left: 8,
                        top: 8,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: statusLabel == "Paused"
                                ? Colors.orange.withValues(alpha: 0.9)
                                : (statusLabel == "Downloading"
                                      ? Colors.teal.withValues(alpha: 0.9)
                                      : (appColors?.textSecondary ?? Colors.blueGrey).withValues(alpha: 0.9)),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            statusLabel,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
              child: Text(
                book.title,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: isDark ? Colors.white : Colors.black87,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  height: 1.2,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// SCREEN 2: MONTH SELECTION
// -----------------------------------------------------------------------------
class MonthSelectionScreen extends StatelessWidget {
  final DevotionalBook book;
  final String? searchQuery;

  final List<String> months = const [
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

  const MonthSelectionScreen({super.key, required this.book, this.searchQuery});

  @override
  Widget build(BuildContext context) {
    final appColors = Theme.of(context).extension<AppColors>();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDark ? const Color(0xFF121212) : Colors.white;
    final textColor = isDark ? Colors.white : Colors.black87;

    return Scaffold(
      backgroundColor: bgColor,
      appBar: buildStandardAppBar(
        context: context,
        title: Text(
          book.title,
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
        ),
        backgroundColor: appColors!.accent,
        foregroundColor: Colors.white,
        centerTitle: true,
      ),
      body: ListView.separated(
        padding: const EdgeInsets.all(16),
        itemCount: months.length,
        separatorBuilder: (c, i) => const Divider(),
        itemBuilder: (context, index) {
          return ListTile(
            title: Text(
              months[index],
              style: TextStyle(fontSize: 16, color: textColor),
            ),
            trailing: const Icon(
              Icons.arrow_forward_ios,
              size: 14,
              color: Colors.grey,
            ),
            onTap: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => DevotionalDailyListScreen(
                    bookId: book.id,
                    bookTitle: book.title,
                    coverImagePath: book.imagePath,
                    monthIndex: index + 1,
                    monthName: months[index],
                    searchQuery: searchQuery,
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
