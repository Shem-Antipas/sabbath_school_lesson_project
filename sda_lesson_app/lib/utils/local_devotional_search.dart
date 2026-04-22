import 'package:flutter/material.dart';
import '../providers/devotional_provider.dart'; // ✅ Import new provider model
import '../screens/devotional_reader_screen.dart';
import '../widgets/app_ui.dart';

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
        title: "Search This Book",
        subtitle: "Search by title, verse, or keywords in this month's TOC.",
        compact: true,
      );
    }

    final results = <Map<String, dynamic>>[];
    for (final reading in allReadings) {
      final titleHits = _countMatches(reading.title, cleanQuery);
      final verseHits = _countMatches(reading.verse, cleanQuery);
      final contentHits = _countMatches(reading.content, cleanQuery);
      final totalHits = titleHits + verseHits + contentHits;
      if (totalHits <= 0) continue;
      results.add({
        'reading': reading,
        'titleHits': titleHits,
        'verseHits': verseHits,
        'contentHits': contentHits,
        'totalHits': totalHits,
      });
    }

    results.sort((a, b) {
      final byScore = ((b['totalHits'] as int?) ?? 0).compareTo(
        (a['totalHits'] as int?) ?? 0,
      );
      if (byScore != 0) return byScore;
      final DevotionalReading left = a['reading'] as DevotionalReading;
      final DevotionalReading right = b['reading'] as DevotionalReading;
      if (left.month != right.month) return left.month.compareTo(right.month);
      return left.day.compareTo(right.day);
    });

    if (results.isEmpty) {
      return const AppEmptyState(
        icon: Icons.search_off_rounded,
        title: "No Matches Found",
        subtitle: "Try a different keyword or shorter phrase.",
        compact: true,
      );
    }

    return ListView.separated(
      itemCount: results.length,
      separatorBuilder: (c, i) => const Divider(),
      itemBuilder: (context, index) {
        final row = results[index];
        final item = row['reading'] as DevotionalReading;
        final int titleHits = (row['titleHits'] as int?) ?? 0;
        final int verseHits = (row['verseHits'] as int?) ?? 0;
        final int contentHits = (row['contentHits'] as int?) ?? 0;
        final int totalHits = (row['totalHits'] as int?) ?? 1;
        final String matchedIn = contentHits > 0
            ? "Chapter keywords"
            : verseHits > 0 && titleHits > 0
            ? "Title + Verse"
            : verseHits > 0
            ? "Verse"
            : "Title";
        return ListTile(
          title: Text(
            "${_getMonthName(item.month)} ${item.day}: ${item.title}",
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          subtitle: Text(
            item.verse.isNotEmpty
                ? "${item.verse} • $matchedIn"
                : "Daily Reading • $matchedIn",
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          trailing: AppMatchBadge(count: totalHits),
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
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return (m >= 1 && m <= 12) ? months[m - 1] : "";
  }
}
