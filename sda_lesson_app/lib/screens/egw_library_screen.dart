import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:hive_flutter/hive_flutter.dart';
import '../providers/favorites_provider.dart';
import '../models/book_meta.dart';
import '../services/egw_api_service.dart'; // ✅ Uses the new API Service
import '../services/highlight_sync_service.dart';
import '../services/analytics_service.dart';
import '../services/sync_service.dart';
import '../utils/egw_cover_resolver.dart';
import 'egw_book_detail_screen.dart';
import 'egw_toc_screen.dart';
import '../widgets/app_ui.dart';
import '../widgets/connection_error_card.dart';
import '../widgets/skeleton_loader.dart';

// --- PROVIDER FOR FILTERING ---
final showFavoritesOnlyProvider = StateProvider<bool>((ref) => false);

class _LibraryHighlightEntry {
  final BookMeta book;
  final UserHighlight highlight;

  _LibraryHighlightEntry({required this.book, required this.highlight});

  String get preview {
    final text = highlight.previewText.trim();
    if (text.isNotEmpty) return text;
    return "Chapter ${highlight.chapterIndex + 1}";
  }
}

// --- MAIN SCREEN ---
class EGWLibraryScreen extends ConsumerStatefulWidget {
  const EGWLibraryScreen({super.key});

  @override
  ConsumerState<EGWLibraryScreen> createState() => _EGWLibraryScreenState();
}

class _EGWLibraryScreenState extends ConsumerState<EGWLibraryScreen> {
  final EgwApiService _apiService = EgwApiService();
  static const String _egwManifestPrefix = 'egw_download_manifest_';
  static const String _egwLibraryCacheKey = 'egw_library_books_en_v1';

  List<BookMeta> _allBooks = [];
  bool _isLoading = true;
  Set<String> _downloadedBooks = {};
  final Set<String> _downloadingBooks = {};
  final Set<String> _pausedBooks = {};
  final Set<String> _stopRequestedBooks = {};
  final Map<String, double> _downloadProgress = {};
  Map<String, Map<String, dynamic>> _downloadManifests = {};

  Set<String> get _offlineSearchableBookIds {
    final ids = <String>{..._downloadedBooks};
    for (final entry in _downloadManifests.entries) {
      final downloadedCount = (entry.value['downloadedCount'] as num?) ?? 0;
      if (downloadedCount > 0) {
        ids.add(entry.key);
      }
    }
    return ids;
  }

  @override
  void initState() {
    super.initState();
    _loadDownloadedStatus();
    _loadLibraryFromCache();
    _fetchLibrary();
  }

  Future<void> _loadLibraryFromCache() async {
    try {
      final Box cacheBox = await Hive.openBox('devotionals_cache');
      final dynamic raw = cacheBox.get(_egwLibraryCacheKey);
      if (raw == null) return;

      List<dynamic> decoded = [];
      if (raw is String) {
        final parsed = jsonDecode(raw);
        if (parsed is List) decoded = parsed;
      } else if (raw is List) {
        decoded = raw;
      }

      if (decoded.isEmpty || !mounted) return;

      final mapped = decoded
          .whereType<Map>()
          .map((item) => _mapApiBookToMeta(Map<String, dynamic>.from(item)))
          .toList();

      if (mapped.isEmpty) return;

      setState(() {
        _allBooks = mapped;
        _isLoading = false;
      });
      Future.microtask(() => _warmUpCoverAssets(mapped));
    } catch (_) {
      // Use network fallback silently if cache parsing fails.
    }
  }

  BookMeta _mapApiBookToMeta(Map<String, dynamic> json) {
    final String code = (json['code'] ?? '').toString();
    final String bookId = (json['book_id'] ?? json['id'] ?? '').toString();
    final String coverPath = EgwCoverResolver.resolve(
      bookId: bookId,
      code: code,
    );
    return BookMeta(
      id: bookId,
      title: (json['title'] ?? 'Unknown Title').toString(),
      author: "Ellen G. White",
      coverImage: coverPath,
      filePath: "",
      tags: [if (code.isNotEmpty) code],
    );
  }

  Future<void> _warmUpCoverAssets(List<BookMeta> books) async {
    if (!mounted || books.isEmpty) return;
    final seen = <String>{};
    for (final book in books) {
      if (book.coverImage.isEmpty || seen.contains(book.coverImage)) continue;
      seen.add(book.coverImage);
      try {
        await precacheImage(AssetImage(book.coverImage), context);
      } catch (_) {
        // Ignore invalid/missing cover assets; fallback tile UI handles this.
      }
    }
  }

  Future<void> _loadDownloadedStatus() async {
    final Box cacheBox = await Hive.openBox('devotionals_cache');
    final Set<String> completed = {};
    final Map<String, Map<String, dynamic>> manifests = {};

    for (final dynamic key in cacheBox.keys) {
      if (key is! String || !key.startsWith(_egwManifestPrefix)) continue;
      final dynamic rawManifest = cacheBox.get(key);
      if (rawManifest is! Map) continue;
      final String bookId = key.substring(_egwManifestPrefix.length);
      final manifest = Map<String, dynamic>.from(rawManifest);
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

  Future<List<_LibraryHighlightEntry>> _collectHighlights() async {
    final entries = <_LibraryHighlightEntry>[];
    for (final book in _allBooks) {
      final raw = await HighlightSyncService.loadJson(
        resourceType: 'egw',
        resourceId: book.id,
        localKey: 'highlights_${book.id}',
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
          entries.add(_LibraryHighlightEntry(book: book, highlight: highlight));
        }
      } catch (_) {
        continue;
      }
    }
    entries.sort((a, b) {
      final bookCmp = a.book.title.compareTo(b.book.title);
      if (bookCmp != 0) return bookCmp;
      final chapterCmp = a.highlight.chapterIndex.compareTo(
        b.highlight.chapterIndex,
      );
      if (chapterCmp != 0) return chapterCmp;
      return a.highlight.itemIndex.compareTo(b.highlight.itemIndex);
    });
    return entries;
  }

  void _openHighlightEntry(_LibraryHighlightEntry entry) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => EGWBookDetailScreen(
          bookMeta: entry.book,
          initialChapterIndex: entry.highlight.chapterIndex,
          initialIndex: entry.highlight.itemIndex,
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
                      "Highlights you save in EGW books will appear here.",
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
                      "EGW Highlights",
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
                            subtitle: Text(entry.book.title),
                            trailing: Text(
                              "Ch ${entry.highlight.chapterIndex + 1}",
                              style: const TextStyle(fontSize: 12),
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
      if (title.isNotEmpty || hasAnyId) {
        final k =
            "$title|${item['id'] ?? ''}|${item['para_id'] ?? ''}|${item['chapter_id'] ?? ''}";
        if (!seen.contains(k)) {
          seen.add(k);
          flat.add(item);
        }
      }
      for (final value in item.values) {
        if (value is Map) {
          visit(value);
        } else if (value is List) {
          for (final c in value) {
            visit(c);
          }
        }
      }
    }

    for (final entry in source) {
      visit(entry);
    }
    return flat;
  }

  int _extractChapterId(Map<String, dynamic> item) {
    int chapterId = 0;
    if (item['id'] != null) {
      chapterId = int.tryParse(item['id'].toString()) ?? 0;
    }
    if (chapterId == 0 && item['para_id'] != null) {
      final pId = item['para_id'].toString();
      if (pId.contains('.')) {
        chapterId = int.tryParse(pId.split('.').last) ?? 0;
      } else {
        chapterId = int.tryParse(pId) ?? 0;
      }
    }
    if (chapterId == 0 && item['chapter_id'] != null) {
      chapterId = int.tryParse(item['chapter_id'].toString()) ?? 0;
    }
    if (chapterId == 0 && item['puborder'] != null) {
      chapterId = int.tryParse(item['puborder'].toString()) ?? 0;
    }
    return chapterId;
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

  /// 📡 Fetch Books from API and convert to BookMeta
  Future<void> _fetchLibrary() async {
    if (_allBooks.isEmpty) {
      setState(() => _isLoading = true);
    }

    try {
      final List<dynamic> apiBooks = await _apiService.fetchBooks();

      if (apiBooks.isNotEmpty) {
        final Box cacheBox = await Hive.openBox('devotionals_cache');
        await cacheBox.put(_egwLibraryCacheKey, jsonEncode(apiBooks));
      }

      final List<BookMeta> mappedBooks = apiBooks
          .whereType<Map>()
          .map((json) => _mapApiBookToMeta(Map<String, dynamic>.from(json)))
          .toList();

      if (mounted) {
        setState(() {
          if (mappedBooks.isNotEmpty) {
            _allBooks = mappedBooks;
          }
          _isLoading = false;
        });
        if (mappedBooks.isNotEmpty) {
          Future.microtask(() => _warmUpCoverAssets(mappedBooks));
        }
      }
    } catch (e) {
      debugPrint("Error fetching library: $e");
      if (mounted && _allBooks.isEmpty) {
        setState(() => _isLoading = false);
      }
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
    if (manifest != null && (manifest['downloadedCount'] ?? 0) > 0) return true;

    final Box cacheBox = await Hive.openBox('devotionals_cache');
    if (cacheBox.containsKey('egw_toc_list_$bookId')) return true;
    final chapterPrefix = 'egw_${bookId}_chap_';
    for (final dynamic key in cacheBox.keys) {
      if (key is! String) continue;
      if (key.startsWith(chapterPrefix)) return true;
    }
    return false;
  }

  Future<void> _showOfflineNoDataModal(BookMeta book) async {
    await showModernConnectionDialog<void>(
      context: context,
      title: 'Download needed',
      message:
          "You're offline and ${book.title} is not downloaded yet. Connect to the internet once, then download it for offline reading.",
      secondaryLabel: 'Close',
    );
  }

  Future<void> _openBookIfAvailable(
    BookMeta book, {
    required bool isDownloading,
    required bool isPaused,
    required bool isDownloaded,
    required bool isPartial,
  }) async {
    final hasOfflineData = await _hasOfflineDataForBook(book.id);
    if (hasOfflineData || await _hasNetworkConnection()) {
      if (!mounted) return;
      AnalyticsService().logReadEgw(
        bookTitle: book.title,
        chapterTitle: "Table of Contents",
      );
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => EGWTableOfContentsScreen(bookMeta: book),
        ),
      );
      return;
    }
    await _showOfflineNoDataModal(book);
    await _showDownloadOptions(
      book,
      isDownloading: isDownloading,
      isPaused: isPaused,
      isDownloaded: isDownloaded,
      isPartial: isPartial,
    );
  }

  Future<void> _showDownloadOptions(
    BookMeta book, {
    required bool isDownloading,
    required bool isPaused,
    required bool isDownloaded,
    required bool isPartial,
  }) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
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
      ),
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

  Future<void> _deleteBookDownloads(BookMeta book) async {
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
    final chapterPrefix = 'egw_${book.id}_chap_';
    for (final dynamic key in cacheBox.keys) {
      if (key is! String) continue;
      if (key == 'egw_toc_list_${book.id}' ||
          key == '$_egwManifestPrefix${book.id}' ||
          key.startsWith(chapterPrefix)) {
        keysToDelete.add(key);
      }
    }
    for (final key in keysToDelete) {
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
          backgroundColor: Colors.blueGrey,
        ),
      );
    }
  }

  Future<void> _deleteAllEgwDownloads() async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text("Delete All EGW Downloads?"),
        content: const Text(
          "This will remove all offline EGW content from this device.",
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text("Cancel"),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text("Delete All"),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    final Box cacheBox = await Hive.openBox('devotionals_cache');
    final List<dynamic> keysToDelete = [];

    for (final dynamic key in cacheBox.keys) {
      if (key is! String) continue;
      if (key.startsWith('egw_toc_list_') ||
          key.startsWith(_egwManifestPrefix) ||
          key.startsWith('egw_')) {
        keysToDelete.add(key);
      }
    }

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
      const SnackBar(
        content: Text("All EGW offline downloads removed."),
        backgroundColor: Colors.blueGrey,
      ),
    );
  }

  Future<void> _downloadBookContent(BookMeta book) async {
    if (_downloadingBooks.contains(book.id) ||
        _downloadedBooks.contains(book.id)) {
      return;
    }

    setState(() {
      _downloadingBooks.add(book.id);
      _downloadProgress[book.id] = 0.0;
    });

    try {
      final toc = await _apiService.fetchTableOfContents(book.id);
      if (toc.isEmpty) throw Exception("Could not fetch TOC.");

      final Box cacheBox = await Hive.openBox('devotionals_cache');
      await cacheBox.put('egw_toc_list_${book.id}', jsonEncode(toc));
      final flatToc = _flattenTocEntries(toc);
      final validRows = flatToc
          .where((row) => _extractChapterId(row) != 0)
          .toList();
      final int totalRows = validRows.length;
      int downloaded = 0;
      int failed = 0;
      int unresolved = 0;
      int processed = 0;
      final List<int> failedChapterIds = [];

      for (final row in flatToc) {
        while (_pausedBooks.contains(book.id) &&
            !_stopRequestedBooks.contains(book.id)) {
          await Future.delayed(const Duration(milliseconds: 250));
        }
        if (_stopRequestedBooks.contains(book.id)) break;

        final chapterId = _extractChapterId(row);
        if (chapterId == 0) {
          unresolved++;
          continue;
        }

        final keyChap = 'egw_${book.id}_chap_$chapterId';
        if (cacheBox.containsKey(keyChap)) {
          downloaded++;
        } else {
          try {
            final raw = await _fetchChapterWithRetry(book.id, chapterId);
            if (!_isValidChapterContent(raw)) {
              throw Exception("Invalid chapter payload");
            }
            await cacheBox.put(keyChap, {
              'title': (row['title'] ?? "Chapter $chapterId").toString(),
              'content': raw,
            });
            downloaded++;
          } catch (_) {
            failed++;
            failedChapterIds.add(chapterId);
          }
        }

        processed++;
        if (mounted) {
          setState(() {
            _downloadProgress[book.id] = totalRows == 0
                ? 0.0
                : processed / totalRows;
          });
        }
      }

      final wasStopped = _stopRequestedBooks.contains(book.id);
      final isComplete = !wasStopped && totalRows > 0 && failed == 0;
      final manifest = <String, dynamic>{
        'bookId': book.id,
        'bookTitle': book.title,
        'downloadedCount': downloaded,
        'failedCount': failed,
        'unresolvedCount': unresolved,
        'totalChapters': totalRows,
        'failedChapterIds': failedChapterIds,
        'stopped': wasStopped,
        'isComplete': isComplete,
        'updatedAt': DateTime.now().toIso8601String(),
      };
      await cacheBox.put('$_egwManifestPrefix${book.id}', manifest);
      SyncService.syncNow().catchError((_) {});
      if (isComplete) {
        _downloadedBooks.add(book.id);
      } else {
        _downloadedBooks.remove(book.id);
      }
      _downloadManifests[book.id] = manifest;

      if (mounted && !wasStopped) {
        setState(() => _downloadProgress[book.id] = 1.0);
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              wasStopped
                  ? "${book.title}: download stopped."
                  : isComplete
                  ? "${book.title} downloaded for offline reading."
                  : "${book.title}: downloaded $downloaded/$totalRows, failed $failed.",
            ),
            backgroundColor: wasStopped
                ? Colors.blueGrey
                : (isComplete ? Colors.green : Colors.orange),
          ),
        );
      }
    } catch (e) {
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
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final favorites = ref.watch(favoritesProvider);
    final showOnlyFavorites = ref.watch(showFavoritesOnlyProvider);

    // Filter books based on favorite status
    final displayedBooks = showOnlyFavorites
        ? _allBooks.where((book) => favorites.contains(book.id)).toList()
        : _allBooks;

    double width = MediaQuery.of(context).size.width;
    // Responsive Grid logic
    int columnCount = width > 900 ? 5 : (width > 600 ? 4 : 3);
    double aspectRatio = 0.65; // Taller tiles for book covers

    return WillPopScope(
      onWillPop: () async {
        if (showOnlyFavorites) {
          ref.read(showFavoritesOnlyProvider.notifier).state = false;
          return false;
        }
        return true;
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            showOnlyFavorites ? "Favorite Books" : "Spirit of Prophecy",
          ),
          centerTitle: true,
          backgroundColor: isDark ? null : const Color(0xFF06275C),
          foregroundColor: isDark ? null : Colors.white,

          leading: showOnlyFavorites
              ? IconButton(
                  icon: const Icon(Icons.arrow_back),
                  onPressed: () {
                    ref.read(showFavoritesOnlyProvider.notifier).state = false;
                  },
                )
              : null,

          actions: [
            IconButton(
              icon: const Icon(Icons.highlight_outlined),
              tooltip: "Highlights",
              onPressed: _showHighlightsSheet,
            ),
            IconButton(
              icon: const Icon(Icons.delete_sweep_outlined),
              tooltip: "Delete All Downloads",
              onPressed: _deleteAllEgwDownloads,
            ),
            IconButton(
              icon: Icon(
                showOnlyFavorites ? Icons.bookmark : Icons.bookmark_border,
              ),
              tooltip: "Filter Favorites",
              onPressed: () =>
                  ref.read(showFavoritesOnlyProvider.notifier).state =
                      !showOnlyFavorites,
            ),
            IconButton(
              icon: const Icon(Icons.search),
              onPressed: () => showSearch(
                context: context,
                delegate: EGWSearchDelegate(
                  _allBooks,
                  offlineBookIds: _offlineSearchableBookIds,
                ),
              ),
            ),
          ],
        ),
        body: _isLoading
            ? const AppSkeletonLoader(
                layout: SkeletonLayout.cards,
                itemCount: 6,
              )
            : Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1200),
                  child: displayedBooks.isEmpty
                      ? Center(
                          child: showOnlyFavorites
                              ? const AppEmptyState(
                                  icon: Icons.bookmark_border_rounded,
                                  title: "No favorites yet",
                                  subtitle:
                                      "Books you bookmark in the EGW library will appear here.",
                                )
                              : ConnectionErrorCard(
                                  title: "EGW library needs internet",
                                  message:
                                      "We could not load the Spirit of Prophecy library and no cached library list is available on this device yet.",
                                  actionLabel: "Retry",
                                  onRetry: _fetchLibrary,
                                  onCancel: () {
                                    if (Navigator.canPop(context)) {
                                      Navigator.pop(context);
                                    }
                                  },
                                ),
                        )
                      : GridView.builder(
                          padding: const EdgeInsets.all(16),
                          gridDelegate:
                              SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: columnCount,
                                childAspectRatio: aspectRatio,
                                crossAxisSpacing: 15,
                                mainAxisSpacing: 15,
                              ),
                          itemCount: displayedBooks.length,
                          itemBuilder: (context, index) {
                            return _buildBookTile(
                              context,
                              ref,
                              displayedBooks[index],
                              isDark,
                            );
                          },
                        ),
                ),
              ),
      ),
    );
  }

  Widget _buildBookTile(
    BuildContext context,
    WidgetRef ref,
    BookMeta book,
    bool isDark,
  ) {
    final favorites = ref.watch(favoritesProvider);
    final isFavorited = favorites.contains(book.id);
    final bool isDownloaded = _downloadedBooks.contains(book.id);
    final bool isDownloading = _downloadingBooks.contains(book.id);
    final bool isPaused = _pausedBooks.contains(book.id);
    final manifest = _downloadManifests[book.id];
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
      child: Stack(
        children: [
          Container(
            decoration: BoxDecoration(
              color: isDark ? Colors.grey[850] : Colors.white,
              borderRadius: BorderRadius.circular(8),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(isDark ? 0.3 : 0.1),
                  blurRadius: 4,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: ClipRRect(
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(8),
                    ),
                    child: Image.asset(
                      book.coverImage,
                      fit: BoxFit.cover,
                      errorBuilder: (context, error, stackTrace) {
                        return Container(
                          color: const Color(0xFF06275C),
                          child: Center(
                            child: Padding(
                              padding: const EdgeInsets.all(8.0),
                              child: Text(
                                book.tags.isNotEmpty ? book.tags.first : "EGW",
                                style: const TextStyle(
                                  color: Colors.white70,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 24,
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(8.0),
                  child: Text(
                    book.title,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 12,
                      color: isDark ? Colors.white : const Color(0xFF06275C),
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (statusLabel != null)
            Positioned(
              top: 4,
              left: 4,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: statusLabel == "Paused"
                      ? Colors.orange.withOpacity(0.9)
                      : (statusLabel == "Downloading"
                            ? Colors.teal.withOpacity(0.9)
                            : Colors.blueGrey.withOpacity(0.9)),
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
          Positioned(
            top: 4,
            right: 32,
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
              child: Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: Colors.black.withOpacity(0.6),
                  shape: BoxShape.circle,
                ),
                child: isDownloading
                    ? Stack(
                        alignment: Alignment.center,
                        children: [
                          SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              value: progress > 0 ? progress : null,
                              strokeWidth: 2.2,
                              color: isPaused
                                  ? Colors.orangeAccent
                                  : Colors.greenAccent,
                            ),
                          ),
                          isPaused
                              ? const Icon(
                                  Icons.pause,
                                  size: 10,
                                  color: Colors.white,
                                )
                              : Text(
                                  "${(progress * 100).toInt()}",
                                  style: const TextStyle(
                                    fontSize: 7,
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
                        size: 16,
                        color: isDownloaded
                            ? Colors.greenAccent
                            : (isPartial ? Colors.orangeAccent : Colors.white),
                      ),
              ),
            ),
          ),
          Positioned(
            top: 4,
            right: 4,
            child: GestureDetector(
              onTap: () =>
                  ref.read(favoritesProvider.notifier).toggleFavorite(book.id),
              child: Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: Colors.black.withOpacity(0.6),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  isFavorited ? Icons.favorite : Icons.favorite_border,
                  size: 16,
                  color: isFavorited ? Colors.redAccent : Colors.white,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// --- SEARCH DELEGATE ---
class EGWSearchDelegate extends SearchDelegate {
  final List<BookMeta> books;
  final Set<String> offlineBookIds;
  final EgwApiService _apiService = EgwApiService();

  EGWSearchDelegate(this.books, {Set<String>? offlineBookIds})
    : offlineBookIds = offlineBookIds ?? const <String>{};

  @override
  List<Widget>? buildActions(BuildContext context) => [
    IconButton(icon: const Icon(Icons.clear), onPressed: () => query = ''),
  ];

  @override
  Widget? buildLeading(BuildContext context) => IconButton(
    icon: const Icon(Icons.arrow_back),
    onPressed: () => close(context, null),
  );

  @override
  Widget buildResults(BuildContext context) {
    if (query.isEmpty) {
      return const AppEmptyState(
        icon: Icons.manage_search_rounded,
        title: "Search EGW Library",
        subtitle: "Search by title, chapter title, or chapter keywords.",
        compact: true,
      );
    }

    return FutureBuilder<List<Map<String, dynamic>>>(
      future: _searchAllBooks(query),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const AppSkeletonLoader(
            layout: SkeletonLayout.list,
            itemCount: 8,
          );
        }

        if (!snapshot.hasData || snapshot.data!.isEmpty) {
          return const AppEmptyState(
            icon: Icons.search_off_rounded,
            title: "No Matches Found",
            subtitle: "Try another keyword or a shorter phrase.",
            compact: true,
          );
        }

        final results = snapshot.data!;

        return ListView.builder(
          itemCount: results.length,
          itemBuilder: (context, index) {
            final result = results[index];
            final BookMeta book = result['book'];
            final String chapterTitle = result['chapterTitle'];
            final String snippet = result['snippet'];
            final int matchCount = (result['matchCount'] as int?) ?? 1;
            final String matchedIn = (result['matchedIn'] ?? 'Keyword')
                .toString();

            final int chapterIdx = result['chapterIndex'];
            final int? chapterId = result['chapterId'] as int?;
            final int localIdx = result['localIndex'];

            return ListTile(
              leading: Image.asset(
                book.coverImage,
                width: 30,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => const Icon(Icons.book),
              ),
              title: Text(book.title),
              subtitle: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    chapterTitle,
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 12,
                    ),
                  ),
                  Text(
                    matchedIn,
                    style: const TextStyle(fontSize: 11, color: Colors.grey),
                  ),
                  Text(snippet, maxLines: 2, overflow: TextOverflow.ellipsis),
                ],
              ),
              trailing: AppMatchBadge(count: matchCount),
              isThreeLine: true,
              onTap: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (context) => EGWBookDetailScreen(
                      bookMeta: book,
                      initialChapterIndex: chapterIdx,
                      initialChapterId: chapterId,
                      initialIndex: localIdx,
                      searchQuery: query,
                    ),
                  ),
                );
              },
            );
          },
        );
      },
    );
  }

  @override
  Widget buildSuggestions(BuildContext context) {
    if (query.isEmpty) {
      return const AppEmptyState(
        icon: Icons.menu_book_outlined,
        title: "Search Books",
        subtitle:
            "Type a book title for quick open, or press enter for full keyword search.",
        compact: true,
      );
    }

    return FutureBuilder<bool>(
      future: _hasNetworkConnection(),
      builder: (context, snapshot) {
        final online = snapshot.data ?? true;
        final source = online
            ? books
            : books.where((book) => offlineBookIds.contains(book.id)).toList();
        final results = source.where((book) {
          return book.title.toLowerCase().contains(query.toLowerCase());
        }).toList();

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (results.isNotEmpty) ...[
              const Padding(
                padding: EdgeInsets.all(12.0),
                child: Text(
                  "Books found:",
                  style: TextStyle(color: Colors.grey),
                ),
              ),
              Expanded(
                child: ListView.builder(
                  itemCount: results.length,
                  itemBuilder: (context, index) {
                    final book = results[index];
                    return ListTile(
                      leading: Image.asset(
                        book.coverImage,
                        width: 30,
                        errorBuilder: (_, __, ___) => const Icon(Icons.book),
                      ),
                      title: Text(book.title),
                      onTap: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (context) =>
                                EGWBookDetailScreen(bookMeta: book),
                          ),
                        );
                      },
                    );
                  },
                ),
              ),
            ] else
              AppEmptyState(
                icon: Icons.find_in_page_outlined,
                title: "No Title Match",
                subtitle: online
                    ? "Press enter to search chapter keywords across books."
                    : "Offline search only includes downloaded EGW books.",
                compact: true,
              ),
          ],
        );
      },
    );
  }

  // --- HELPER: Full parsing logic restored ---
  Map<String, dynamic> _parseHtmlContent(String rawHtml) {
    String processed = rawHtml
        .replaceAll('<br>', '\n')
        .replaceAll('<br/>', '\n')
        .replaceAll(RegExp(r'\n\s*\n'), '\n\n');

    List<RangeStyle> boldRanges = [];
    StringBuffer cleanBuffer = StringBuffer();
    RegExp boldExp = RegExp(r'<b>(.*?)</b>', dotAll: true);

    String remaining = processed;
    while (remaining.isNotEmpty) {
      Match? match = boldExp.firstMatch(remaining);
      if (match != null) {
        cleanBuffer.write(remaining.substring(0, match.start));
        int start = cleanBuffer.length;
        cleanBuffer.write(match.group(1) ?? "");
        int end = cleanBuffer.length;
        boldRanges.add(RangeStyle(start: start, end: end, isBold: true));
        remaining = remaining.substring(match.end);
      } else {
        cleanBuffer.write(remaining);
        break;
      }
    }

    return {'text': cleanBuffer.toString(), 'boldRanges': boldRanges};
  }

  void _addResult(
    List<Map<String, dynamic>> list,
    String text,
    int localIndex,
    String chapterTitle,
    BookMeta book,
    String rawQuery,
    int chapterIndex,
    String matchedIn, {
    int? chapterId,
  }) {
    final int matchCount = _countMatches(text, rawQuery);
    if (matchCount <= 0) return;

    int matchIndex = _matchStart(text, rawQuery);
    int start = (matchIndex - 20).clamp(0, text.length);
    int end = (matchIndex + rawQuery.length + 50).clamp(0, text.length);
    String snippet =
        "...${text.substring(start, end).replaceAll('\n', ' ')}...";

    list.add({
      'book': book,
      'chapterTitle': chapterTitle,
      'snippet': snippet,
      'chapterIndex': chapterIndex,
      if (chapterId != null) 'chapterId': chapterId,
      'localIndex': localIndex,
      'matchCount': matchCount,
      'matchedIn': matchedIn,
    });
  }

  Future<List<Map<String, dynamic>>> _searchOnlineBooks(String rawQuery) async {
    final rawResults = await _apiService.searchLibrary(query: rawQuery);
    if (rawResults.isEmpty) return <Map<String, dynamic>>[];

    final searchResults = <Map<String, dynamic>>[];
    for (final raw in rawResults) {
      final book = _bookForOnlineSearchResult(raw);
      if (book == null) continue;

      final snippet = _stripSearchMarkup(
        (raw['snippet'] ?? raw['content'] ?? '').toString(),
      );
      if (snippet.trim().isEmpty) continue;

      final refcode = (raw['refcode_short'] ?? '').toString().trim();
      final pubName = (raw['pub_name'] ?? book.title).toString().trim();
      final chapterTitle = refcode.isNotEmpty ? refcode : pubName;
      final chapterId = _extractChapterIdFromSearchResult(raw);
      final matchedIn = refcode.isNotEmpty
          ? 'Online Search • $refcode'
          : 'Online Search';
      final matchCount = _countMatches(snippet, rawQuery);

      searchResults.add({
        'book': book,
        'chapterTitle': chapterTitle,
        'snippet': snippet,
        'chapterIndex': 0,
        if (chapterId != null) 'chapterId': chapterId,
        'localIndex': 0,
        'matchCount': matchCount <= 0 ? 1 : matchCount,
        'matchedIn': matchedIn,
      });
    }

    return searchResults;
  }

  BookMeta? _bookForOnlineSearchResult(Map<String, dynamic> raw) {
    final pubCode = (raw['pub_code'] ?? '').toString().toUpperCase().trim();
    final pubName = _normalizeSearchText((raw['pub_name'] ?? '').toString());
    final paraId = (raw['para_id'] ?? '').toString();
    final paraBookId = paraId.contains('.') ? paraId.split('.').first : '';

    for (final book in books) {
      if (paraBookId.isNotEmpty && book.id == paraBookId) return book;
      if (pubCode.isNotEmpty &&
          book.tags.any((tag) => tag.toUpperCase() == pubCode)) {
        return book;
      }
      if (pubName.isNotEmpty && _normalizeSearchText(book.title) == pubName) {
        return book;
      }
    }
    return null;
  }

  int? _extractChapterIdFromSearchResult(Map<String, dynamic> raw) {
    final paraId = (raw['para_id'] ?? '').toString();
    if (paraId.contains('.')) {
      return int.tryParse(paraId.split('.').last);
    }
    if (paraId.isNotEmpty) return int.tryParse(paraId);
    for (final key in const ['chapter_id', 'chapter', 'id', 'puborder']) {
      final value = raw[key];
      if (value == null) continue;
      final parsed = int.tryParse(value.toString());
      if (parsed != null && parsed > 0) return parsed;
    }
    return null;
  }

  String _stripSearchMarkup(String value) {
    return value
        .replaceAll(RegExp(r'</?mark>', caseSensitive: false), '')
        .replaceAll(RegExp(r'<[^>]*>'), '')
        .replaceAll('&nbsp;', ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  String _normalizeSearchText(String input) {
    return input
        .toLowerCase()
        .replaceAll('\u00A0', ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  int _matchStart(String text, String rawQuery) {
    final normalizedText = _normalizeSearchText(text);
    final normalizedQuery = _normalizeSearchText(rawQuery);
    if (normalizedQuery.isEmpty) return 0;

    // Flexible phrase matching for any number of words.
    final tokens = normalizedQuery
        .split(' ')
        .where((t) => t.isNotEmpty)
        .toList();
    if (tokens.isNotEmpty) {
      final pattern = tokens.map(RegExp.escape).join(r'\s+');
      final m = RegExp(
        pattern,
        caseSensitive: false,
      ).firstMatch(normalizedText);
      if (m != null) {
        return m.start.clamp(0, text.length);
      }
    }

    final idx = normalizedText.indexOf(normalizedQuery);
    return idx >= 0 ? idx.clamp(0, text.length) : 0;
  }

  int _countMatches(String text, String rawQuery) {
    final normalizedText = _normalizeSearchText(text);
    final normalizedQuery = _normalizeSearchText(rawQuery);
    if (normalizedText.isEmpty || normalizedQuery.isEmpty) return 0;

    final tokens = normalizedQuery
        .split(' ')
        .where((t) => t.isNotEmpty)
        .toList();
    if (tokens.isEmpty) return 0;
    final pattern = tokens.map(RegExp.escape).join(r'\s+');
    final matches = RegExp(
      pattern,
      caseSensitive: false,
    ).allMatches(normalizedText);
    return matches.length;
  }

  List<Map<String, dynamic>> _mergeResultsByChapter(
    List<Map<String, dynamic>> rawResults,
  ) {
    final Map<String, Map<String, dynamic>> merged =
        <String, Map<String, dynamic>>{};
    for (final item in rawResults) {
      final book = item['book'] as BookMeta;
      final key = "${book.id}|${item['chapterIndex']}|${item['chapterTitle']}";
      final existing = merged[key];
      if (existing == null) {
        merged[key] = Map<String, dynamic>.from(item);
        continue;
      }

      existing['matchCount'] =
          ((existing['matchCount'] as int?) ?? 0) +
          ((item['matchCount'] as int?) ?? 0);

      final int currentLocal = (existing['localIndex'] as int?) ?? 0;
      final int incomingLocal = (item['localIndex'] as int?) ?? currentLocal;
      if (incomingLocal < currentLocal) {
        existing['localIndex'] = incomingLocal;
        existing['snippet'] = item['snippet'];
      }

      final Set<String> tags = <String>{
        ...(existing['matchedIn']?.toString().split(' + ') ?? const []),
        ...(item['matchedIn']?.toString().split(' + ') ?? const []),
      }..removeWhere((t) => t.trim().isEmpty);
      existing['matchedIn'] = tags.join(' + ');
    }

    final results = merged.values.toList()
      ..sort((a, b) {
        final BookMeta bookA = a['book'] as BookMeta;
        final BookMeta bookB = b['book'] as BookMeta;
        final byBook = bookA.title.toLowerCase().compareTo(
          bookB.title.toLowerCase(),
        );
        if (byBook != 0) return byBook;
        final int chapterA = (a['chapterIndex'] as int?) ?? 0;
        final int chapterB = (b['chapterIndex'] as int?) ?? 0;
        return chapterA.compareTo(chapterB);
      });
    return results;
  }

  int _extractChapterIdFromTocItem(Map<String, dynamic> item, int fallback) {
    int chapterId = fallback;
    if (item['id'] != null) {
      chapterId = int.tryParse(item['id'].toString()) ?? chapterId;
    }
    if (chapterId == fallback && item['para_id'] != null) {
      final pId = item['para_id'].toString();
      if (pId.contains('.')) {
        chapterId = int.tryParse(pId.split('.').last) ?? chapterId;
      } else {
        chapterId = int.tryParse(pId) ?? chapterId;
      }
    }
    if (chapterId == fallback && item['chapter_id'] != null) {
      chapterId = int.tryParse(item['chapter_id'].toString()) ?? chapterId;
    }
    if (chapterId == fallback && item['chapter'] != null) {
      chapterId = int.tryParse(item['chapter'].toString()) ?? chapterId;
    }
    if (chapterId == fallback && item['puborder'] != null) {
      chapterId = int.tryParse(item['puborder'].toString()) ?? chapterId;
    }
    return chapterId;
  }

  List<Map<String, dynamic>> _flattenTocEntries(List<dynamic> source) {
    final List<Map<String, dynamic>> flat = <Map<String, dynamic>>[];
    final Set<String> seen = <String>{};

    void visit(dynamic node) {
      if (node is! Map) return;
      final item = Map<String, dynamic>.from(node);
      final title = (item['title'] ?? '').toString().trim();
      final hasAnyId =
          item['id'] != null ||
          item['para_id'] != null ||
          item['chapter_id'] != null;
      if (title.isNotEmpty || hasAnyId) {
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

  Future<List<Map<String, dynamic>>> _loadBookTocFromCacheOrApi(
    Box cacheBox,
    BookMeta book, {
    bool allowNetwork = true,
  }) async {
    final String tocKey = 'egw_toc_list_${book.id}';
    List<dynamic> toc = <dynamic>[];
    final dynamic cached = cacheBox.get(tocKey);
    if (cached is String) {
      final decoded = jsonDecode(cached);
      if (decoded is List) toc = decoded;
    } else if (cached is List) {
      toc = cached;
    }

    if (toc.isEmpty && allowNetwork) {
      try {
        toc = await _apiService
            .fetchTableOfContents(book.id)
            .timeout(const Duration(seconds: 15));
        if (toc.isNotEmpty) {
          await cacheBox.put(tocKey, jsonEncode(toc));
        }
      } catch (_) {
        // No TOC available for online fetch; continue with empty.
      }
    }
    return _flattenTocEntries(toc);
  }

  Future<bool> _hasNetworkConnection() async {
    final List<ConnectivityResult> results = await Connectivity()
        .checkConnectivity();
    return !results.contains(ConnectivityResult.none);
  }

  Future<bool> _hasOfflineDataForBook(String bookId) async {
    final Box cacheBox = await Hive.openBox('devotionals_cache');
    if (cacheBox.containsKey('egw_toc_list_$bookId')) return true;
    final chapterPrefix = 'egw_${bookId}_chap_';
    for (final dynamic key in cacheBox.keys) {
      if (key is! String) continue;
      if (key.startsWith(chapterPrefix)) return true;
    }
    return false;
  }

  // --- UPDATED SEARCH LOGIC ---
  Future<List<Map<String, dynamic>>> _searchAllBooks(String query) async {
    final String rawQuery = query.trim();
    final String normalizedQuery = _normalizeSearchText(rawQuery);
    if (normalizedQuery.isEmpty) return <Map<String, dynamic>>[];

    List<Map<String, dynamic>> searchResults = <Map<String, dynamic>>[];
    final bool online = await _hasNetworkConnection();
    final titleSource = online
        ? books
        : books.where((book) => offlineBookIds.contains(book.id)).toList();

    // 1. First, add Title Matches
    for (var book in titleSource) {
      if (_normalizeSearchText(book.title).contains(normalizedQuery)) {
        _addResult(
          searchResults,
          book.title,
          0,
          'Book Title Match',
          book,
          rawQuery,
          0,
          'Book Title',
        );
      }
    }

    if (online) {
      final onlineResults = await _searchOnlineBooks(rawQuery);
      searchResults.addAll(onlineResults);
      return _mergeResultsByChapter(searchResults);
    }

    final Box cacheBox = await Hive.openBox('devotionals_cache');
    final offlineBooks = books.where((book) {
      return book.filePath.isNotEmpty || offlineBookIds.contains(book.id);
    }).toList();

    // 2. Deep search is cache-only when offline.
    for (var book in offlineBooks) {
      try {
        final bool hasOfflineData =
            book.filePath.isNotEmpty ||
            offlineBookIds.contains(book.id) ||
            await _hasOfflineDataForBook(book.id);
        if (!hasOfflineData) {
          continue;
        }

        List<dynamic> chapters = <dynamic>[];
        if (book.filePath.isNotEmpty) {
          final String response = await rootBundle.loadString(book.filePath);
          final Map<String, dynamic> data = json.decode(response);
          chapters = (data['chapters'] as List?) ?? <dynamic>[];
        } else {
          chapters = await _loadBookTocFromCacheOrApi(
            cacheBox,
            book,
            allowNetwork: false,
          );
        }

        for (int i = 0; i < chapters.length; i++) {
          final chapter = chapters[i];
          if (chapter is! Map) continue;
          final chapterMap = Map<String, dynamic>.from(chapter);

          String title = (chapterMap['title'] ?? '').toString();
          if (title.isEmpty) {
            title = "Chapter ${i + 1}";
          }

          // If query matches chapter title, add quick result.
          if (_normalizeSearchText(title).contains(normalizedQuery)) {
            _addResult(
              searchResults,
              title,
              0,
              title,
              book,
              rawQuery,
              i,
              'TOC',
            );
          }

          String rawContent = '';
          if (book.filePath.isNotEmpty) {
            rawContent = (chapterMap['content'] ?? '').toString();
          } else {
            final int chapterId = _extractChapterIdFromTocItem(
              chapterMap,
              i + 1,
            );
            if (chapterId <= 0) continue;
            final String cacheKey = 'egw_${book.id}_chap_$chapterId';
            final dynamic cachedChapter = cacheBox.get(cacheKey);
            if (cachedChapter is Map) {
              rawContent = (cachedChapter['content'] ?? '').toString();
            }
            if (rawContent.trim().isEmpty) continue;
          }

          // Reset Local Index for every chapter (matches Detail Screen logic)
          int localItemIndex = 0;
          localItemIndex++; // Header is item 0

          var parsed = _parseHtmlContent(rawContent);
          String fullCleanText = parsed['text'];
          List<RangeStyle> fullBoldRanges = parsed['boldRanges'];

          List<String> hardParagraphs = fullCleanText.split('\n\n');
          int currentGlobalOffset = 0;

          for (String paragraph in hardParagraphs) {
            if (paragraph.trim().isEmpty) {
              currentGlobalOffset += paragraph.length + 2;
              continue;
            }

            int chunkStart = currentGlobalOffset;
            int chunkEnd = chunkStart + paragraph.length;

            List<int> splitPoints = [];
            for (var r in fullBoldRanges) {
              if (r.start > chunkStart && r.start < chunkEnd) {
                splitPoints.add(r.start - chunkStart);
              }
            }
            splitPoints.sort();

            List<String> boldSplitChunks = [];
            int previousSplit = 0;
            for (int point in splitPoints) {
              boldSplitChunks.add(
                paragraph.substring(previousSplit, point).trim(),
              );
              previousSplit = point;
            }
            boldSplitChunks.add(paragraph.substring(previousSplit).trim());

            for (String chunk in boldSplitChunks) {
              if (chunk.isEmpty) continue;

              RegExp sentenceSplit = RegExp(r'(?<=[.?!])\s+');
              List<String> sentences = chunk.split(sentenceSplit);

              if (sentences.length <= 8) {
                if (_normalizeSearchText(chunk).contains(normalizedQuery)) {
                  _addResult(
                    searchResults,
                    chunk,
                    localItemIndex,
                    title,
                    book,
                    rawQuery,
                    i,
                    'Keyword',
                  );
                }
                localItemIndex++;
              } else {
                StringBuffer buffer = StringBuffer();
                int sentenceCount = 0;
                for (String s in sentences) {
                  buffer.write(s.trim());
                  buffer.write(" ");
                  sentenceCount++;

                  if (sentenceCount >= 8 || buffer.length > 800) {
                    String subChunk = buffer.toString().trim();
                    if (_normalizeSearchText(
                      subChunk,
                    ).contains(normalizedQuery)) {
                      _addResult(
                        searchResults,
                        subChunk,
                        localItemIndex,
                        title,
                        book,
                        rawQuery,
                        i,
                        'Keyword',
                      );
                    }
                    localItemIndex++;
                    buffer.clear();
                    sentenceCount = 0;
                  }
                }
                if (buffer.isNotEmpty) {
                  String subChunk = buffer.toString().trim();
                  if (_normalizeSearchText(
                    subChunk,
                  ).contains(normalizedQuery)) {
                    _addResult(
                      searchResults,
                      subChunk,
                      localItemIndex,
                      title,
                      book,
                      rawQuery,
                      i,
                      'Keyword',
                    );
                  }
                  localItemIndex++;
                }
              }
            }
            currentGlobalOffset += paragraph.length + 2;
          }
        }
      } catch (e) {
        debugPrint("Error searching book ${book.title}: $e");
      }
    }
    return _mergeResultsByChapter(searchResults);
  }
}

// Minimal class support
class RangeStyle {
  final int start;
  final int end;
  final bool isBold;
  RangeStyle({required this.start, required this.end, this.isBold = false});
}
