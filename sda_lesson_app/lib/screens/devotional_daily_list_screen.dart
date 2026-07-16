import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../providers/devotional_provider.dart';
import 'devotional_reader_screen.dart';
import '../utils/local_devotional_search.dart';
import '../widgets/app_ui.dart';
import '../widgets/skeleton_loader.dart';
import '../theme/app_colors.dart';

class DevotionalDailyListScreen extends ConsumerWidget {
  final String bookId;
  final String bookTitle;
  final String coverImagePath; // ✅ Required variable
  final int monthIndex;
  final String monthName;
  final String? searchQuery;

  const DevotionalDailyListScreen({
    super.key,
    required this.bookId,
    required this.bookTitle,
    required this.coverImagePath, // ✅ Required in constructor
    required this.monthIndex,
    required this.monthName,
    this.searchQuery,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final asyncData = ref.watch(devotionalContentProvider(bookId));
    final appColors = Theme.of(context).extension<AppColors>();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textColor = isDark ? Colors.white : Colors.black87;
    final bgColor = Theme.of(context).scaffoldBackgroundColor;

    return Scaffold(
      backgroundColor: bgColor,
      appBar: buildStandardAppBar(
        context: context,
        title: Text("$monthName - $bookTitle"),
        backgroundColor: appColors!.accent,
        foregroundColor: Colors.white,
        actions: [
          asyncData.when(
            data: (allReadings) => IconButton(
              icon: const Icon(Icons.search),
              tooltip: "Search In TOC",
              onPressed: () {
                final filtered = allReadings
                    .where(
                      (r) =>
                          r.month == monthIndex &&
                          r.content.toString().trim().isNotEmpty &&
                          r.content.toString().trim() != '0',
                    )
                    .toList();
                final monthByDay = <int, DevotionalReading>{};
                for (final reading in filtered) {
                  monthByDay[reading.day] = reading;
                }
                final monthReadings = monthByDay.values.toList()
                  ..sort((a, b) => a.day.compareTo(b.day));

                showSearch(
                  context: context,
                  delegate: LocalDevotionalSearchDelegate(
                    allReadings: monthReadings,
                    bookId: bookId,
                    bookTitle: bookTitle,
                    coverImagePath:
                        coverImagePath, // ✅ NOW VALID (See Step 2 below)
                  ),
                );
              },
            ),
            loading: () => const SizedBox(),
            error: (_, __) => const SizedBox(),
          ),
        ],
      ),
      body: asyncData.when(
        loading: () =>
            const AppSkeletonLoader(layout: SkeletonLayout.list, itemCount: 8),
        error: (err, _) => AppEmptyState(
          icon: Icons.cloud_off_rounded,
          title: "Could Not Load Readings",
          subtitle: "$err",
          ctaLabel: "Retry",
          onPressed: () => ref.invalidate(devotionalContentProvider(bookId)),
        ),
        data: (allReadings) {
          // 1. Filter for the selected month
          final filtered = allReadings
              .where(
                (r) =>
                    r.month == monthIndex &&
                    r.content.toString().trim().isNotEmpty &&
                    r.content.toString().trim() != '0',
              )
              .toList();

          // 2. De-duplicate by day (keep the latest parsed entry for that day).
          final monthByDay = <int, DevotionalReading>{};
          for (final reading in filtered) {
            monthByDay[reading.day] = reading;
          }
          final monthReadings = monthByDay.values.toList();

          // 3. Sort strictly by Day
          monthReadings.sort((a, b) => a.day.compareTo(b.day));

          if (monthReadings.isEmpty) {
            return AppEmptyState(
              icon: Icons.event_note_outlined,
              title: "No Readings Found",
              subtitle: "No devotional entries were found for $monthName.",
              compact: true,
            );
          }

          return ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: monthReadings.length,
            separatorBuilder: (c, i) => const Divider(),
            itemBuilder: (context, index) {
              final reading = monthReadings[index];
              return ListTile(
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 4,
                ),
                leading: CircleAvatar(
                  backgroundColor: isDark
                      ? Colors.tealAccent.withOpacity(0.2)
                      : Colors.teal.withOpacity(0.1),
                  foregroundColor: isDark ? Colors.tealAccent : Colors.teal,
                  radius: 20,
                  child: Text(
                    "${reading.day}",
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
                title: Text(
                  reading.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: textColor,
                    fontSize: 16,
                  ),
                ),
                subtitle: Text(
                  reading.verse.isNotEmpty ? reading.verse : "Daily Reading",
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: isDark ? Colors.grey[400] : Colors.grey[600],
                    fontSize: 13,
                  ),
                ),
                trailing: Icon(
                  Icons.chevron_right,
                  color: isDark ? Colors.grey : Colors.black54,
                ),
                onTap: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) => DevotionalReaderScreen(
                        bookId: bookId,
                        bookTitle: bookTitle,
                        coverImagePath: coverImagePath, // ✅ Passed correctly
                        monthIndex: monthIndex,
                        monthName: monthName,
                        initialDay: reading.day,
                        searchQuery: searchQuery,
                      ),
                    ),
                  );
                },
              );
            },
          );
        },
      ),
    );
  }
}
