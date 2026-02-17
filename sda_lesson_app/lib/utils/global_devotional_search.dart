import 'package:flutter/material.dart';
import '../screens/devotionals_library_screen.dart'; // ✅ Import to access DevotionalBook model

class GlobalDevotionalSearchDelegate extends SearchDelegate {
  // ✅ Receive the list of books from the Library Screen
  final List<DevotionalBook> books;

  GlobalDevotionalSearchDelegate(this.books);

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
    
    // Filter books by Title
    final results = books.where((book) {
      return book.title.toLowerCase().contains(cleanQuery) || 
             book.code.toLowerCase().contains(cleanQuery);
    }).toList();

    return ListView.builder(
      itemCount: results.length,
      itemBuilder: (context, index) {
        final book = results[index];
        return ListTile(
          leading: ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: Image.asset(
              book.imagePath,
              width: 30,
              height: 45,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => const Icon(Icons.book),
            ),
          ),
          title: Text(book.title),
          subtitle: Text("Code: ${book.code}"),
          onTap: () {
            // ✅ Navigate to Month Selection (Same as Library)
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (context) => MonthSelectionScreen(book: book),
              ),
            );
          },
        );
      },
    );
  }
}