import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../providers/data_providers.dart';
import 'alive_in_jesus_detail_screen.dart';
import 'lesson_list_screen.dart';
// Ensure this import points to your actual Quarterly model file
import '../models/quarterly.dart';
import '../utils/search_highlight_helper.dart';
import '../widgets/skeleton_loader.dart';

bool _useAliveDetailFlow(String idRaw, String titleRaw) {
  final id = idRaw.toLowerCase();
  final title = titleRaw.toLowerCase();

  return id.contains('alive-in-jesus') ||
      id.contains('zaij') ||
      id.contains('aij') ||
      id.contains('cornerstone') ||
      id.contains('-cc') ||
      id.contains('real-time-faith') ||
      id.contains('real time faith') ||
      id.contains('rtf') ||
      id.contains('-rt') ||
      id.contains('powerpoints') ||
      id.contains('-pp') ||
      id.contains('primary') ||
      id.contains('-pr') ||
      title.contains('primary') ||
      id.contains('kindergarten') ||
      id.contains('-kd') ||
      title.contains('kindergarten') ||
      id.contains('beginner') ||
      id.contains('beginners') ||
      id.contains('-bg') ||
      title.contains('beginner') ||
      title.contains('yaq') ||
      id.contains('babies') ||
      id.contains('baby') ||
      id.contains('zaijbb') ||
      id.contains('aijbb') ||
      id.contains('-bb') ||
      title.contains('babies') ||
      title.contains('baby');
}

String _aijQuarterlyKey(Quarterly item) {
  final lang = _languageFromQuarterlyId(item.id);
  final slug = _slugFromQuarterlyId(item.id).toLowerCase();
  final match = RegExp(r'^(\d{4}-\d{2})-([a-z0-9-]+)$').firstMatch(slug);
  if (match == null) return '$lang|${item.id.toLowerCase()}';

  final quarter = match.group(1)!;
  final suffix = match.group(2)!;
  final family = _aijFamilyKey(item, suffix);
  if (family == null) return '$lang|${item.id.toLowerCase()}';

  final role = _aijRoleKey(item, suffix);
  return '$lang|$quarter|$family|$role';
}

String? _aijFamilyKey(Quarterly item, String suffix) {
  final id = _slugFromQuarterlyId(item.id).toLowerCase();
  final title = item.title.toLowerCase();
  final group = item.group.toLowerCase();

  if (group.contains('babies') ||
      id.contains('aijbb') ||
      id.endsWith('-bb') ||
      title.contains('babies') ||
      title.contains('baby')) {
    return 'bb';
  }
  if (group.contains('beginner') ||
      id.contains('aijbg') ||
      id.endsWith('-bg') ||
      title.contains('beginner')) {
    return 'bg';
  }
  if (group.contains('kindergarten') ||
      id.contains('aijkd') ||
      id.endsWith('-kd') ||
      title.contains('kindergarten')) {
    return 'kd';
  }
  if (group.contains('primary') ||
      id.contains('aijpr') ||
      id.endsWith('-pr') ||
      title.contains('primary')) {
    return 'pr';
  }
  if (group.contains('junior-powerpoints') ||
      id.contains('powerpoints') ||
      id.contains('-pp') ||
      id.contains('-jr') ||
      title.contains('powerpoints') ||
      title.contains('junior')) {
    return 'pp';
  }
  if (group.contains('cornerstone') ||
      id.contains('cornerstone') ||
      id.contains('-cc') ||
      title.contains('cornerstone')) {
    return 'cc';
  }
  if (group.contains('real-time') ||
      id.contains('rtf') ||
      id.contains('-rt') ||
      title.contains('real time faith') ||
      title.contains('colliding kingdoms')) {
    return 'rt';
  }
  if (group.contains('inverse') ||
      id.contains('cq') ||
      title.contains('inverse') ||
      title.contains('collegiate')) {
    return 'cq';
  }

  if (suffix.contains('pr')) return 'pr';
  if (suffix.contains('kd')) return 'kd';
  if (suffix.contains('bg')) return 'bg';
  if (suffix.contains('bb')) return 'bb';
  return null;
}

String _aijRoleKey(Quarterly item, String suffix) {
  final title = item.title.toLowerCase();
  if (suffix.contains('tg') || title.contains('teacher guide')) {
    return 'teacher';
  }
  if (title.contains('student')) return 'student';
  if (suffix.contains('pr') ||
      suffix.contains('kd') ||
      suffix.contains('bg') ||
      suffix.contains('bb')) {
    return 'student';
  }
  return 'resource';
}

class AliveInJesusScreen extends ConsumerStatefulWidget {
  const AliveInJesusScreen({super.key});

  @override
  ConsumerState<AliveInJesusScreen> createState() => _AliveInJesusScreenState();
}

class _AliveInJesusScreenState extends ConsumerState<AliveInJesusScreen> {
  bool _isSearching = false;
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final asyncData = ref.watch(quarterlyListProvider);
    final asyncBabiesByGroup = ref.watch(
      quarterliesByGroupProvider('alive-in-jesus.-babies'),
    );
    final asyncPrimaryByGroup = ref.watch(
      quarterliesByGroupProvider('alive-in-jesus.-primary'),
    );
    final asyncKindergartenByGroup = ref.watch(
      quarterliesByGroupProvider('alive-in-jesus.-kindergarten'),
    );
    final asyncBeginnerByGroup = ref.watch(
      quarterliesByGroupProvider('alive-in-jesus.-beginner'),
    );
    final asyncJuniorPowerpointsByGroup = ref.watch(
      quarterliesByGroupProvider('junior-powerpoints'),
    );
    final asyncAijResources = ref.watch(aliveInJesusResourcesProvider);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final primaryColor = colorScheme.primary;
    final onPrimary = colorScheme.onPrimary;
    final appBarBrightness = ThemeData.estimateBrightnessForColor(primaryColor);
    final appBarIsDark = appBarBrightness == Brightness.dark;
    final searchFillColor = appBarIsDark
        ? Colors.white.withValues(alpha: 0.14)
        : Colors.black.withValues(alpha: 0.08);
    final statusIconBrightness = appBarBrightness == Brightness.dark
        ? Brightness.light
        : Brightness.dark;

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      appBar: AppBar(
        title: _isSearching
            ? TextField(
                controller: _searchController,
                autofocus: true,
                style: TextStyle(color: onPrimary),
                decoration: InputDecoration(
                  hintText: "Search lessons...",
                  hintStyle: TextStyle(
                    color: onPrimary.withValues(alpha: 0.75),
                  ),
                  filled: true,
                  fillColor: searchFillColor,
                  border: InputBorder.none,
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                ),
                onChanged: (value) =>
                    setState(() => _searchQuery = value.toLowerCase()),
              )
            : const Text(
                "Youth & Children",
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
        centerTitle: true,
        backgroundColor: primaryColor,
        foregroundColor: onPrimary,
        elevation: 0,
        actions: [
          IconButton(
            icon: Icon(_isSearching ? Icons.close : Icons.search),
            onPressed: () {
              setState(() {
                if (_isSearching) {
                  _isSearching = false;
                  _searchQuery = '';
                  _searchController.clear();
                } else {
                  _isSearching = true;
                }
              });
            },
          ),
        ],
        systemOverlayStyle: SystemUiOverlayStyle(
          statusBarColor: primaryColor,
          statusBarIconBrightness: statusIconBrightness,
          statusBarBrightness: appBarBrightness,
        ),
      ),
      body: asyncData.when(
        loading: () =>
            const AppSkeletonLoader(layout: SkeletonLayout.cards, itemCount: 6),
        error: (err, stack) => Center(child: Text("Error: $err")),
        data: (allQuarterlies) {
          final babiesByGroup = asyncBabiesByGroup.maybeWhen(
            data: (items) => items,
            orElse: () => const <Quarterly>[],
          );
          final primaryByGroup = asyncPrimaryByGroup.maybeWhen(
            data: (items) => items,
            orElse: () => const <Quarterly>[],
          );
          final kindergartenByGroup = asyncKindergartenByGroup.maybeWhen(
            data: (items) => items,
            orElse: () => const <Quarterly>[],
          );
          final beginnerByGroup = asyncBeginnerByGroup.maybeWhen(
            data: (items) => items,
            orElse: () => const <Quarterly>[],
          );
          final juniorPowerpointsByGroup = asyncJuniorPowerpointsByGroup
              .maybeWhen(
                data: (items) => items,
                orElse: () => const <Quarterly>[],
              );
          final aijResources = asyncAijResources.maybeWhen(
            data: (items) => items,
            orElse: () => const <Quarterly>[],
          );
          final mergedQuarterlies = _mergeUniqueQuarterlies(
            _mergeUniqueQuarterlies(
              _mergeUniqueQuarterlies(
                _mergeUniqueQuarterlies(
                  _mergeUniqueQuarterlies(
                    _mergeUniqueQuarterlies(allQuarterlies, babiesByGroup),
                    primaryByGroup,
                  ),
                  juniorPowerpointsByGroup,
                ),
                kindergartenByGroup,
              ),
              beginnerByGroup,
            ),
            aijResources,
          );
          final aliveInJesusNew = _buildAliveInJesusPrimaryKindergarten(
            _mergeUniqueQuarterlies(aijResources, mergedQuarterlies),
          );
          final groupedData = _groupChildrenAndYouth(
            mergedQuarterlies,
            aliveInJesusNew: aliveInJesusNew,
          );
          if (kDebugMode) {
            debugPrint(
              'AIJ merged -> base:${allQuarterlies.length} babies:${babiesByGroup.length} '
              'primary:${primaryByGroup.length} kindergarten:${kindergartenByGroup.length} '
              'beginner:${beginnerByGroup.length} junior:${juniorPowerpointsByGroup.length} '
              'resources:${aijResources.length} '
              'merged:${mergedQuarterlies.length}',
            );
            groupedData.forEach((key, value) {
              debugPrint('AIJ group [$key] count=${value.length}');
              if (key == 'Primary' || key == 'Kindergarten') {
                final sampleIds = value.take(8).map((e) => e.id).join(', ');
                debugPrint('AIJ group [$key] firstIds=$sampleIds');
              }
            });
          }
          final filteredGroupedData = groupedData.map(
            (key, value) => MapEntry(
              key,
              value
                  .where(
                    (item) =>
                        _searchQuery.isEmpty ||
                        SearchHighlightHelper.countMatches(
                              item.title,
                              _searchQuery,
                            ) >
                            0,
                  )
                  .toList(),
            ),
          )..removeWhere((key, value) => value.isEmpty);

          if (filteredGroupedData.isEmpty) {
            return const Center(
              child: Text("No youth or children's guides found."),
            );
          }

          return ListView(
            padding: const EdgeInsets.symmetric(vertical: 20),
            children: filteredGroupedData.entries.map((entry) {
              return _buildHorizontalSection(
                context,
                entry.key,
                entry.value,
                primaryColor,
              );
            }).toList(),
          );
        },
      ),
    );
  }

  // --- 1. FILTERING LOGIC ---
  List<Quarterly> _mergeUniqueQuarterlies(
    List<Quarterly> base,
    List<Quarterly> extra,
  ) {
    final map = <String, Quarterly>{
      for (final item in base) _aijQuarterlyKey(item): item,
    };
    for (final item in extra) {
      map[_aijQuarterlyKey(item)] = item;
    }
    return map.values.toList();
  }

  Map<String, List<Quarterly>> _groupChildrenAndYouth(
    List<Quarterly> list, {
    required List<Quarterly> aliveInJesusNew,
  }) {
    final Map<String, List<Quarterly>> groups = {
      'Cornerstone Connections': [],
      'Real Time Faith': [],
      'Junior PowerPoints': [],
      'Primary': [],
      'Kindergarten': [],
      'Beginner': [],
      'Babies': [],
    };

    for (var item in list) {
      final title = (item.title).toLowerCase();
      final id = (item.id).toLowerCase();
      final group = item.group.toLowerCase();

      final isInverseOrCollegiate =
          id.contains('cq') ||
          id.contains('inverse') ||
          title.contains('inverse') ||
          title.contains('collegiate');
      final isAliveInJesusRoot =
          id == 'alive-in-jesus' ||
          id.endsWith('/alive-in-jesus') ||
          title.trim() == 'alive in jesus';

      if (isInverseOrCollegiate || isAliveInJesusRoot) {
        continue;
      }

      if (id.contains('cornerstone') ||
          title.contains('cornerstone') ||
          id.contains('-cc')) {
        groups['Cornerstone Connections']!.add(item);
      } else if (id.contains('rtf') ||
          title.contains('real time faith') ||
          title.contains('colliding kingdoms') ||
          id.contains('-rt')) {
        groups['Real Time Faith']!.add(item);
      } else if (group.contains('junior-powerpoints') ||
          id.contains('powerpoints') ||
          title.contains('powerpoints') ||
          id.contains('-pp') ||
          id.contains('-jr') ||
          id.contains('junior') ||
          title.contains('junior')) {
        groups['Junior PowerPoints']!.add(item);
      } else if (group.contains('alive-in-jesus.-primary') ||
          id.contains('zaijpr') ||
          id.contains('aijpr') ||
          id.contains('primary') ||
          title.contains('primary') ||
          id.contains('-pr')) {
        groups['Primary']!.add(item);
      } else if (group.contains('alive-in-jesus.-kindergarten') ||
          id.contains('zaijkd') ||
          id.contains('aijkd') ||
          id.contains('kindergarten') ||
          title.contains('kindergarten') ||
          id.contains('-kd')) {
        groups['Kindergarten']!.add(item);
      } else if (group.contains('alive-in-jesus.-babies') ||
          id.contains('babies') ||
          id.contains('zaijbb') ||
          id.contains('aijbb') ||
          title.contains('babies') ||
          title.contains('baby steps') ||
          id.contains('-bb') ||
          title.contains('baby')) {
        groups['Babies']!.add(item);
      } else if (group.contains('alive-in-jesus.-beginner') ||
          id.contains('zaijbg') ||
          id.contains('aijbg') ||
          id.contains('beginner') ||
          title.contains('beginner') ||
          title.contains('yaq') ||
          id.contains('-bg')) {
        groups['Beginner']!.add(item);
      }
    }

    if (aliveInJesusNew.isNotEmpty) {
      for (final item in aliveInJesusNew) {
        final id = item.id.toLowerCase();
        final title = item.title.toLowerCase();
        final group = item.group.toLowerCase();
        if (group.contains('kindergarten') ||
            id.contains('aijkd') ||
            id.endsWith('-kd') ||
            title.contains('kindergarten')) {
          groups['Kindergarten']!.add(item);
        } else if (group.contains('primary') ||
            id.contains('aijpr') ||
            id.endsWith('-pr') ||
            title.contains('primary')) {
          groups['Primary']!.add(item);
        } else if (group.contains('beginner') ||
            id.contains('aijbg') ||
            id.endsWith('-bg') ||
            title.contains('beginner')) {
          groups['Beginner']!.add(item);
        }
      }
    }

    for (final guaranteed in _guaranteedAliveInJesusEntries()) {
      final key = _aijQuarterlyKey(guaranteed);
      if (_isKindergartenAijId(guaranteed.id)) {
        final target = groups['Kindergarten']!;
        final exists = target.any((item) => _aijQuarterlyKey(item) == key);
        if (!exists) target.add(guaranteed);
      } else if (_isPrimaryAijId(guaranteed.id)) {
        final target = groups['Primary']!;
        final exists = target.any((item) => _aijQuarterlyKey(item) == key);
        if (!exists) target.add(guaranteed);
      } else if (_isBeginnerAijId(guaranteed.id)) {
        final target = groups['Beginner']!;
        final exists = target.any((item) => _aijQuarterlyKey(item) == key);
        if (!exists) target.add(guaranteed);
      }
    }

    for (final entry in groups.entries) {
      final deduped = _dedupeById(entry.value);
      final preferred =
          (entry.key == 'Primary' ||
              entry.key == 'Kindergarten' ||
              entry.key == 'Beginner')
          ? _preferAijLeafGuidesOverContainers(deduped)
          : deduped;
      if (entry.key == 'Babies') {
        preferred.sort(_compareBabiesItems);
      } else {
        preferred.sort((a, b) {
          final bKey = _quarterSortKey(b.id);
          final aKey = _quarterSortKey(a.id);
          if (bKey != aKey) return bKey.compareTo(aKey);
          return a.title.toLowerCase().compareTo(b.title.toLowerCase());
        });
      }
      entry.value
        ..clear()
        ..addAll(preferred);
    }

    groups.removeWhere((key, value) => value.isEmpty);
    return groups;
  }

  List<Quarterly> _buildAliveInJesusPrimaryKindergarten(
    List<Quarterly> source,
  ) {
    final filtered = source.where((item) {
      final id = item.id.toLowerCase();
      final title = item.title.toLowerCase();
      final group = item.group.toLowerCase();

      final isNewGenerationAij =
          group.contains('alive-in-jesus.-primary') ||
          group.contains('alive-in-jesus.-kindergarten') ||
          group.contains('alive-in-jesus.-beginner') ||
          id.contains('aijpr') ||
          id.contains('aijkd') ||
          id.contains('aijbg') ||
          id.endsWith('-pr') ||
          id.endsWith('-kd') ||
          id.endsWith('-bg') ||
          title.contains('primary') ||
          title.contains('kindergarten') ||
          title.contains('beginner');

      final isNewGeneration =
          _quarterSortKey(id) >= 20261 ||
          id.contains('2026-01-pr') ||
          id.contains('2026-01-kd') ||
          id.contains('2026-01-bg') ||
          id.contains('zaijpr') ||
          id.contains('zaijkd') ||
          id.contains('zaijbg') ||
          id.contains('yaijpr') ||
          id.contains('yaijkd') ||
          id.contains('yaijbg');

      return isNewGenerationAij && isNewGeneration;
    }).toList();

    final deduped = _preferAijLeafGuidesOverContainers(_dedupeById(filtered));
    deduped.sort((a, b) {
      final bKey = _quarterSortKey(b.id);
      final aKey = _quarterSortKey(a.id);
      if (bKey != aKey) return bKey.compareTo(aKey);
      return a.title.toLowerCase().compareTo(b.title.toLowerCase());
    });
    return deduped;
  }

  List<Quarterly> _guaranteedAliveInJesusEntries() {
    const suffixes = <String>['pr', 'pr-tg', 'kd', 'kd-tg', 'bg', 'bg-tg'];

    return [
      for (final quarter in _recentAijQuarterCodes())
        for (final suffix in suffixes)
          Quarterly(
            id: 'en/$quarter-$suffix',
            title: _aijFallbackTitle('$quarter-$suffix'),
            description: '',
            group: _aijFallbackGroup('$quarter-$suffix'),
            humanDate: _humanDateFromQuarterCode(quarter),
            coverUrl: _aijFallbackCover('en', '$quarter-$suffix'),
          ),
    ];
  }

  bool _isPrimaryAijId(String idRaw) {
    final id = idRaw.toLowerCase();
    return id.contains('aijpr') || id.contains('-pr-tg') || id.endsWith('-pr');
  }

  bool _isKindergartenAijId(String idRaw) {
    final id = idRaw.toLowerCase();
    return id.contains('aijkd') || id.contains('-kd-tg') || id.endsWith('-kd');
  }

  bool _isBeginnerAijId(String idRaw) {
    final id = idRaw.toLowerCase();
    return id.contains('aijbg') || id.contains('-bg-tg') || id.endsWith('-bg');
  }

  List<Quarterly> _preferAijLeafGuidesOverContainers(List<Quarterly> items) {
    final leafQuarterTypes = <String>{};

    for (final item in items) {
      final id = item.id.toLowerCase();
      final quarterCode = _extractQuarterCode(id);
      if (quarterCode == null) continue;

      if (id.contains('aijpr') && !id.endsWith('-pr')) {
        leafQuarterTypes.add('$quarterCode|pr');
      } else if (id.contains('aijkd') && !id.endsWith('-kd')) {
        leafQuarterTypes.add('$quarterCode|kd');
      } else if (id.contains('aijbg') && !id.endsWith('-bg')) {
        leafQuarterTypes.add('$quarterCode|bg');
      }
    }

    if (leafQuarterTypes.isEmpty) return items;

    return items.where((item) {
      final id = item.id.toLowerCase();
      final clean = id.contains('/') ? id.split('/').last : id;
      final match = RegExp(r'^(\d{4}-\d{2})-(pr|kd|bg)$').firstMatch(clean);
      if (match == null) return true;

      final key = '${match.group(1)}|${match.group(2)}';
      return !leafQuarterTypes.contains(key);
    }).toList();
  }

  String? _extractQuarterCode(String idRaw) {
    final match = RegExp(r'(\d{4}-\d{2})').firstMatch(idRaw.toLowerCase());
    return match?.group(1);
  }

  List<Quarterly> _dedupeById(List<Quarterly> items) {
    final map = <String, Quarterly>{};
    for (final item in items) {
      map[_aijQuarterlyKey(item)] = item;
    }
    return map.values.toList();
  }

  int _compareBabiesItems(Quarterly a, Quarterly b) {
    final aIsCurrent = _isCurrentQuarter(a.id);
    final bIsCurrent = _isCurrentQuarter(b.id);
    if (aIsCurrent != bIsCurrent) {
      return aIsCurrent ? -1 : 1;
    }

    final aPriority = _babiesTitlePriority(a.title);
    final bPriority = _babiesTitlePriority(b.title);
    if (aPriority != bPriority) return aPriority.compareTo(bPriority);

    final bKey = _quarterSortKey(b.id);
    final aKey = _quarterSortKey(a.id);
    if (bKey != aKey) return bKey.compareTo(aKey);

    return a.title.toLowerCase().compareTo(b.title.toLowerCase());
  }

  int _babiesTitlePriority(String titleRaw) {
    final title = titleRaw.toLowerCase();
    if (title.contains('parent book')) return 0;
    if (title.contains('teacher guide')) return 1;
    return 2;
  }

  bool _isCurrentQuarter(String idRaw) {
    final now = DateTime.now();
    final currentQuarter = ((now.month - 1) ~/ 3) + 1;
    final currentCode =
        '${now.year}-${currentQuarter.toString().padLeft(2, '0')}';
    return idRaw.toLowerCase().contains(currentCode.toLowerCase());
  }

  int _quarterSortKey(String idRaw) {
    final id = idRaw.toLowerCase();
    final match = RegExp(r'(\d{4})-(\d{2})').firstMatch(id);
    if (match == null) return 0;

    final year = int.tryParse(match.group(1) ?? '') ?? 0;
    final quarter = int.tryParse(match.group(2) ?? '') ?? 0;
    return (year * 10) + quarter;
  }

  List<String> _recentAijQuarterCodes() {
    final now = DateTime.now();
    final currentQuarter = ((now.month - 1) ~/ 3) + 1;
    final currentIndex = (now.year * 4) + currentQuarter - 1;
    return [
      for (final offset in <int>[0, -1, -2])
        _quarterCodeFromIndex(currentIndex + offset),
    ];
  }

  String _quarterCodeFromIndex(int index) {
    final year = index ~/ 4;
    final quarter = (index % 4) + 1;
    return '$year-${quarter.toString().padLeft(2, '0')}';
  }

  String _aijFallbackTitle(String idRaw) {
    final id = idRaw.toLowerCase().split('/').last;
    final quarterMatch = RegExp(r'^\d{4}-(\d{2})-').firstMatch(id);
    final quarter = int.tryParse(quarterMatch?.group(1) ?? '') ?? 0;
    final qLabel = quarter > 0 ? 'YAQ$quarter' : 'YAQ';

    if (id.endsWith('-pr-tg')) return 'Teacher $qLabel: Primary';
    if (id.endsWith('-pr')) return 'Student $qLabel: Primary';
    if (id.endsWith('-kd-tg')) return 'Teacher $qLabel: Kindergarten';
    if (id.endsWith('-kd')) return 'Student $qLabel: Kindergarten';
    if (id.endsWith('-bg-tg')) return 'Teacher $qLabel: Beginner';
    if (id.endsWith('-bg')) return 'Student $qLabel: Beginner';
    return idRaw;
  }

  String _aijFallbackGroup(String idRaw) {
    final id = idRaw.toLowerCase().split('/').last;
    if (id.endsWith('-pr') || id.endsWith('-pr-tg')) {
      return 'alive-in-jesus.-primary';
    }
    if (id.endsWith('-kd') || id.endsWith('-kd-tg')) {
      return 'alive-in-jesus.-kindergarten';
    }
    if (id.endsWith('-bg') || id.endsWith('-bg-tg')) {
      return 'alive-in-jesus.-beginner';
    }
    return 'alive-in-jesus';
  }

  String _humanDateFromQuarterCode(String quarterCode) {
    final parts = quarterCode.split('-');
    if (parts.length != 2) return '';
    final year = parts.first;
    switch (parts.last) {
      case '01':
        return 'January · February · March $year';
      case '02':
        return 'April · May · June $year';
      case '03':
        return 'July · August · September $year';
      case '04':
        return 'October · November · December $year';
      default:
        return year;
    }
  }

  String _aijFallbackCover(String lang, String idRaw) {
    final slug = idRaw.toLowerCase().split('/').last;
    final direct = RegExp(r'^\d{4}-\d{2}-(pr|pr-tg|kd|kd-tg|bg|bg-tg)$');
    if (direct.hasMatch(slug)) {
      return 'https://sabbath-school-resources-assets.adventech.io/$lang/aij/$slug/assets/cover.png';
    }
    return 'https://sabbath-school.adventech.io/resources/$lang/aij/$slug/cover.png';
  }

  // --- 2. HORIZONTAL SECTION ---
  Widget _buildHorizontalSection(
    BuildContext context,
    String title,
    List<Quarterly> items,
    Color primaryColor,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                title.toUpperCase(),
                style: TextStyle(
                  color: primaryColor,
                  fontWeight: FontWeight.bold,
                  fontSize: 16,
                  letterSpacing: 1.0,
                ),
              ),
              InkWell(
                onTap: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => SectionViewScreen(
                        title: title,
                        items: items,
                        appBarColor: primaryColor,
                      ),
                    ),
                  );
                },
                child: Padding(
                  padding: const EdgeInsets.all(4.0),
                  child: Row(
                    children: [
                      Text(
                        "See All",
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: primaryColor.withValues(alpha: 0.8),
                        ),
                      ),
                      Icon(
                        Icons.chevron_right,
                        size: 18,
                        color: primaryColor.withValues(alpha: 0.8),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),

        SizedBox(
          height: 240,
          child: ListView.separated(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            scrollDirection: Axis.horizontal,
            itemCount: items.length > 6 ? 6 : items.length,
            separatorBuilder: (_, __) => const SizedBox(width: 14),
            itemBuilder: (context, index) {
              return SizedBox(
                width: 140,
                child: _buildCard(context, items[index]),
              );
            },
          ),
        ),
        const SizedBox(height: 10),
      ],
    );
  }

  // --- 3. CARD WIDGET (FIXED MAPPING) ---
  Widget _buildCard(BuildContext context, Quarterly guide) {
    final coverCandidates = _coverCandidatesForGuide(guide);
    final String imageUrl = _preferredGuideCoverUrl(guide);

    return GestureDetector(
      onTap: () {
        final useNewLogic = _useAliveDetailFlow(guide.id, guide.title);

        if (useNewLogic) {
          // ✅ FIX 2: Manually map 'coverUrl' to 'cover' key
          // because the Detail Screen expects a Map with 'cover'.
          final Map<String, dynamic> guideMap = {
            'id': guide.id,
            'title': guide.title,
            'cover': imageUrl,
            'fullCoverUrl': imageUrl,
            'description': guide.description,
            'group': guide.group,
            'human_date': guide.humanDate,
          };

          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => AliveInJesusDetailScreen(guideData: guideMap),
            ),
          );
        } else {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => LessonListScreen(
                quarterlyId: guide.id,
                quarterlyTitle: guide.title,
              ),
            ),
          );
        }
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: 156,
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.1),
                    blurRadius: 6,
                    offset: const Offset(0, 3),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: _GuideCoverImage(
                  guide: guide,
                  coverCandidates: coverCandidates,
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            guide.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 13,
              height: 1.2,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            guide.humanDate,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: Colors.grey[600], fontSize: 11),
          ),
        ],
      ),
    );
  }
}

String _preferredGuideCoverUrl(Quarterly guide) {
  final candidates = _coverCandidatesForGuide(guide);
  if (candidates.isNotEmpty) return candidates.first;

  final lang = _languageFromQuarterlyId(guide.id);
  final slug = _slugFromQuarterlyId(guide.id);
  if (slug.isEmpty) return '';
  return 'https://sabbath-school.adventech.io/api/v1/$lang/$slug/cover.png';
}

List<String> _coverCandidatesForGuide(Quarterly guide) {
  final candidates = <String>[];
  void add(String raw) {
    final normalized = _normalizeAbsoluteImageUrl(raw);
    if (normalized.isEmpty) return;
    if (!candidates.contains(normalized)) candidates.add(normalized);
  }

  final lang = _languageFromQuarterlyId(guide.id);
  final slug = _slugFromQuarterlyId(guide.id);
  add(_expectedAijCoverByQuarterlyId(guide.id) ?? '');
  final parentSlug = _parentQuarterlySlugFromLeaf(slug);
  final prefersParentFirst =
      parentSlug != null &&
      parentSlug != slug &&
      (slug.toLowerCase().contains('zaijpr') ||
          slug.toLowerCase().contains('yaijpr') ||
          slug.toLowerCase().contains('zaijkd') ||
          slug.toLowerCase().contains('yaijkd') ||
          slug.toLowerCase().contains('zaijbg') ||
          slug.toLowerCase().contains('yaijbg'));

  if (!prefersParentFirst) {
    add(guide.coverUrl);
    add(guide.fullCoverUrl);
  }

  if (slug.isNotEmpty) {
    if (prefersParentFirst && parentSlug.isNotEmpty) {
      add(
        'https://sabbath-school.adventech.io/api/v2/$lang/quarterlies/$parentSlug/cover.png',
      );
      add(
        'https://sabbath-school.adventech.io/api/v1/$lang/$parentSlug/cover.png',
      );
      add(
        'https://sabbath-school.adventech.io/api/v2/$lang/resources/aij/$parentSlug/cover.png',
      );
      add(
        'https://sabbath-school.adventech.io/api/v2/resources/$lang/aij/$parentSlug/cover.png',
      );
      add(
        'https://sabbath-school.adventech.io/resources/$lang/aij/$parentSlug/cover.png',
      );
    }

    add(
      'https://sabbath-school.adventech.io/api/v2/$lang/quarterlies/$slug/cover.png',
    );
    add('https://sabbath-school.adventech.io/api/v1/$lang/$slug/cover.png');
    add(
      'https://sabbath-school.adventech.io/api/v2/$lang/resources/aij/$slug/cover.png',
    );
    add(
      'https://sabbath-school.adventech.io/api/v2/resources/$lang/aij/$slug/cover.png',
    );
    add(
      'https://sabbath-school.adventech.io/resources/$lang/aij/$slug/cover.png',
    );

    if (parentSlug != null && parentSlug != slug && !prefersParentFirst) {
      add(
        'https://sabbath-school.adventech.io/api/v2/$lang/quarterlies/$parentSlug/cover.png',
      );
      add(
        'https://sabbath-school.adventech.io/api/v1/$lang/$parentSlug/cover.png',
      );
      add(
        'https://sabbath-school.adventech.io/api/v2/$lang/resources/aij/$parentSlug/cover.png',
      );
      add(
        'https://sabbath-school.adventech.io/api/v2/resources/$lang/aij/$parentSlug/cover.png',
      );
      add(
        'https://sabbath-school.adventech.io/resources/$lang/aij/$parentSlug/cover.png',
      );
    }
  }

  if (prefersParentFirst) {
    add(guide.coverUrl);
    add(guide.fullCoverUrl);
  }

  return candidates;
}

String? _expectedAijCoverByQuarterlyId(String idRaw) {
  final slug = _slugFromQuarterlyId(idRaw).toLowerCase();
  final lang = _languageFromQuarterlyId(idRaw);
  switch (slug) {
    case '2026-01-zaijprsg':
      return 'https://sabbath-school-resources-assets.adventech.io/$lang/aij/2026-01-pr/assets/cover.png';
    case '2026-01-yaijprtgtg':
      return 'https://sabbath-school-resources-assets.adventech.io/$lang/aij/2026-01-pr-tg/assets/cover.png';
    case '2026-01-zaijkdsg':
      return 'https://sabbath-school-resources-assets.adventech.io/$lang/aij/2026-01-kd/assets/cover.png';
    case '2026-01-yaijkdtgtg':
      return 'https://sabbath-school-resources-assets.adventech.io/$lang/aij/2026-01-kd-tg/assets/cover.png';
    default:
      final direct = RegExp(r'^\d{4}-\d{2}-(pr|pr-tg|kd|kd-tg|bg|bg-tg)$');
      if (direct.hasMatch(slug)) {
        return 'https://sabbath-school-resources-assets.adventech.io/$lang/aij/$slug/assets/cover.png';
      }
      return null;
  }
}

String _languageFromQuarterlyId(String idRaw) {
  final normalized = idRaw.trim().replaceAll(RegExp(r'^/+|/+$'), '');
  if (normalized.isEmpty) return 'en';
  final parts = normalized.split('/');
  if (parts.length > 1 && RegExp(r'^[a-z]{2}$').hasMatch(parts.first)) {
    return parts.first.toLowerCase();
  }
  return 'en';
}

String _slugFromQuarterlyId(String idRaw) {
  final normalized = idRaw.trim().replaceAll(RegExp(r'^/+|/+$'), '');
  if (normalized.isEmpty) return '';
  final parts = normalized.split('/');
  return parts.isEmpty ? normalized : parts.last;
}

String? _parentQuarterlySlugFromLeaf(String slugRaw) {
  final slug = slugRaw.toLowerCase();
  final match = RegExp(r'^(\d{4}-\d{2})-([a-z0-9-]+)$').firstMatch(slug);
  if (match == null) return null;

  final quarter = match.group(1)!;
  final suffix = match.group(2)!;
  if (suffix == 'pr' || suffix == 'kd' || suffix == 'bg' || suffix == 'bb') {
    return slug;
  }
  if (suffix == 'pr-tg' || suffix == 'kd-tg' || suffix == 'bg-tg') {
    return slug;
  }
  if (suffix.contains('pr')) return '$quarter-pr';
  if (suffix.contains('kd')) return '$quarter-kd';
  if (suffix.contains('bg')) return '$quarter-bg';
  if (suffix.contains('bb')) return '$quarter-zaijbbpb';
  return null;
}

String _normalizeAbsoluteImageUrl(String rawUrl) {
  final raw = rawUrl.trim();
  if (raw.isEmpty) return '';

  String normalized = raw;
  if (raw.startsWith('//')) {
    normalized = 'https:$raw';
  } else if (raw.startsWith('/')) {
    normalized = 'https://sabbath-school.adventech.io$raw';
  }

  if (!_looksLikeImageUrl(normalized)) return '';
  if (normalized.toLowerCase().contains('.json')) return '';
  if (!normalized.startsWith('http://') && !normalized.startsWith('https://')) {
    return '';
  }
  return normalized;
}

bool _looksLikeImageUrl(String url) {
  if (url.isEmpty) return false;
  final lower = url.toLowerCase().split('?').first;
  return lower.endsWith('.png') ||
      lower.endsWith('.jpg') ||
      lower.endsWith('.jpeg') ||
      lower.endsWith('.webp') ||
      lower.contains('/cover.') ||
      lower.contains('/cover');
}

class _GuideCoverImage extends StatefulWidget {
  final Quarterly guide;
  final List<String> coverCandidates;

  const _GuideCoverImage({required this.guide, required this.coverCandidates});

  @override
  State<_GuideCoverImage> createState() => _GuideCoverImageState();
}

class _GuideCoverImageState extends State<_GuideCoverImage> {
  int _candidateIndex = 0;
  bool _advanceQueued = false;

  @override
  void didUpdateWidget(covariant _GuideCoverImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.guide.id != widget.guide.id ||
        oldWidget.coverCandidates.join('|') !=
            widget.coverCandidates.join('|')) {
      _candidateIndex = 0;
      _advanceQueued = false;
    }
  }

  void _queueAdvanceCandidate() {
    if (_advanceQueued) return;
    if (_candidateIndex >= widget.coverCandidates.length - 1) return;
    _advanceQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      setState(() {
        _candidateIndex++;
        _advanceQueued = false;
      });
    });
  }

  Widget _fallbackPlaceholder() {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      color: colorScheme.surfaceContainerHighest,
      alignment: Alignment.center,
      child: Icon(
        Icons.image_outlined,
        color: colorScheme.onSurfaceVariant,
        size: 34,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.coverCandidates.isEmpty) return _fallbackPlaceholder();

    final imageUrl = widget.coverCandidates[_candidateIndex];

    return CachedNetworkImage(
      key: ValueKey('${widget.guide.id}|$_candidateIndex'),
      imageUrl: imageUrl,
      fit: BoxFit.cover,
      width: double.infinity,
      placeholder: (context, url) => Container(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
      ),
      errorWidget: (context, url, error) {
        _queueAdvanceCandidate();
        return _fallbackPlaceholder();
      },
    );
  }
}

// --- 4. "SEE ALL" SCREEN (FIXED MAPPING) ---
class SectionViewScreen extends StatefulWidget {
  final String title;
  final List<Quarterly> items; // Changed dynamic to Quarterly
  final Color appBarColor;

  const SectionViewScreen({
    super.key,
    required this.title,
    required this.items,
    required this.appBarColor,
  });

  @override
  State<SectionViewScreen> createState() => _SectionViewScreenState();
}

class _SectionViewScreenState extends State<SectionViewScreen> {
  final TextEditingController _searchController = TextEditingController();
  bool _isSearching = false;
  String _query = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<Quarterly> get _filteredItems {
    if (_query.isEmpty) return widget.items;
    return widget.items.where((item) {
      final haystack =
          '${item.title} ${item.humanDate} ${item.description} ${item.group}'
              .toLowerCase();
      return SearchHighlightHelper.countMatches(haystack, _query) > 0;
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textColor = colorScheme.onSurface;
    final appBarForeground =
        ThemeData.estimateBrightnessForColor(widget.appBarColor) ==
            Brightness.dark
        ? Colors.white
        : Colors.black;
    final appBarIsDark =
        ThemeData.estimateBrightnessForColor(widget.appBarColor) ==
        Brightness.dark;
    final searchFill = appBarIsDark
        ? Colors.white.withValues(alpha: 0.14)
        : colorScheme.surfaceContainerHighest;
    final searchTextColor = appBarIsDark ? Colors.white : colorScheme.onSurface;
    final items = _filteredItems;

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: AppBar(
        title: _isSearching
            ? TextField(
                controller: _searchController,
                autofocus: true,
                cursorColor: searchTextColor,
                style: TextStyle(color: searchTextColor),
                decoration: InputDecoration(
                  hintText: 'Search ${widget.title}...',
                  hintStyle: TextStyle(
                    color: searchTextColor.withValues(alpha: 0.72),
                  ),
                  filled: true,
                  fillColor: searchFill,
                  border: InputBorder.none,
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                ),
                onChanged: (value) =>
                    setState(() => _query = value.trim().toLowerCase()),
              )
            : Text(widget.title),
        backgroundColor: widget.appBarColor,
        foregroundColor: appBarForeground,
        titleTextStyle: TextStyle(
          color: appBarForeground,
          fontSize: 20,
          fontWeight: FontWeight.bold,
        ),
        elevation: 0,
        actions: [
          IconButton(
            tooltip: _isSearching ? 'Close search' : 'Search',
            icon: Icon(_isSearching ? Icons.close_rounded : Icons.search),
            onPressed: () {
              setState(() {
                if (_isSearching) {
                  _searchController.clear();
                  _query = '';
                }
                _isSearching = !_isSearching;
              });
            },
          ),
        ],
      ),
      body: items.isEmpty
          ? const Center(child: Text('No lessons matched your search.'))
          : GridView.builder(
              padding: const EdgeInsets.all(16),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                childAspectRatio: 0.7,
                crossAxisSpacing: 16,
                mainAxisSpacing: 16,
              ),
              itemCount: items.length,
              itemBuilder: (context, index) {
                final guide = items[index];
                final coverCandidates = _coverCandidatesForGuide(guide);
                final String imageUrl = _preferredGuideCoverUrl(guide);

                return GestureDetector(
                  onTap: () {
                    final useNewLogic = _useAliveDetailFlow(
                      guide.id,
                      guide.title,
                    );

                    if (useNewLogic) {
                      // ✅ FIX 4: Mapping here as well
                      final Map<String, dynamic> guideMap = {
                        'id': guide.id,
                        'title': guide.title,
                        'cover': imageUrl,
                        'fullCoverUrl': imageUrl,
                        'description': guide.description,
                        'group': guide.group,
                        'human_date': guide.humanDate,
                      };

                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) =>
                              AliveInJesusDetailScreen(guideData: guideMap),
                        ),
                      );
                    } else {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => LessonListScreen(
                            quarterlyId: guide.id,
                            quarterlyTitle: guide.title,
                          ),
                        ),
                      );
                    }
                  },
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        height: 180,
                        child: Container(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(12),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.1),
                                blurRadius: 4,
                                offset: const Offset(0, 2),
                              ),
                            ],
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(12),
                            child: _GuideCoverImage(
                              guide: guide,
                              coverCandidates: coverCandidates,
                            ),
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.only(top: 8.0),
                        child: Text(
                          guide.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                            height: 1.2,
                            color: textColor,
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
    );
  }
}
