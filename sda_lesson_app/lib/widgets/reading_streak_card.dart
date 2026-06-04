import 'package:flutter/material.dart';

import '../models/book_meta.dart';
import '../models/mission_quarterly.dart';
import '../providers/app_refresh_providers.dart';
import '../screens/alive_in_jesus_reader_screen.dart';
import '../screens/bible_reader_screen.dart';
import '../screens/devotional_reader_screen.dart';
import '../screens/egw_book_detail_screen.dart';
import '../screens/mission_quarterly_reader_screen.dart';
import '../screens/reader_screen.dart';
import '../services/bible_api_service.dart';
import '../services/reading_streak_service.dart';

class ReadingStreakCard extends StatelessWidget {
  final EdgeInsetsGeometry padding;

  const ReadingStreakCard({super.key, this.padding = const EdgeInsets.all(18)});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<int>(
      stream: ReadingActivityBus.stream,
      builder: (context, _) {
        return FutureBuilder<ReadingStreakSnapshot>(
          future: ReadingStreakService.getSnapshot(),
          builder: (context, snapshot) {
            final data =
                snapshot.data ??
                const ReadingStreakSnapshot(
                  currentStreak: 0,
                  weekReadCount: 0,
                  totalReadDays: 0,
                  week: <ReadingStreakDay>[],
                );
            return _ReadingStreakPanel(snapshot: data, padding: padding);
          },
        );
      },
    );
  }
}

class _ReadingStreakPanel extends StatelessWidget {
  final ReadingStreakSnapshot snapshot;
  final EdgeInsetsGeometry padding;

  const _ReadingStreakPanel({required this.snapshot, required this.padding});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final currentStreak = snapshot.currentStreak;
    final streakLabel = currentStreak == 1 ? 'day streak' : 'day streak';
    final week = snapshot.week.isEmpty ? _emptyWeek() : snapshot.week;

    return DecoratedBox(
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: colorScheme.outlineVariant.withValues(
            alpha: isDark ? 0.42 : 0.72,
          ),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.22 : 0.05),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Padding(
        padding: padding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 50,
                  height: 50,
                  decoration: BoxDecoration(
                    color: colorScheme.primary,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    currentStreak.toString(),
                    style: theme.textTheme.titleLarge?.copyWith(
                      color: colorScheme.onPrimary,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Study Streak',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '$currentStreak $streakLabel',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurface.withValues(alpha: 0.64),
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
                _MetricPill(label: '${snapshot.weekReadCount}/7 this week'),
              ],
            ),
            const SizedBox(height: 18),
            Row(
              children: [
                for (final day in week) ...[
                  Expanded(
                    child: _StreakDayBubble(
                      day: day,
                      onTap: () => _showDayResources(context, day),
                    ),
                  ),
                  if (day != week.last) const SizedBox(width: 8),
                ],
              ],
            ),
            const SizedBox(height: 14),
            Text(
              snapshot.totalReadDays == 0
                  ? 'Open any reader today to start your streak.'
                  : '${snapshot.totalReadDays} total reading days recorded on this device.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurface.withValues(alpha: 0.58),
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<ReadingStreakDay> _emptyWeek() {
    final today = DateTime.now();
    final start = DateTime(
      today.year,
      today.month,
      today.day,
    ).subtract(Duration(days: (today.weekday + 1) % 7));
    return List<ReadingStreakDay>.generate(7, (index) {
      final date = start.add(Duration(days: index));
      return ReadingStreakDay(
        date: date,
        label: const ['Sat', 'Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri'][index],
        isRead: false,
        isToday: _sameDate(date, today),
      );
    });
  }

  void _showDayResources(BuildContext context, ReadingStreakDay day) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _StreakDayResourcesSheet(day: day),
    );
  }

  bool _sameDate(DateTime a, DateTime b) {
    return a.year == b.year && a.month == b.month && a.day == b.day;
  }
}

class _MetricPill extends StatelessWidget {
  final String label;

  const _MetricPill({required this.label});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: colorScheme.primary.withValues(alpha: 0.11),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: colorScheme.primary,
          fontSize: 11,
          fontWeight: FontWeight.w900,
        ),
      ),
    );
  }
}

class _StreakDayBubble extends StatelessWidget {
  final ReadingStreakDay day;
  final VoidCallback onTap;

  const _StreakDayBubble({required this.day, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final activeColor = day.isRead
        ? colorScheme.primary
        : colorScheme.surfaceContainerHighest.withValues(
            alpha: isDark ? 0.42 : 0.70,
          );
    final textColor = day.isRead
        ? colorScheme.onPrimary
        : colorScheme.onSurface.withValues(alpha: 0.56);

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Column(
        children: [
          AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            height: 34,
            decoration: BoxDecoration(
              color: activeColor,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: day.isToday
                    ? colorScheme.primary
                    : colorScheme.outlineVariant.withValues(alpha: 0.0),
                width: 1.4,
              ),
            ),
            alignment: Alignment.center,
            child: Text(
              day.isRead ? 'R' : '-',
              style: theme.textTheme.titleSmall?.copyWith(
                color: textColor,
                fontWeight: FontWeight.w900,
                height: 1,
              ),
            ),
          ),
          const SizedBox(height: 7),
          Text(
            day.label,
            style: theme.textTheme.labelSmall?.copyWith(
              color: day.isToday
                  ? colorScheme.primary
                  : colorScheme.onSurface.withValues(alpha: 0.58),
              fontWeight: day.isToday ? FontWeight.w900 : FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _StreakDayResourcesSheet extends StatelessWidget {
  final ReadingStreakDay day;

  const _StreakDayResourcesSheet({required this.day});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.76,
      ),
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 10, 18, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 42,
                  height: 4,
                  decoration: BoxDecoration(
                    color: colorScheme.outlineVariant,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
              const SizedBox(height: 18),
              Text(
                '${day.label} ${day.date.day}',
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Resources read on this day',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 16),
              Flexible(
                child: FutureBuilder<List<ReadingStreakEntry>>(
                  future: ReadingStreakService.entriesForDay(day.date),
                  builder: (context, snapshot) {
                    final entries = snapshot.data ?? const [];
                    if (snapshot.connectionState == ConnectionState.waiting) {
                      return const SizedBox(
                        height: 160,
                        child: Center(child: CircularProgressIndicator()),
                      );
                    }
                    if (entries.isEmpty) {
                      return SizedBox(
                        height: 180,
                        child: Center(
                          child: Text(
                            'No resources recorded for this day.',
                            textAlign: TextAlign.center,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      );
                    }

                    return ListView.separated(
                      shrinkWrap: true,
                      itemCount: entries.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 10),
                      itemBuilder: (context, index) {
                        return _StreakResourceTile(entry: entries[index]);
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StreakResourceTile extends StatelessWidget {
  final ReadingStreakEntry entry;

  const _StreakResourceTile({required this.entry});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return InkWell(
      onTap: () => _openEntry(context),
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.38),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: colorScheme.outlineVariant),
        ),
        child: Row(
          children: [
            _ResourceCover(entry: entry),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    entry.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  if (entry.subtitle.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(
                      entry.subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                  const SizedBox(height: 7),
                  Text(
                    _sourceLabel(entry.source),
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: colorScheme.primary,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Text(
              'Open',
              style: theme.textTheme.labelMedium?.copyWith(
                color: colorScheme.primary,
                fontWeight: FontWeight.w900,
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _openEntry(BuildContext context) {
    Navigator.pop(context);
    final payload = entry.payload;
    switch (entry.source) {
      case 'lesson':
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => ReaderScreen(
              lessonIndex: _string(payload, 'lessonIndex', entry.resourceId),
              lessonTitle: _string(payload, 'lessonTitle', entry.title),
            ),
          ),
        );
        return;
      case 'alive_in_jesus':
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => AliveInJesusReaderScreen(
              lessonId: _string(payload, 'lessonId', entry.resourceId),
              title: _string(payload, 'title', entry.title),
              pdfUrl: _nullableString(payload, 'pdfUrl'),
              initialPage: _int(payload, 'page') ?? 0,
            ),
          ),
        );
        return;
      case 'bible':
        final versionName = _string(payload, 'version', BibleVersion.nkjv.name);
        final version = BibleVersion.values.firstWhere(
          (value) => value.name == versionName,
          orElse: () => BibleVersion.nkjv,
        );
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => BibleReaderScreen(
              chapterId: _string(payload, 'chapterId', entry.resourceId),
              reference: _string(payload, 'reference', entry.title),
              targetVerse: _int(payload, 'targetVerse'),
              version: version,
            ),
          ),
        );
        return;
      case 'egw':
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => EGWBookDetailScreen(
              bookMeta: BookMeta(
                id: _string(payload, 'bookId', entry.resourceId),
                title: _string(payload, 'title', entry.title),
                author: _string(payload, 'author', 'Ellen G. White'),
                coverImage: _string(payload, 'coverImage', entry.coverImage),
                filePath: _string(payload, 'filePath', ''),
                tags: _stringList(payload['tags']),
              ),
              initialChapterIndex: _int(payload, 'chapterIndex') ?? 0,
              initialIndex: _int(payload, 'scrollIndex') ?? 0,
            ),
          ),
        );
        return;
      case 'devotional':
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => DevotionalReaderScreen(
              bookId: _string(payload, 'bookId', entry.resourceId),
              bookTitle: _string(payload, 'bookTitle', entry.title),
              coverImagePath: _string(
                payload,
                'coverImagePath',
                entry.coverImage,
              ),
              monthIndex: _int(payload, 'monthIndex') ?? 1,
              monthName: _string(payload, 'monthName', 'January'),
              initialDay: _int(payload, 'day') ?? 1,
            ),
          ),
        );
        return;
      case 'mission':
        final audienceName = _string(
          payload,
          'audience',
          MissionQuarterlyAudience.adultYouth.name,
        );
        final audience = MissionQuarterlyAudience.values.firstWhere(
          (value) => value.name == audienceName,
          orElse: () => MissionQuarterlyAudience.adultYouth,
        );
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => MissionQuarterlyReaderScreen(
              issue: MissionQuarterlyIssue(
                audience: audience,
                title: _string(payload, 'title', entry.title),
                year: _int(payload, 'year') ?? DateTime.now().year,
                quarter: _int(payload, 'quarter') ?? 1,
                humanDate: _string(payload, 'humanDate', entry.subtitle),
                pdfUrl: _string(payload, 'pdfUrl', entry.resourceId),
                sourceUrl: _string(payload, 'sourceUrl', ''),
                coverUrl: _string(payload, 'coverUrl', entry.coverImage),
              ),
              initialPage: _int(payload, 'page') ?? 0,
            ),
          ),
        );
        return;
    }
  }

  static String _sourceLabel(String source) {
    switch (source) {
      case 'lesson':
        return 'Lesson';
      case 'alive_in_jesus':
        return 'Alive in Jesus';
      case 'bible':
        return 'Bible';
      case 'egw':
        return 'EGW';
      case 'devotional':
        return 'Devotional';
      case 'mission':
        return 'Mission Quarterly';
      default:
        return 'Resource';
    }
  }

  static String _string(
    Map<String, dynamic> payload,
    String key,
    String fallback,
  ) {
    final value = payload[key]?.toString().trim();
    return value == null || value.isEmpty ? fallback : value;
  }

  static String? _nullableString(Map<String, dynamic> payload, String key) {
    final value = payload[key]?.toString().trim();
    return value == null || value.isEmpty ? null : value;
  }

  static int? _int(Map<String, dynamic> payload, String key) {
    final value = payload[key];
    if (value is int) return value;
    return int.tryParse(value?.toString() ?? '');
  }

  static List<String> _stringList(dynamic raw) {
    if (raw is List) return raw.map((value) => value.toString()).toList();
    return const <String>[];
  }
}

class _ResourceCover extends StatelessWidget {
  final ReadingStreakEntry entry;

  const _ResourceCover({required this.entry});

  @override
  Widget build(BuildContext context) {
    final cover = entry.coverImage.trim();
    final colorScheme = Theme.of(context).colorScheme;
    final child = cover.startsWith('http')
        ? Image.network(
            cover,
            width: 54,
            height: 70,
            fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => _FallbackCover(entry: entry),
          )
        : cover.isNotEmpty
        ? Image.asset(
            cover,
            width: 54,
            height: 70,
            fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => _FallbackCover(entry: entry),
          )
        : _FallbackCover(entry: entry);

    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: Container(
        width: 54,
        height: 70,
        color: colorScheme.primary.withValues(alpha: 0.10),
        child: child,
      ),
    );
  }
}

class _FallbackCover extends StatelessWidget {
  final ReadingStreakEntry entry;

  const _FallbackCover({required this.entry});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final initials = entry.title
        .split(RegExp(r'\s+'))
        .where((part) => part.isNotEmpty)
        .take(2)
        .map((part) => part[0].toUpperCase())
        .join();

    return Container(
      width: 54,
      height: 70,
      color: colorScheme.primary,
      alignment: Alignment.center,
      child: Text(
        initials.isEmpty ? 'A' : initials,
        style: TextStyle(
          color: colorScheme.onPrimary,
          fontWeight: FontWeight.w900,
        ),
      ),
    );
  }
}
