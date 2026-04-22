import 'package:flutter/material.dart';
import '../widgets/app_ui.dart';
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

  int _countMatches(String text, String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return 0;
    final normalized = text.toLowerCase();
    return RegExp(
      RegExp.escape(q),
      caseSensitive: false,
    ).allMatches(normalized).length;
  }

  Widget _buildList(BuildContext context) {
    final cleanQuery = query.toLowerCase().trim();
    if (cleanQuery.isEmpty) {
      return const AppEmptyState(
        icon: Icons.manage_search_rounded,
        title: "Search Devotionals",
        subtitle: "Type a title or short code to find a devotional book.",
        compact: true,
      );
    }

    // Confidence-first scoring so strongest title matches appear first.
    final scored = <Map<String, dynamic>>[];
    for (final book in books) {
      final titleMatches = _countMatches(book.title, cleanQuery);
      final codeMatches = _countMatches(book.code, cleanQuery);
      final total = titleMatches + codeMatches;
      if (total <= 0) continue;
      scored.add({
        'book': book,
        'total': total,
        'titleMatches': titleMatches,
        'codeMatches': codeMatches,
      });
    }

    scored.sort((a, b) {
      final int byScore = ((b['total'] as int?) ?? 0).compareTo(
        (a['total'] as int?) ?? 0,
      );
      if (byScore != 0) return byScore;
      final DevotionalBook left = a['book'] as DevotionalBook;
      final DevotionalBook right = b['book'] as DevotionalBook;
      return left.title.toLowerCase().compareTo(right.title.toLowerCase());
    });

    if (scored.isEmpty) {
      return const AppEmptyState(
        icon: Icons.search_off_rounded,
        title: "No Matches",
        subtitle: "No devotional title or code matched your search.",
        compact: true,
      );
    }

    return ListView.builder(
      itemCount: scored.length,
      itemBuilder: (context, index) {
        final row = scored[index];
        final book = row['book'] as DevotionalBook;
        final int total = (row['total'] as int?) ?? 1;
        final int titleMatches = (row['titleMatches'] as int?) ?? 0;
        final int codeMatches = (row['codeMatches'] as int?) ?? 0;
        final sourceLabel = codeMatches > 0 && titleMatches == 0
            ? "Code match"
            : codeMatches > 0
            ? "Title + Code match"
            : "Title match";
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
          subtitle: Text("Code: ${book.code} • $sourceLabel"),
          trailing: AppMatchBadge(count: total),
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
