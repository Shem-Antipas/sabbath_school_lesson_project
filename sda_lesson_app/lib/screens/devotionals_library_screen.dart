import 'dart:convert'; 
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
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
  State<DevotionalsLibraryScreen> createState() => _DevotionalsLibraryScreenState();
}

class _DevotionalsLibraryScreenState extends State<DevotionalsLibraryScreen> {
  final EgwApiService _apiService = EgwApiService();
  
  List<DevotionalBook> _books = [];
  bool _isLoading = true;

  Set<String> _downloadedBooks = {};
  Set<String> _downloadingBooks = {};
  Map<String, double> _downloadProgress = {};

  static const List<String> _devotionalCodes = [
    'AG', 'CTr', 'CC', 'FLB', 'HP', 'LHU', 'Mar', 'ML', 
    'NL', 'OHC', 'RC', 'TDG', 'TMK', 'UL', 'YRP', 'OFC',
  ];

  @override
  void initState() {
    super.initState();
    _loadDownloadedStatus();
    _fetchDevotionals();
  }

  Future<void> _loadDownloadedStatus() async {
    final prefs = await SharedPreferences.getInstance();
    final List<String> saved = prefs.getStringList('downloaded_devotionals') ?? [];
    if (mounted) {
      setState(() {
        _downloadedBooks = saved.toSet();
      });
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

          final mappedBooks = decoded.map((item) {
            final Map<String, dynamic> data = Map<String, dynamic>.from(item);
            return DevotionalBook(
              id: data['id'].toString(),
              title: data['title'] ?? 'Unknown',
              code: data['code'] ?? '',
              imagePath: data['imagePath'] ?? '',
            );
          }).toList();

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

      final mappedBooks = booksData.map((item) {
        String code = item['code'] ?? '';
        return DevotionalBook(
          id: item['book_id'].toString(),
          title: item['title'] ?? 'Unknown',
          code: code,
          imagePath: "assets/images/egw/$code.jpg",
        );
      }).toList();

      final List<Map<String, String>> dataToCache = mappedBooks.map((b) => {
        'id': b.id,
        'title': b.title,
        'code': b.code,
        'imagePath': b.imagePath,
      }).toList();
      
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
    if (_downloadingBooks.contains(book.id) || _downloadedBooks.contains(book.id)) return;

    setState(() {
      _downloadingBooks.add(book.id);
      _downloadProgress[book.id] = 0.0;
    });

    try {
      final List<dynamic> toc = await _apiService.fetchTableOfContents(book.id);
      final Box cacheBox = await Hive.openBox('devotionals_cache');
      
      // Save TOC for offline list screen
      await cacheBox.put('toc_list_${book.id}', jsonEncode(toc));

      int totalChapters = toc.length;
      int downloaded = 0;
      
      final daysInMonth = [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31];
      final monthNames = [
        "January", "February", "March", "April", "May", "June",
        "July", "August", "September", "October", "November", "December"
      ];
      int currentMonthIndex = 0; 
      int currentDay = 1;

      for (var item in toc) {
        String title = (item['title'] ?? "").toString().trim();
        String lowerTitle = title.toLowerCase();

        // 1. SKIP NON-CONTENT ITEMS
        if (monthNames.contains(title) || 
            lowerTitle.contains("preface") || 
            lowerTitle.contains("foreword") ||
            lowerTitle.contains("introduction") ||
            lowerTitle == "contents") {
          downloaded++;
          continue; 
        }

        // 2. SMART SYNC CALENDAR
        for (int m = 0; m < monthNames.length; m++) {
          String mName = monthNames[m];
          RegExp dateRegex = RegExp("$mName\\s+(\\d{1,2})\\b", caseSensitive: false);
          final match = dateRegex.firstMatch(title);
          if (match != null) {
            currentMonthIndex = m;
            currentDay = int.parse(match.group(1)!);
            break;
          }
        }

        // 3. EXACT ID EXTRACTION
        int chapterId = 0;
        if (item['id'] != null) {
          chapterId = int.tryParse(item['id'].toString()) ?? 0;
        } 
        if (chapterId == 0 && item['para_id'] != null) {
           String pId = item['para_id'].toString();
           if (pId.contains('.')) {
             chapterId = int.tryParse(pId.split('.')[1]) ?? 0;
           } else {
             chapterId = int.tryParse(pId) ?? 0;
           }
        }
        if (chapterId == 0 && item['chapter_id'] != null) {
           chapterId = int.tryParse(item['chapter_id'].toString()) ?? 0;
        }

        if (chapterId == 0) {
          downloaded++;
          continue; // Skip if we truly have no ID to fetch
        }

        // 4. FETCH AND SAVE
        String rawHtml = await _apiService.fetchChapterContent(book.id, chapterId);

        final Map<String, dynamic> dataToSave = {
          'title': title,
          'content': rawHtml,
        };
        
        // 🚀 Save under EXACT keys the reader will use
        final String keyChap = "dev_${book.id}_chap_$chapterId";
        final String keyDate = "dev_${book.id}_m${currentMonthIndex + 1}_d$currentDay";
        
        await cacheBox.put(keyChap, dataToSave);
        await cacheBox.put(keyDate, dataToSave);

        // Advance Calendar
        currentDay++;
        if (currentDay > daysInMonth[currentMonthIndex]) {
          currentDay = 1;
          currentMonthIndex++;
          if (currentMonthIndex > 11) currentMonthIndex = 0;
        }

        downloaded++;
        if (mounted) {
          setState(() {
            _downloadProgress[book.id] = downloaded / totalChapters;
          });
        }
      }

      final prefs = await SharedPreferences.getInstance();
      _downloadedBooks.add(book.id);
      await prefs.setStringList('downloaded_devotionals', _downloadedBooks.toList());

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text("${book.title} downloaded for offline reading!"), backgroundColor: Colors.green),
        );
      }
    } catch (e) {
      debugPrint("Download Failed for ${book.title}: $e");
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text("Download interrupted. Check your connection."), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _downloadingBooks.remove(book.id);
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
        title: Text("Devotionals", style: TextStyle(color: textColor, fontWeight: FontWeight.bold)),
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
            onPressed: () => showSearch(context: context, delegate: GlobalDevotionalSearchDelegate(_books)),
          ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _books.isEmpty
              ? Center(child: TextButton(onPressed: _fetchDevotionals, child: const Text("Retry")))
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

  Widget _buildBookCard(BuildContext context, DevotionalBook book, bool isDark) {
    final bool isDownloaded = _downloadedBooks.contains(book.id);
    final bool isDownloading = _downloadingBooks.contains(book.id);
    final double progress = _downloadProgress[book.id] ?? 0.0;

    return GestureDetector(
      onTap: () {
        Navigator.push(context, MaterialPageRoute(builder: (context) => MonthSelectionScreen(book: book)));
      },
      child: Container(
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF1E1E1E) : Colors.white,
          borderRadius: BorderRadius.circular(12),
          boxShadow: [
            BoxShadow(color: Colors.black.withOpacity(0.1), blurRadius: 8, offset: const Offset(0, 4)),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: ClipRRect(
                borderRadius: const BorderRadius.vertical(top: Radius.circular(12)),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Image.asset(
                      book.imagePath,
                      fit: BoxFit.cover,
                      errorBuilder: (context, error, stackTrace) => Container(
                        color: const Color(0xFF5D4037),
                        child: Center(child: Text(book.code, style: const TextStyle(color: Colors.white24, fontWeight: FontWeight.bold))),
                      ),
                    ),
                    
                    Positioned(
                      top: 8,
                      right: 8,
                      child: GestureDetector(
                        onTap: () {
                           if (!isDownloaded && !isDownloading) _downloadBookContent(book);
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
                                      color: Colors.greenAccent, 
                                      strokeWidth: 3
                                    ),
                                    Text(
                                      "${(progress * 100).toInt()}", 
                                      style: const TextStyle(fontSize: 10, color: Colors.white, fontWeight: FontWeight.bold)
                                    ),
                                  ],
                                )
                              : Icon(
                                  isDownloaded ? Icons.check_circle : Icons.cloud_download,
                                  color: isDownloaded ? Colors.greenAccent : Colors.white,
                                  size: 20,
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
    'January', 'February', 'March', 'April', 'May', 'June',
    'July', 'August', 'September', 'October', 'November', 'December',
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
        title: Text(book.title, style: TextStyle(color: textColor, fontSize: 18)),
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
            title: Text(months[index], style: TextStyle(fontSize: 16, color: textColor)),
            trailing: const Icon(Icons.arrow_forward_ios, size: 14, color: Colors.grey),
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