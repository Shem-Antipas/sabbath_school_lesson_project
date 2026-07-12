import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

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
import '../theme/app_theme.dart';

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
                    color: AppTokens.accentGoldFor(Theme.of(context).brightness),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    currentStreak.toString(),
                    style: theme.textTheme.titleLarge?.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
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
                          fontWeight: FontWeight.w700,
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
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                icon: const Icon(Icons.bar_chart_rounded),
                label: const Text('View analytics'),
                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => const ReadingStreakInsightsScreen(),
                    ),
                  );
                },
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
    ).subtract(Duration(days: today.weekday % 7));
    return List<ReadingStreakDay>.generate(7, (index) {
      final date = start.add(Duration(days: index));
      return ReadingStreakDay(
        date: date,
        label: DateFormat('E').format(date),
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

class ReadingStreakInsightsScreen extends StatefulWidget {
  const ReadingStreakInsightsScreen({super.key});

  @override
  State<ReadingStreakInsightsScreen> createState() =>
      _ReadingStreakInsightsScreenState();
}

class _ReadingStreakInsightsScreenState
    extends State<ReadingStreakInsightsScreen> {
  static final DateFormat _shortDateFormat = DateFormat('MMM d');
  static final DateFormat _fullDateFormat = DateFormat('EEE, MMM d, yyyy');
  static final DateFormat _dayKeyFormat = DateFormat('yyyy-MM-dd');
  DateTime? _selectedWeekStart;
  DateTime? _selectedDate;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Study Streak')),
      body: StreamBuilder<int>(
        stream: ReadingActivityBus.stream,
        builder: (context, _) {
          return FutureBuilder<_StreakInsightsData>(
            future: _loadData(),
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting &&
                  !snapshot.hasData) {
                return const Center(child: CircularProgressIndicator());
              }

              final data = snapshot.data;
              if (data == null) {
                return const Center(
                  child: Text('Study streak data is not available yet.'),
                );
              }

              return _StreakInsightsBody(
                data: data,
                selectedWeekStart: data.selectedWeek.start,
                selectedDate: _selectedDate,
                onWeekChanged: (weekStart) {
                  setState(() {
                    _selectedWeekStart = weekStart;
                    _selectedDate = null;
                  });
                },
                onPickDate: () => _pickDate(data),
                onClearDate: () => setState(() => _selectedDate = null),
                dateLabel: _dateLabel,
                specificDateLabel: _specificDateLabel,
                specificDateResourceLabel: _specificDateResourceLabel,
                isSpecificDateMode: _selectedDate != null,
                visibleEntryCount: _resourceEntryCount(data.visibleEntries),
                resourceHeading: _selectedDate == null
                    ? 'Resources read'
                    : 'Resources read on ${_shortDateFormat.format(_selectedDate!)}',
                emptyResourceText: _selectedDate == null
                    ? 'No resources were recorded for this week.'
                    : 'No resources were recorded for this date.',
                selectedDateResourceCount: _selectedDate == null
                    ? null
                    : _resourceEntryCount(data.visibleEntries),
                selectedDateRead: _selectedDate == null
                    ? null
                    : data.visibleEntries.isNotEmpty ||
                          data.selectedWeek.days.any(
                            (day) =>
                                _sameDate(day.date, _selectedDate!) &&
                                day.isRead,
                          ),
                weekLabel: _weekLabel,
                dayKey: _dayKey,
              );
            },
          );
        },
      ),
    );
  }

  Future<_StreakInsightsData> _loadData() async {
    final results = await Future.wait([
      ReadingStreakService.getSnapshot(),
      ReadingStreakService.weekSummaries(weeks: 54),
    ]);
    final snapshot = results[0] as ReadingStreakSnapshot;
    final weeks = results[1] as List<ReadingStreakWeekSummary>;
    final selected = _resolveSelectedWeek(weeks);
    final weekEntries = await ReadingStreakService.entriesForWeek(
      selected.start,
    );
    final selectedDate = _selectedDate;
    final visibleEntries = selectedDate == null
        ? weekEntries
        : await ReadingStreakService.entriesForDay(selectedDate);
    return _StreakInsightsData(
      snapshot: snapshot,
      weeks: weeks,
      selectedWeek: selected,
      weekEntries: weekEntries,
      visibleEntries: visibleEntries,
    );
  }

  ReadingStreakWeekSummary _resolveSelectedWeek(
    List<ReadingStreakWeekSummary> weeks,
  ) {
    if (weeks.isEmpty) {
      final start = ReadingStreakService.weekStartFor(DateTime.now());
      return ReadingStreakWeekSummary(
        start: start,
        end: start.add(const Duration(days: 6)),
        readDays: 0,
        resourceCount: 0,
        days: List<ReadingStreakDay>.generate(7, (index) {
          final date = start.add(Duration(days: index));
          return ReadingStreakDay(
            date: date,
            label: DateFormat('E').format(date),
            isRead: false,
            isToday: _sameDate(date, DateTime.now()),
          );
        }),
      );
    }

    final selected = _selectedWeekStart;
    if (selected == null) return weeks.first;
    return weeks.firstWhere(
      (week) => _sameDate(week.start, selected),
      orElse: () => weeks.first,
    );
  }

  Future<void> _pickDate(_StreakInsightsData data) async {
    final now = DateTime.now();
    final initialDate = _selectedDate ?? data.selectedWeek.start;
    final picked = await showDatePicker(
      context: context,
      initialDate: initialDate.isAfter(now) ? now : initialDate,
      firstDate: now.subtract(const Duration(days: 370)),
      lastDate: now,
    );
    if (picked == null) return;
    setState(() {
      _selectedDate = DateTime(picked.year, picked.month, picked.day);
      _selectedWeekStart = ReadingStreakService.weekStartFor(picked);
    });
  }

  String _weekLabel(ReadingStreakWeekSummary week) {
    return '${_shortDateFormat.format(week.start)} - ${_shortDateFormat.format(week.end)}';
  }

  String _dateLabel(DateTime? date) {
    if (date == null) return 'Filter by date';
    return _fullDateFormat.format(date);
  }

  String _specificDateLabel(DateTime date) {
    return _shortDateFormat.format(date);
  }

  String _specificDateResourceLabel(int count) {
    return count == 1 ? '1 resource opened' : '$count resources opened';
  }

  int _resourceEntryCount(List<ReadingStreakEntry> entries) {
    return entries.where((entry) => entry.source != 'study_session').length;
  }

  String _dayKey(DateTime date) {
    return _dayKeyFormat.format(DateTime(date.year, date.month, date.day));
  }

  bool _sameDate(DateTime a, DateTime b) {
    return a.year == b.year && a.month == b.month && a.day == b.day;
  }
}

class _StreakInsightsData {
  final ReadingStreakSnapshot snapshot;
  final List<ReadingStreakWeekSummary> weeks;
  final ReadingStreakWeekSummary selectedWeek;
  final List<ReadingStreakEntry> weekEntries;
  final List<ReadingStreakEntry> visibleEntries;

  const _StreakInsightsData({
    required this.snapshot,
    required this.weeks,
    required this.selectedWeek,
    required this.weekEntries,
    required this.visibleEntries,
  });
}

class _StreakInsightsBody extends StatelessWidget {
  final _StreakInsightsData data;
  final DateTime selectedWeekStart;
  final DateTime? selectedDate;
  final ValueChanged<DateTime> onWeekChanged;
  final VoidCallback onPickDate;
  final VoidCallback onClearDate;
  final String Function(ReadingStreakWeekSummary week) weekLabel;
  final String Function(DateTime? date) dateLabel;
  final String Function(DateTime date) specificDateLabel;
  final String Function(int count) specificDateResourceLabel;
  final String Function(DateTime date) dayKey;
  final bool isSpecificDateMode;
  final int visibleEntryCount;
  final String resourceHeading;
  final String emptyResourceText;
  final int? selectedDateResourceCount;
  final bool? selectedDateRead;

  const _StreakInsightsBody({
    required this.data,
    required this.selectedWeekStart,
    required this.selectedDate,
    required this.onWeekChanged,
    required this.onPickDate,
    required this.onClearDate,
    required this.weekLabel,
    required this.dateLabel,
    required this.specificDateLabel,
    required this.specificDateResourceLabel,
    required this.dayKey,
    required this.isSpecificDateMode,
    required this.visibleEntryCount,
    required this.resourceHeading,
    required this.emptyResourceText,
    required this.selectedDateResourceCount,
    required this.selectedDateRead,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 28),
      children: [
        _StreakSummaryHeader(snapshot: data.snapshot),
        const SizedBox(height: 18),
        if (!isSpecificDateMode) ...[
          _WeekFilter(
            weeks: data.weeks,
            selectedWeekStart: selectedWeekStart,
            onWeekChanged: onWeekChanged,
            weekLabel: weekLabel,
          ),
          const SizedBox(height: 12),
        ],
        _DateFilterButton(
          label: dateLabel(selectedDate),
          isActive: selectedDate != null,
          onPickDate: onPickDate,
          onClearDate: onClearDate,
        ),
        const SizedBox(height: 18),
        if (selectedDate == null)
          _WeeklyStreakGraph(
            week: data.selectedWeek,
            entries: data.weekEntries,
            dayKey: dayKey,
          )
        else
          _DateStreakSummaryCard(
            date: selectedDate!,
            isRead: selectedDateRead ?? false,
            resourceCount: selectedDateResourceCount ?? 0,
            dateLabel: specificDateLabel,
            resourceLabel: specificDateResourceLabel,
          ),
        const SizedBox(height: 22),
        Text(
          resourceHeading,
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        if (isSpecificDateMode) ...[
          const SizedBox(height: 4),
          Text(
            specificDateResourceLabel(visibleEntryCount),
            style: theme.textTheme.bodySmall?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
        ],
        const SizedBox(height: 10),
        if (data.visibleEntries.isEmpty)
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: colorScheme.surfaceContainerHighest.withValues(
                alpha: 0.36,
              ),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: colorScheme.outlineVariant),
            ),
            child: Text(
              emptyResourceText,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          )
        else
          ...data.visibleEntries.map(
            (entry) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _StreakResourceTile(
                entry: entry,
                closeCurrentRouteOnOpen: false,
              ),
            ),
          ),
      ],
    );
  }
}

class _StreakSummaryHeader extends StatelessWidget {
  final ReadingStreakSnapshot snapshot;

  const _StreakSummaryHeader({required this.snapshot});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: _SummaryStat(
            label: 'Current streak',
            value: snapshot.currentStreak.toString(),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _SummaryStat(
            label: 'This week',
            value: '${snapshot.weekReadCount}/7',
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _SummaryStat(
            label: 'Read days',
            value: snapshot.totalReadDays.toString(),
          ),
        ),
      ],
    );
  }
}

class _SummaryStat extends StatelessWidget {
  final String label;
  final String value;

  const _SummaryStat({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colorScheme.primary.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colorScheme.primary.withValues(alpha: 0.16)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            style: theme.textTheme.headlineSmall?.copyWith(
              color: colorScheme.primary,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            label,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.labelSmall?.copyWith(
              color: colorScheme.onSurface.withValues(alpha: 0.68),
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}

class _WeekFilter extends StatelessWidget {
  final List<ReadingStreakWeekSummary> weeks;
  final DateTime selectedWeekStart;
  final ValueChanged<DateTime> onWeekChanged;
  final String Function(ReadingStreakWeekSummary week) weekLabel;

  const _WeekFilter({
    required this.weeks,
    required this.selectedWeekStart,
    required this.onWeekChanged,
    required this.weekLabel,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final selectedValue = selectedWeekStart.toIso8601String();

    return DropdownButtonFormField<String>(
      key: ValueKey(selectedValue),
      initialValue: selectedValue,
      decoration: InputDecoration(
        labelText: 'Week',
        prefixIcon: Icon(
          Icons.calendar_month_rounded,
          color: colorScheme.primary,
        ),
        filled: true,
        fillColor: colorScheme.surfaceContainerHighest.withValues(alpha: 0.30),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: colorScheme.outlineVariant),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: colorScheme.outlineVariant),
        ),
      ),
      style: theme.textTheme.bodyMedium?.copyWith(
        color: colorScheme.onSurface,
        fontWeight: FontWeight.w800,
      ),
      items: weeks
          .map(
            (week) => DropdownMenuItem<String>(
              value: week.start.toIso8601String(),
              child: Text(weekLabel(week), overflow: TextOverflow.ellipsis),
            ),
          )
          .toList(),
      onChanged: (value) {
        final parsed = DateTime.tryParse(value ?? '');
        if (parsed != null) onWeekChanged(parsed);
      },
    );
  }
}

class _DateFilterButton extends StatelessWidget {
  final String label;
  final bool isActive;
  final VoidCallback onPickDate;
  final VoidCallback onClearDate;

  const _DateFilterButton({
    required this.label,
    required this.isActive,
    required this.onPickDate,
    required this.onClearDate,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Row(
      children: [
        Expanded(
          child: OutlinedButton.icon(
            icon: const Icon(Icons.today_rounded),
            label: Text(label, overflow: TextOverflow.ellipsis),
            style: OutlinedButton.styleFrom(
              alignment: Alignment.centerLeft,
              foregroundColor: isActive
                  ? colorScheme.primary
                  : colorScheme.onSurface,
              side: BorderSide(
                color: isActive ? colorScheme.primary : colorScheme.outline,
              ),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
              textStyle: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w800,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
            onPressed: onPickDate,
          ),
        ),
        if (isActive) ...[
          const SizedBox(width: 8),
          IconButton.outlined(
            tooltip: 'Clear date filter',
            icon: const Icon(Icons.close_rounded),
            onPressed: onClearDate,
          ),
        ],
      ],
    );
  }
}

class _WeeklyStreakGraph extends StatelessWidget {
  final ReadingStreakWeekSummary week;
  final List<ReadingStreakEntry> entries;
  final String Function(DateTime date) dayKey;

  const _WeeklyStreakGraph({
    required this.week,
    required this.entries,
    required this.dayKey,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final counts = <String, int>{};
    for (final entry in entries) {
      counts[entry.dateKey] = (counts[entry.dateKey] ?? 0) + 1;
    }
    var maxCount = 1;
    for (final count in counts.values) {
      if (count > maxCount) maxCount = count;
    }

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${week.readDays}/7 days studied',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '${week.resourceCount} resources opened this week',
            style: theme.textTheme.bodySmall?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 20),
          SizedBox(
            height: 142,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (final day in week.days) ...[
                  Expanded(
                    child: _WeekDayBar(
                      day: day,
                      count: counts[dayKey(day.date)] ?? 0,
                      maxCount: maxCount,
                    ),
                  ),
                  if (day != week.days.last) const SizedBox(width: 8),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DateStreakSummaryCard extends StatelessWidget {
  final DateTime date;
  final bool isRead;
  final int resourceCount;
  final String Function(DateTime date) dateLabel;
  final String Function(int count) resourceLabel;

  const _DateStreakSummaryCard({
    required this.date,
    required this.isRead,
    required this.resourceCount,
    required this.dateLabel,
    required this.resourceLabel,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: colorScheme.outlineVariant),
      ),
      child: Row(
        children: [
          Container(
            width: 58,
            height: 58,
            decoration: BoxDecoration(
              color: isRead
                  ? colorScheme.primary
                  : colorScheme.surfaceContainerHighest.withValues(alpha: 0.7),
              borderRadius: BorderRadius.circular(18),
            ),
            alignment: Alignment.center,
            child: Icon(
              isRead ? Icons.check_rounded : Icons.remove_rounded,
              color: isRead ? colorScheme.onPrimary : colorScheme.onSurface,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  dateLabel(date),
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  isRead ? 'Study recorded on this date' : 'No study recorded',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  resourceLabel(resourceCount),
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: colorScheme.primary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _WeekDayBar extends StatelessWidget {
  final ReadingStreakDay day;
  final int count;
  final int maxCount;

  const _WeekDayBar({
    required this.day,
    required this.count,
    required this.maxCount,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final ratio = count <= 0 ? 0.0 : count / maxCount;
    final barHeight = count <= 0 ? 18.0 : 34.0 + (ratio * 62.0);
    final barColor = day.isRead
        ? colorScheme.primary
        : colorScheme.surfaceContainerHighest.withValues(
            alpha: isDark ? 0.46 : 0.72,
          );

    return Column(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        Text(
          count > 0 ? count.toString() : '',
          style: theme.textTheme.labelSmall?.copyWith(
            color: colorScheme.primary,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 6),
        AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          height: barHeight,
          decoration: BoxDecoration(
            color: barColor,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: day.isToday
                  ? colorScheme.primary
                  : colorScheme.outlineVariant.withValues(alpha: 0.0),
              width: 1.4,
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          day.label,
          style: theme.textTheme.labelSmall?.copyWith(
            color: day.isToday
                ? colorScheme.primary
                : colorScheme.onSurface.withValues(alpha: 0.62),
            fontWeight: day.isToday ? FontWeight.w700 : FontWeight.w700,
          ),
        ),
      ],
    );
  }
}

class _MetricPill extends StatelessWidget {
  final String label;

  const _MetricPill({required this.label});

  @override
  Widget build(BuildContext context) {
    final gold = AppTokens.accentGoldFor(Theme.of(context).brightness);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: gold.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: gold,
          fontSize: 11,
          fontWeight: FontWeight.w700,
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
    final gold = AppTokens.accentGoldFor(isDark ? Brightness.dark : Brightness.light);
    final activeColor = day.isRead
        ? gold
        : colorScheme.surfaceContainerHighest.withValues(
            alpha: isDark ? 0.42 : 0.70,
          );
    final textColor = day.isRead
        ? Colors.white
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
                fontWeight: FontWeight.w700,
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
              fontWeight: day.isToday ? FontWeight.w700 : FontWeight.w700,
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
                  fontWeight: FontWeight.w700,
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
  final bool closeCurrentRouteOnOpen;

  const _StreakResourceTile({
    required this.entry,
    this.closeCurrentRouteOnOpen = true,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final canOpen = _canOpenEntry(entry);

    return InkWell(
      onTap: canOpen ? () => _openEntry(context) : null,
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
                      fontWeight: FontWeight.w700,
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
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
            if (canOpen) ...[
              const SizedBox(width: 10),
              Text(
                'Open',
                style: theme.textTheme.labelMedium?.copyWith(
                  color: colorScheme.primary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  void _openEntry(BuildContext context) {
    if (closeCurrentRouteOnOpen) {
      Navigator.pop(context);
    }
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
      case 'study_session':
        return 'Study session';
      default:
        return 'Resource';
    }
  }

  static bool _canOpenEntry(ReadingStreakEntry entry) {
    return entry.source != 'study_session' && entry.payload.isNotEmpty;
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
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}
