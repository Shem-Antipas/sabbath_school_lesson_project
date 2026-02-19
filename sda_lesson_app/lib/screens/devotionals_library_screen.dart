import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:hive_flutter/hive_flutter.dart';
import '../services/egw_api_service.dart';
import 'devotional_daily_list_screen.dart';
import '../utils/global_devotional_search.dart';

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

class DevotionalsLibraryScreen extends StatefulWidget {
  const DevotionalsLibraryScreen({super.key});

  @override
  State<DevotionalsLibraryScreen> createState() =>
      _DevotionalsLibraryScreenState();
}

class _DevotionalsLibraryScreenState extends State<DevotionalsLibraryScreen> {
  final EgwApiService _apiService = EgwApiService();
  static const String _downloadManifestPrefix = 'download_manifest_';

  List<DevotionalBook> _books = [];
  bool _isLoading = true;

  Set<String> _downloadedBooks = {};
  Set<String> _downloadingBooks = {};
  Set<String> _pausedBooks = {};
  Set<String> _stopRequestedBooks = {};
  Map<String, double> _downloadProgress = {};
  Map<String, Map<String, dynamic>> _downloadManifests = {};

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
    int chapterId = 0;
    if (item['id'] != null) {
      chapterId = int.tryParse(item['id'].toString()) ?? 0;
    }
    if (chapterId == 0 && item['para_id'] != null) {
      final String pId = item['para_id'].toString();
      if (pId.contains('.')) {
        chapterId = int.tryParse(pId.split('.').last) ?? 0;
      } else {
        chapterId = int.tryParse(pId) ?? 0;
      }
    }
    if (chapterId == 0 && item['chapter_id'] != null) {
      chapterId = int.tryParse(item['chapter_id'].toString()) ?? 0;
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
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text("Internet Required"),
        content: Text(
          "You're offline and ${book.title} is not downloaded yet.\n\n"
          "Connect to the internet, then download this devotional for offline reading.",
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text("Close"),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text("Download Options"),
          ),
        ],
      ),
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
          backgroundColor: Colors.blueGrey,
        ),
      );
    }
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
                  code: data['code'] ?? '',
                  imagePath: data['imagePath'] ?? '',
                );
              })
              .where((book) => book.code.toUpperCase() != 'NL')
              .toList();

          if (mounted) {
            setState(() {
              _books = mappedBooks;
              _isLoading = false;
            });
          }
          return;
        } catch (e) {
          debugPrint("Cache decode failed, falling back to API: $e");
        }
      }

      final List<dynamic> booksData = await _apiService.fetchAllDevotionals();

      final mappedBooks = booksData
          .map((item) {
            String code = item['code'] ?? '';
            return DevotionalBook(
              id: item['book_id'].toString(),
              title: item['title'] ?? 'Unknown',
              code: code,
              imagePath: "assets/images/egw/$code.jpg",
            );
          })
          .where((book) => book.code.toUpperCase() != 'NL')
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
        return !_isNonContentTocItem(title);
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
                ? Colors.blueGrey
                : (isComplete ? Colors.green : Colors.orange),
          ),
        );
      }
    } catch (e) {
      debugPrint("Download Failed for ${book.title}: $e");
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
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
    final bgColor = isDark ? const Color(0xFF121212) : const Color(0xFFFBFBFD);
    final textColor = isDark ? Colors.white : Colors.black87;

    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        title: Text(
          "Devotionals",
          style: TextStyle(color: textColor, fontWeight: FontWeight.bold),
        ),
        backgroundColor: bgColor,
        elevation: 0,
        centerTitle: true,
        leading: IconButton(
          icon: Icon(Icons.arrow_back, color: textColor),
          onPressed: () => Navigator.pop(context),
        ),
        actions: [
          IconButton(
            icon: Icon(Icons.search, color: textColor),
            onPressed: () => showSearch(
              context: context,
              delegate: GlobalDevotionalSearchDelegate(_books),
            ),
          ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _books.isEmpty
          ? Center(
              child: TextButton(
                onPressed: _fetchDevotionals,
                child: const Text("Retry"),
              ),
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
                return _buildBookCard(context, _books[index], isDark);
              },
            ),
    );
  }

  Widget _buildBookCard(
    BuildContext context,
    DevotionalBook book,
    bool isDark,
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
              color: Colors.black.withOpacity(0.1),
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
                          backgroundColor: Colors.black.withOpacity(0.7),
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

  const MonthSelectionScreen({super.key, required this.book});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDark ? const Color(0xFF121212) : Colors.white;
    final textColor = isDark ? Colors.white : Colors.black87;

    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        title: Text(
          book.title,
          style: TextStyle(color: textColor, fontSize: 18),
        ),
        backgroundColor: bgColor,
        elevation: 0,
        centerTitle: true,
        iconTheme: IconThemeData(color: textColor),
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
