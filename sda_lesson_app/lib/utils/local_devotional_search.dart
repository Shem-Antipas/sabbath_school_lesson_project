import 'package:flutter/material.dart';
import '../providers/devotional_provider.dart'; // ✅ Import new provider model
import '../screens/devotional_reader_screen.dart';

class LocalDevotionalSearchDelegate extends SearchDelegate {
  // ✅ NOW ACCEPTS API DATA (DevotionalReading)
  final List<DevotionalReading> allReadings;
  final String bookId;
  final String bookTitle;
  final String coverImagePath;

  LocalDevotionalSearchDelegate({
    required this.allReadings,
    required this.bookId,
    required this.bookTitle,
    required this.coverImagePath,
  });

  @override
  ThemeData appBarTheme(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Theme.of(context).copyWith(
      appBarTheme: AppBarTheme(
        backgroundColor: isDark ? const Color(0xFF121212) : Colors.white,
        foregroundColor: isDark ? Colors.white : Colors.black87,
        elevation: 0,
      ),
      inputDecorationTheme: InputDecorationTheme(
        hintStyle: TextStyle(color: isDark ? Colors.grey : Colors.black54),
        border: InputBorder.none,
      ),
    );
  }

  @override
  List<Widget>? buildActions(BuildContext context) => [
        if (query.isNotEmpty)
          IconButton(icon: const Icon(Icons.clear), onPressed: () => query = ''),
      ];

  @override
  Widget? buildLeading(BuildContext context) => IconButton(
        icon: const Icon(Icons.arrow_back),
        onPressed: () => close(context, null),
      );

  @override
  Widget buildResults(BuildContext context) => _buildList(context);

  @override
  Widget buildSuggestions(BuildContext context) => _buildList(context);

  Widget _buildList(BuildContext context) {
    final cleanQuery = query.toLowerCase().trim();

    if (cleanQuery.isEmpty) {
      return const Center(child: Text("Search this book..."));
    }

    // ✅ Search Logic using new API Model properties
    final results = allReadings.where((reading) {
      return reading.title.toLowerCase().contains(cleanQuery) ||
             reading.verse.toLowerCase().contains(cleanQuery) ||
             // Note: 'content' is just an ID now until clicked, 
             // so we mainly search Titles & Verses here.
             reading.content.toLowerCase().contains(cleanQuery); 
    }).toList();

    if (results.isEmpty) {
      return const Center(child: Text("No matches found."));
    }

    return ListView.separated(
      itemCount: results.length,
      separatorBuilder: (c, i) => const Divider(),
      itemBuilder: (context, index) {
        final item = results[index];
        return ListTile(
          title: Text(
            "${_getMonthName(item.month)} ${item.day}: ${item.title}",
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          subtitle: Text(
            item.verse.isNotEmpty ? item.verse : "Daily Reading",
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          onTap: () {
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (context) => DevotionalReaderScreen(
                  bookId: bookId,
                  bookTitle: bookTitle,
                  coverImagePath: coverImagePath,
                  monthIndex: item.month,
                  monthName: _getMonthName(item.month),
                  initialDay: item.day,
                  searchQuery: query,
                ),
              ),
            );
          },
        );
      },
    );
  }

  String _getMonthName(int m) {
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];
    return (m >= 1 && m <= 12) ? months[m - 1] : "";
  }
}