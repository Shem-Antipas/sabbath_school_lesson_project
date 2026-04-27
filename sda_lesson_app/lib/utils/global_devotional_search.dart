import 'dart:convert';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';

import '../screens/devotionals_library_screen.dart';
import '../widgets/app_ui.dart';

class GlobalDevotionalSearchDelegate extends SearchDelegate {
  final List<DevotionalBook> books;
  final Set<String> downloadedBookIds;

  GlobalDevotionalSearchDelegate(this.books, {Set<String>? downloadedBookIds})
    : downloadedBookIds = downloadedBookIds ?? <String>{};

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
  Widget buildResults(BuildContext context) => _buildAsyncResults(context);

  @override
  Widget buildSuggestions(BuildContext context) => _buildAsyncResults(context);

  Widget _buildAsyncResults(BuildContext context) {
    final cleanQuery = query.trim();
    if (cleanQuery.isEmpty) {
      return const AppEmptyState(
        icon: Icons.manage_search_rounded,
        title: 'Search Devotionals',
        subtitle:
            'Search by title, short code, or keywords from downloaded devotional content.',
        compact: true,
      );
    }

    return FutureBuilder<List<_SearchRow>>(
      future: _searchBooks(cleanQuery),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }

        final rows = snapshot.data ?? const <_SearchRow>[];
        if (rows.isEmpty) {
          return const AppEmptyState(
            icon: Icons.search_off_rounded,
            title: 'No Matches',
            subtitle:
                'Try a shorter keyword, or download a devotional first for offline full-text search.',
            compact: true,
          );
        }

        return ListView.separated(
          itemCount: rows.length,
          separatorBuilder: (_, __) => const Divider(height: 1),
          itemBuilder: (context, index) {
            final row = rows[index];
            return ListTile(
              leading: ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: Image.asset(
                  row.book.imagePath,
                  width: 30,
                  height: 45,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => const Icon(Icons.book),
                ),
              ),
              title: Text(row.book.title),
              subtitle: Text(row.subtitle),
              trailing: AppMatchBadge(count: row.matchCount),
              onTap: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (context) => MonthSelectionScreen(book: row.book),
                  ),
                );
              },
            );
          },
        );
      },
    );
  }

  Future<List<_SearchRow>> _searchBooks(String rawQuery) async {
    final cleanQuery = rawQuery.toLowerCase().trim();
    if (cleanQuery.isEmpty) return const <_SearchRow>[];

    final bool online = await _hasNetworkConnection();
    final Box cacheBox = await Hive.openBox('devotionals_cache');
    final List<_SearchRow> rows = <_SearchRow>[];
    final Set<String> seen = <String>{};

    void addRow(
      DevotionalBook book, {
      required int matchCount,
      required String subtitle,
      required String reason,
    }) {
      final key = '${book.id}|$reason';
      if (seen.contains(key)) return;
      seen.add(key);
      rows.add(
        _SearchRow(
          book: book,
          matchCount: matchCount,
          subtitle: subtitle,
          priority: _priorityForReason(reason),
        ),
      );
    }

    for (final book in books) {
      final int titleMatches = _countMatches(book.title, cleanQuery);
      final int codeMatches = _countMatches(book.code, cleanQuery);
      if (titleMatches + codeMatches > 0) {
        final sourceLabel = codeMatches > 0 && titleMatches == 0
            ? 'Code match'
            : codeMatches > 0
            ? 'Title + code match'
            : 'Title match';
        addRow(
          book,
          matchCount: titleMatches + codeMatches,
          subtitle: 'Code: ${book.code} • $sourceLabel',
          reason: 'title',
        );
      }

      final bool hasLocalContent =
          downloadedBookIds.contains(book.id) ||
          _hasCachedContent(cacheBox, book);
      if (!hasLocalContent) {
        if (!online) {
          continue;
        }
        // Online mode still returns global title/code matches immediately.
        // Full-text content search stays local-first to keep results fast.
        continue;
      }

      final matches = await _searchDownloadedContent(
        cacheBox,
        book,
        cleanQuery,
      );
      if (matches <= 0) continue;
      addRow(
        book,
        matchCount: matches,
        subtitle:
            'Keyword match in downloaded content'
            '${online ? ' • available offline' : ' • offline result'}',
        reason: 'content',
      );
    }

    rows.sort((a, b) {
      final byPriority = a.priority.compareTo(b.priority);
      if (byPriority != 0) return byPriority;
      final byCount = b.matchCount.compareTo(a.matchCount);
      if (byCount != 0) return byCount;
      return a.book.title.toLowerCase().compareTo(b.book.title.toLowerCase());
    });
    return rows;
  }

  int _countMatches(String text, String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return 0;
    final normalized = text.toLowerCase();
    return RegExp(
      RegExp.escape(q),
      caseSensitive: false,
    ).allMatches(normalized).length;
  }

  int _priorityForReason(String reason) {
    switch (reason) {
      case 'title':
        return 0;
      case 'content':
        return 1;
      default:
        return 2;
    }
  }

  Future<bool> _hasNetworkConnection() async {
    final List<ConnectivityResult> results = await Connectivity()
        .checkConnectivity();
    return !results.contains(ConnectivityResult.none);
  }

  bool _hasCachedContent(Box cacheBox, DevotionalBook book) {
    if (cacheBox.containsKey('toc_list_${book.id}')) return true;
    final datePrefix = 'dev_${book.id}_m';
    final chapterPrefix = 'dev_${book.id}_chap_';
    for (final dynamic key in cacheBox.keys) {
      if (key is! String) continue;
      if (key.startsWith(datePrefix) || key.startsWith(chapterPrefix)) {
        return true;
      }
    }
    return false;
  }

  Future<int> _searchDownloadedContent(
    Box cacheBox,
    DevotionalBook book,
    String query,
  ) async {
    final Set<String> visitedKeys = <String>{};
    int matches = 0;

    for (final dynamic key in cacheBox.keys) {
      if (key is! String) continue;
      final bool isTargetKey =
          key.startsWith('dev_${book.id}_m') ||
          key.startsWith('dev_${book.id}_chap_');
      if (!isTargetKey || visitedKeys.contains(key)) continue;
      visitedKeys.add(key);

      final dynamic raw = cacheBox.get(key);
      String title = '';
      String content = '';
      if (raw is Map) {
        title = (raw['title'] ?? '').toString();
        content = (raw['content'] ?? '').toString();
      } else if (raw is String) {
        try {
          final decoded = jsonDecode(raw);
          if (decoded is Map) {
            title = (decoded['title'] ?? '').toString();
            content = (decoded['content'] ?? '').toString();
          } else {
            content = raw;
          }
        } catch (_) {
          content = raw;
        }
      }

      matches += _countMatches(title, query);
      matches += _countMatches(content, query);
    }

    return matches;
  }
}

class _SearchRow {
  final DevotionalBook book;
  final int matchCount;
  final String subtitle;
  final int priority;

  const _SearchRow({
    required this.book,
    required this.matchCount,
    required this.subtitle,
    required this.priority,
  });
}
