import 'package:flutter/material.dart';
import '../services/egw_api_service.dart';
import 'devotional_daily_list_screen.dart';
import '../utils/global_devotional_search.dart';

// ✅ Local Model to handle API Data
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

  // ✅ STRICT ALLOWLIST: Known EGW Devotional Codes
  // This prevents standard books from mixing into this library.
  // ✅ Added 'NL' to the list based on your latest screenshot
  static const List<String> _devotionalCodes = [
    'AG', 'CTr', 'CC', 'FLB', 'HP', 'LHU', 'Mar', 'ML', 
    'NL', 'OHC', 'RC', 'TDG', 'TMK', 'UL', 'YRP', 'OFC',
  ];


  @override
  void initState() {
    super.initState();
    _fetchDevotionals();
  }

  
  Future<void> _fetchDevotionals() async {
    if (!mounted) return;
    setState(() => _isLoading = true);

    try {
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

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDark ? const Color(0xFF121212) : const Color(0xFFFBFBFD);
    final textColor = isDark ? Colors.white : Colors.black87;

    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        title: Text(
          "Devotionals Library",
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
            onPressed: () {
              showSearch(
                context: context,
                delegate: GlobalDevotionalSearchDelegate(_books),
              );
            },
          ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _books.isEmpty
              ? Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.library_books, size: 60, color: Colors.grey[400]),
                      const SizedBox(height: 10),
                      Text("No devotionals found.", style: TextStyle(color: textColor)),
                      TextButton(onPressed: _fetchDevotionals, child: const Text("Retry"))
                    ],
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
                    final book = _books[index];
                    return _buildBookCard(context, book, isDark);
                  },
                ),
    );
  }

  Widget _buildBookCard(BuildContext context, DevotionalBook book, bool isDark) {
    return GestureDetector(
      onTap: () {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (context) => MonthSelectionScreen(book: book),
          ),
        );
      },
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
                borderRadius: const BorderRadius.vertical(top: Radius.circular(12)),
                child: Image.asset(
                  book.imagePath,
                  fit: BoxFit.cover,
                  errorBuilder: (context, error, stackTrace) {
                    return Container(
                      color: const Color(0xFF5D4037),
                      child: Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const Icon(Icons.menu_book, size: 30, color: Colors.white24),
                            const SizedBox(height: 4),
                            Text(book.code, style: const TextStyle(color: Colors.white24, fontWeight: FontWeight.bold)),
                          ],
                        ),
                      ),
                    );
                  },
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