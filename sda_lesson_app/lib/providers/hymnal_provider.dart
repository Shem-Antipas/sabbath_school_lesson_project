import 'dart:async';
import 'dart:convert';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import 'package:flutter/material.dart'; // Required for debugPrint
import 'package:shared_preferences/shared_preferences.dart';
import '../services/hymn_audio_handler.dart';

// --- 0. CONFIGURATION MODELS ---

// ✅ LANGUAGE DEFINITION
enum HymnLanguage {
  english('English', 'assets/data/hymns_en.json'),
  swahili('Kiswahili', 'assets/data/hymns_sw.json'),
  kisii('Ekegusii', 'assets/data/hymns_ek.json'),
  luo('Dholuo', 'assets/data/hymns_lu.json'),
  gikuyu('Gikuyu', 'assets/data/hymns_gk.json'),
  oldHymn('Old Hymn', 'assets/data/hymns_old_en.json');

  final String label;
  final String assetPath;
  const HymnLanguage(this.label, this.assetPath);
}

class Hymn {
  final int id;
  final String title;
  final String lyrics;
  final String htmlContent;
  final String topic;
  final String language;

  Hymn({
    required this.id,
    required this.title,
    required this.lyrics,
    required this.htmlContent,
    required this.topic,
    this.language = "English",
  });

  Hymn copyWith({
    int? id,
    String? title,
    String? lyrics,
    String? htmlContent,
    String? topic,
    String? language,
  }) {
    return Hymn(
      id: id ?? this.id,
      title: title ?? this.title,
      lyrics: lyrics ?? this.lyrics,
      htmlContent: htmlContent ?? this.htmlContent,
      topic: topic ?? this.topic,
      language: language ?? this.language,
    );
  }

  static String cleanTitle(String rawTitle) {
    return rawTitle
        .replaceFirst(RegExp(r'^\s*\d+\s*[\.\-\–—]?\s*'), '')
        .replaceFirst(RegExp(r'^\s*[-–—]\s*'), '')
        .trim();
  }

  factory Hymn.fromJson(Map<String, dynamic> json) {
    int safeId = 0;
    if (json.containsKey('number')) {
      safeId = json['number'] is int
          ? json['number']
          : int.tryParse(json['number'].toString()) ?? 0;
    } else if (json.containsKey('id')) {
      safeId = json['id'] is int
          ? json['id']
          : int.tryParse(json['id'].toString()) ?? 0;
    }

    String rawContent = json['content'] ?? json['lyrics'] ?? "";
    String plainText = _stripHtml(rawContent);
    String cleanTitle = cleanTitleFromJson(json['title'] ?? "Untitled");

    return Hymn(
      id: safeId,
      title: cleanTitle,
      lyrics: plainText,
      htmlContent: rawContent,
      topic: json['topic'] ?? "General",
    );
  }

  static String cleanTitleFromJson(dynamic value) {
    return cleanTitle(value?.toString() ?? 'Untitled');
  }

  static String _stripHtml(String htmlString) {
    String spaced = htmlString.replaceAll(
      RegExp(r'<(br|p|div)[^>]*>', caseSensitive: false),
      ' ',
    );
    RegExp exp = RegExp(r"<[^>]*>", multiLine: true, caseSensitive: true);
    String stripped = spaced.replaceAll(exp, '');
    return stripped.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  List<HymnSection> get sections =>
      HymnSection.parse(htmlContent.trim().isNotEmpty ? htmlContent : lyrics);
}

class HymnSection {
  final String label;
  final List<String> lines;
  final bool isChorus;

  const HymnSection({
    required this.label,
    required this.lines,
    this.isChorus = false,
  });

  static List<HymnSection> parse(String rawContent) {
    final text = _plainTextWithBreaks(rawContent);
    final blocks = text
        .split(RegExp(r'\n\s*\n+'))
        .map((block) => block.trim())
        .where((block) => block.isNotEmpty)
        .toList();
    final blockLines = blocks
        .map(
          (block) => block
              .split('\n')
              .map((line) => line.trim())
              .where((line) => line.isNotEmpty)
              .toList(),
        )
        .where((lines) => lines.isNotEmpty)
        .toList();
    final sections = <HymnSection>[];

    for (var blockIndex = 0; blockIndex < blockLines.length; blockIndex++) {
      final lines = blockLines[blockIndex];
      if (lines.isEmpty) continue;

      final first = lines.first;
      final stanzaMarker = _stanzaMarker(first);
      final chorusMarker = _chorusMarker(first);
      final stanzaNumber = stanzaMarker?.number;
      final chorus = chorusMarker != null;
      final shouldInferChorus =
          stanzaNumber == null &&
          !chorus &&
          sections.any((section) => !section.isChorus) &&
          _hasLaterNumberedStanza(blockLines, blockIndex + 1);

      if (stanzaMarker != null) {
        final sectionLines = _sectionLinesAfterMarker(
          lines,
          stanzaMarker.remainder,
        );
        if (sectionLines.isEmpty) continue;
        sections.add(
          HymnSection(label: 'Stanza $stanzaNumber', lines: sectionLines),
        );
      } else if (chorusMarker != null) {
        final sectionLines = _sectionLinesAfterMarker(
          lines,
          chorusMarker.remainder,
        );
        if (sectionLines.isEmpty) continue;
        sections.add(
          HymnSection(
            label: _labelCase(chorusMarker.label),
            lines: sectionLines,
            isChorus: true,
          ),
        );
      } else if (shouldInferChorus) {
        sections.add(
          HymnSection(label: 'Chorus', lines: lines, isChorus: true),
        );
      } else {
        final previousStanzas = sections
            .where((section) => !section.isChorus)
            .length;
        sections.add(
          HymnSection(label: 'Stanza ${previousStanzas + 1}', lines: lines),
        );
      }
    }

    return sections;
  }

  static String? _stanzaNumber(String value) {
    return _stanzaMarker(value)?.number;
  }

  static bool _hasLaterNumberedStanza(List<List<String>> blocks, int start) {
    for (var i = start; i < blocks.length; i++) {
      if (blocks[i].isNotEmpty && _stanzaNumber(blocks[i].first) != null) {
        return true;
      }
    }
    return false;
  }

  static String _plainTextWithBreaks(String value) {
    var text = value;
    text = text.replaceAll(
      RegExp(r'<h1[^>]*>.*?</h1>', caseSensitive: false, dotAll: true),
      '',
    );
    text = text.replaceAll(RegExp(r'</?br\s*/?>', caseSensitive: false), '\n');
    text = text.replaceAll(RegExp(r'</(p|div)>', caseSensitive: false), '\n\n');
    text = text.replaceAll(RegExp(r'<[^>]*>'), '');
    text = text
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&amp;', '&')
        .replaceAll('&quot;', '"');
    text = text.replaceAll(RegExp(r'[ \t]+'), ' ');
    text = text.replaceAll(RegExp(r'\n{3,}'), '\n\n');
    return text.trim();
  }

  static String _labelCase(String value) {
    final lower = value.replaceAll(RegExp(r':+$'), '').toLowerCase();
    return lower.isEmpty
        ? value
        : '${lower[0].toUpperCase()}${lower.substring(1)}';
  }

  static List<String> _sectionLinesAfterMarker(
    List<String> lines,
    String remainder,
  ) {
    final result = <String>[];
    final cleanRemainder = remainder.trim();
    if (cleanRemainder.isNotEmpty) result.add(cleanRemainder);
    result.addAll(lines.skip(1));
    return result;
  }

  static _StanzaMarker? _stanzaMarker(String value) {
    final match = RegExp(r'^(\d+)[\.\)]?\s*(.*)$').firstMatch(value.trim());
    if (match == null) return null;
    return _StanzaMarker(
      number: match.group(1) ?? '',
      remainder: match.group(2)?.trim() ?? '',
    );
  }

  static _ChorusMarker? _chorusMarker(String value) {
    final match = RegExp(
      r'^(chorus|refrain)\s*:?\s*(.*)$',
      caseSensitive: false,
    ).firstMatch(value.trim());
    if (match == null) return null;
    return _ChorusMarker(
      label: match.group(1) ?? 'Chorus',
      remainder: match.group(2)?.trim() ?? '',
    );
  }
}

class _StanzaMarker {
  final String number;
  final String remainder;

  const _StanzaMarker({required this.number, required this.remainder});
}

class _ChorusMarker {
  final String label;
  final String remainder;

  const _ChorusMarker({required this.label, required this.remainder});
}

String _hymnEditKey(HymnLanguage language, int hymnId) =>
    'hymn_edit_${language.name}_$hymnId';

const String hymnFavoritesPreferencePrefix = 'hymn_favorites_';
const String defaultHymnCollectionName = 'Favourites';

String _hymnCollectionsKey(HymnLanguage language) =>
    '$hymnFavoritesPreferencePrefix${language.name}_collections';

final hymnCollectionsRefreshProvider = StateProvider<int>((ref) => 0);

final hymnCollectionsProvider = FutureProvider<Map<String, List<int>>>((
  ref,
) async {
  ref.watch(hymnCollectionsRefreshProvider);
  final language = ref.watch(hymnLanguageProvider);
  return loadHymnCollections(language);
});

Future<Map<String, List<int>>> loadHymnCollections(
  HymnLanguage language,
) async {
  final prefs = await SharedPreferences.getInstance();
  final raw = prefs.getString(_hymnCollectionsKey(language));
  if (raw == null || raw.trim().isEmpty) return const {};

  try {
    final decoded = jsonDecode(raw);
    if (decoded is! Map) return const {};
    final result = <String, List<int>>{};
    for (final entry in decoded.entries) {
      final name = entry.key.toString().trim();
      if (name.isEmpty || entry.value is! List) continue;
      final ids =
          (entry.value as List)
              .map((value) => int.tryParse(value.toString()))
              .whereType<int>()
              .where((id) => id > 0)
              .toSet()
              .toList()
            ..sort();
      result[name] = ids;
    }
    return result;
  } catch (_) {
    return const {};
  }
}

Future<void> saveHymnCollections(
  HymnLanguage language,
  Map<String, List<int>> collections,
) async {
  final prefs = await SharedPreferences.getInstance();
  final normalized = <String, List<int>>{};
  for (final entry in collections.entries) {
    final name = entry.key.trim();
    if (name.isEmpty) continue;
    final ids = entry.value.where((id) => id > 0).toSet().toList()..sort();
    normalized[name] = ids;
  }
  await prefs.setString(_hymnCollectionsKey(language), jsonEncode(normalized));
}

Future<void> toggleHymnInCollection({
  required HymnLanguage language,
  required int hymnId,
  String collectionName = defaultHymnCollectionName,
}) async {
  final collections = Map<String, List<int>>.from(
    await loadHymnCollections(language),
  );
  final name = collectionName.trim().isEmpty
      ? defaultHymnCollectionName
      : collectionName.trim();
  final ids = collections[name]?.toSet() ?? <int>{};
  if (ids.contains(hymnId)) {
    ids.remove(hymnId);
  } else {
    ids.add(hymnId);
  }
  if (ids.isEmpty) {
    collections.remove(name);
  } else {
    collections[name] = ids.toList()..sort();
  }
  await saveHymnCollections(language, collections);
}

Future<void> addHymnCollection({
  required HymnLanguage language,
  required String collectionName,
}) async {
  final name = collectionName.trim();
  if (name.isEmpty) return;
  final collections = Map<String, List<int>>.from(
    await loadHymnCollections(language),
  );
  collections.putIfAbsent(name, () => <int>[]);
  await saveHymnCollections(language, collections);
}

Future<void> saveHymnUserEdit({
  required HymnLanguage language,
  required Hymn hymn,
  required String title,
  required String lyrics,
}) async {
  final prefs = await SharedPreferences.getInstance();
  final payload = jsonEncode({
    'title': Hymn.cleanTitle(title),
    'lyrics': lyrics.trim(),
    'topic': hymn.topic,
    'updatedAt': DateTime.now().toIso8601String(),
  });
  await prefs.setString(_hymnEditKey(language, hymn.id), payload);
}

Future<void> clearHymnUserEdit(HymnLanguage language, int hymnId) async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.remove(_hymnEditKey(language, hymnId));
}

// --- AUDIO STATE MODEL ---
class AudioState {
  final Hymn? currentHymn;
  final bool isPlaying;
  final Duration position;
  final Duration duration;

  AudioState({
    this.currentHymn,
    this.isPlaying = false,
    this.position = Duration.zero,
    this.duration = Duration.zero,
  });

  AudioState copyWith({
    Hymn? currentHymn,
    bool? isPlaying,
    Duration? position,
    Duration? duration,
  }) {
    return AudioState(
      currentHymn: currentHymn ?? this.currentHymn,
      isPlaying: isPlaying ?? this.isPlaying,
      position: position ?? this.position,
      duration: duration ?? this.duration,
    );
  }
}

// --- 1. STATE PROVIDERS ---
final hymnLanguageProvider = StateProvider<HymnLanguage>(
  (ref) => HymnLanguage.english,
);
final hymnSearchProvider = StateProvider<String>((ref) => "");
final hymnSortModeProvider = StateProvider<String>((ref) => 'Numerical');
final hymnTopicFilterProvider = StateProvider<String>((ref) => 'All');
final hymnFontSizeProvider = StateProvider<double>((ref) => 18.0);

// --- 2. BASE DATA PROVIDER ---
final allHymnsProvider = FutureProvider<List<Hymn>>((ref) async {
  final selectedLanguage = ref.watch(hymnLanguageProvider);

  try {
    final List<dynamic> data = await _loadHymnData(selectedLanguage);
    unawaited(
      _refreshHymnCorrections(selectedLanguage).then((didUpdate) {
        if (didUpdate) ref.invalidateSelf();
      }),
    );
    final hymns = data.map((json) => Hymn.fromJson(json)).toList();
    final prefs = await SharedPreferences.getInstance();

    return hymns.map((hymn) {
      final edit = prefs.getString(_hymnEditKey(selectedLanguage, hymn.id));
      if (edit == null || edit.trim().isEmpty) return hymn;

      try {
        final decoded = jsonDecode(edit);
        if (decoded is! Map) return hymn;
        final title = Hymn.cleanTitle(
          decoded['title']?.toString() ?? hymn.title,
        );
        final lyrics = decoded['lyrics']?.toString() ?? hymn.htmlContent;
        final plain = Hymn._stripHtml(lyrics);
        return hymn.copyWith(
          title: title,
          lyrics: plain,
          htmlContent: lyrics,
          topic: decoded['topic']?.toString() ?? hymn.topic,
        );
      } catch (_) {
        return hymn;
      }
    }).toList();
  } catch (e) {
    debugPrint("Error loading ${selectedLanguage.label}: $e");
    return [];
  }
});

String _hymnCorrectionDataKey(HymnLanguage language) =>
    'hymn_corrections_${language.name}_data';

String _hymnCorrectionHashKey(HymnLanguage language) =>
    'hymn_corrections_${language.name}_hash';

Future<List<dynamic>> _loadHymnData(HymnLanguage language) async {
  final prefs = await SharedPreferences.getInstance();
  final cachedCorrection = prefs.getString(_hymnCorrectionDataKey(language));
  if (cachedCorrection != null && cachedCorrection.trim().isNotEmpty) {
    try {
      final decoded = jsonDecode(cachedCorrection);
      if (decoded is List) return decoded;
    } catch (_) {
      await prefs.remove(_hymnCorrectionDataKey(language));
      await prefs.remove(_hymnCorrectionHashKey(language));
    }
  }

  final String response = await rootBundle.loadString(language.assetPath);
  final decoded = jsonDecode(response);
  return decoded is List ? decoded : const [];
}

Future<bool> _refreshHymnCorrections(HymnLanguage language) async {
  try {
    final prefs = await SharedPreferences.getInstance();
    final storage = FirebaseStorage.instance;
    final basePath = 'hymns/${language.name}';

    final manifestBytes = await storage
        .ref('$basePath/manifest.json')
        .getData(64 * 1024);
    if (manifestBytes == null || manifestBytes.isEmpty) return false;

    final manifest = jsonDecode(utf8.decode(manifestBytes));
    if (manifest is! Map) return false;

    final remoteHash =
        (manifest['hash'] ?? manifest['versionHash'] ?? manifest['version'])
            ?.toString()
            .trim();
    if (remoteHash == null || remoteHash.isEmpty) return false;
    if (prefs.getString(_hymnCorrectionHashKey(language)) == remoteHash) {
      return false;
    }

    final dataPath = manifest['dataPath']?.toString().trim().replaceAll(
      RegExp(r'^/+'),
      '',
    );
    final remoteDataPath = dataPath == null || dataPath.isEmpty
        ? '$basePath/data.json'
        : dataPath;
    final dataBytes = await storage
        .ref(remoteDataPath)
        .getData(10 * 1024 * 1024);
    if (dataBytes == null || dataBytes.isEmpty) return false;

    final rawData = utf8.decode(dataBytes);
    final decoded = jsonDecode(rawData);
    if (decoded is! List) return false;

    await prefs.setString(_hymnCorrectionDataKey(language), rawData);
    await prefs.setString(_hymnCorrectionHashKey(language), remoteHash);
    return true;
  } catch (_) {
    return false;
  }
}

final dailyHymnProvider = FutureProvider<Hymn?>((ref) async {
  final hymns = await ref.watch(allHymnsProvider.future);
  if (hymns.isEmpty) return null;

  // Favor well-known hymns that commonly have bundled MIDI, then fall back to
  // a deterministic daily pick if the current language does not contain one.
  const preferredIds = <int>[
    1,
    4,
    10,
    12,
    15,
    86,
    100,
    108,
    109,
    183,
    229,
    245,
    249,
    272,
    290,
    309,
    334,
    341,
    422,
    478,
    483,
    499,
    516,
    528,
    547,
    590,
    608,
    618,
    620,
  ];

  final now = DateTime.now();
  final dayOfYear = now.difference(DateTime(now.year)).inDays + 1;
  final targetId = preferredIds[(dayOfYear - 1) % preferredIds.length];

  for (final offset in List<int>.generate(preferredIds.length, (i) => i)) {
    final candidateId =
        preferredIds[(preferredIds.indexOf(targetId) + offset) %
            preferredIds.length];
    for (final hymn in hymns) {
      if (hymn.id == candidateId) return hymn;
    }
  }

  return hymns[(dayOfYear - 1) % hymns.length];
});

// --- 3. LOGIC PROVIDER ---
final filteredHymnsProvider = Provider<AsyncValue<List<Hymn>>>((ref) {
  final allHymnsAsync = ref.watch(allHymnsProvider);
  final search = ref.watch(hymnSearchProvider).toLowerCase();
  final sortMode = ref.watch(hymnSortModeProvider);
  final collections = ref.watch(hymnCollectionsProvider).valueOrNull;

  return allHymnsAsync.whenData((hymns) {
    final favoriteIds =
        collections?.values.expand((ids) => ids).toSet() ?? const <int>{};

    List<Hymn> filtered = hymns.where((h) {
      if (sortMode == 'Favourites' && !favoriteIds.contains(h.id)) {
        return false;
      }
      return h.id.toString().contains(search) ||
          h.title.toLowerCase().contains(search) ||
          h.lyrics.toLowerCase().contains(search);
    }).toList();

    if (RegExp(r'^\d+$').hasMatch(search)) {
      final target = int.tryParse(search);
      filtered.sort((a, b) {
        if (target != null && a.id == target) return -1;
        if (target != null && b.id == target) return 1;
        return a.id.compareTo(b.id);
      });
    } else if (sortMode == 'Alphabet') {
      filtered.sort((a, b) => a.title.compareTo(b.title));
    } else if (sortMode == 'Numerical') {
      filtered.sort((a, b) => a.id.compareTo(b.id));
    } else if (sortMode == 'Topics') {
      filtered.sort((a, b) {
        int topicComp = a.topic.compareTo(b.topic);
        if (topicComp != 0) return topicComp;
        return a.id.compareTo(b.id);
      });
    }

    return filtered;
  });
});

// --- 4. HARDWARE PROVIDER ---
final keepScreenOnProvider = StateProvider<bool>((ref) {
  // ignore: deprecated_member_use
  ref.listenSelf((previous, next) {
    if (next) {
      WakelockPlus.enable();
    } else {
      WakelockPlus.disable();
    }
  });
  return false;
});

// --- 5. AUDIO PLAYER PROVIDER ---
final audioProvider = StateNotifierProvider<AudioNotifier, AudioState>((ref) {
  // We pass 'ref' to the notifier so it can check the current language
  return AudioNotifier(ref);
});

class AudioNotifier extends StateNotifier<AudioState> {
  final Ref ref; // ✅ Access to read other providers
  final HymnAudioHandler _audioHandler = hymnAudioHandler;
  final List<StreamSubscription<dynamic>> _subscriptions = [];

  // MIDI MAPPING LOGIC
  final Map<HymnLanguage, Map<int, String>> _midiFilesByLanguage = {
    HymnLanguage.english: <int, String>{},
    HymnLanguage.swahili: <int, String>{},
    HymnLanguage.luo: <int, String>{},
  };
  final Map<HymnLanguage, Map<int, int>> _explicitIdMapByLanguage = {
    HymnLanguage.swahili: <int, int>{},
    HymnLanguage.luo: <int, int>{},
  };
  final Map<HymnLanguage, Map<int, String>> _explicitPathMapByLanguage = {
    HymnLanguage.swahili: <int, String>{},
    HymnLanguage.luo: <int, String>{},
  };
  final Map<String, String> _allMidiByPathKey = <String, String>{};
  bool _isMapLoaded = false;

  AudioNotifier(this.ref) : super(AudioState()) {
    _initListeners();
    // Don't load immediately; load when first needed to save resources
  }

  void _initListeners() {
    _subscriptions.add(
      _audioHandler.positionStream.listen((p) {
        if (mounted) state = state.copyWith(position: p);
      }),
    );
    _subscriptions.add(
      _audioHandler.durationStream.listen((d) {
        if (mounted) state = state.copyWith(duration: d);
      }),
    );
    _subscriptions.add(
      _audioHandler.playingStream.listen((isPlaying) {
        if (!mounted) return;
        state = state.copyWith(isPlaying: isPlaying);
      }),
    );
    _subscriptions.add(
      _audioHandler.stoppedStream.listen((isStopped) {
        if (!mounted || !isStopped) return;
        state = AudioState();
      }),
    );
    _subscriptions.add(
      _audioHandler.completedStream.listen((isCompleted) {
        if (!mounted || !isCompleted) return;
        state = state.copyWith(isPlaying: false, position: Duration.zero);
      }),
    );
  }

  HymnLanguage _detectMidiLanguage(String fullPath, String fileNameUpper) {
    final lowerPath = fullPath.toLowerCase();
    if (lowerPath.contains('/sw/') ||
        lowerPath.contains('/swahili/') ||
        fileNameUpper.startsWith('SWH')) {
      return HymnLanguage.swahili;
    }
    if (lowerPath.contains('/lu/') ||
        lowerPath.contains('/luo/') ||
        lowerPath.contains('/dholuo/') ||
        fileNameUpper.startsWith('LUH')) {
      return HymnLanguage.luo;
    }
    return HymnLanguage.english;
  }

  int? _extractHymnIdFromFileName(String fileName) {
    final upper = fileName.toUpperCase();

    final prefixed = RegExp(
      r'(?:SAH|SWH|LUH)[-_ ]*0*(\d{1,3})',
    ).firstMatch(upper);
    if (prefixed != null) {
      return int.tryParse(prefixed.group(1) ?? '');
    }

    final leading = RegExp(r'^0*(\d{1,3})').firstMatch(upper);
    if (leading != null) {
      return int.tryParse(leading.group(1) ?? '');
    }

    return null;
  }

  HymnLanguage? _languageFromMappingKey(String keyRaw) {
    final key = keyRaw.trim().toLowerCase();
    if (key == 'sw' || key == 'swahili' || key == 'kiswahili') {
      return HymnLanguage.swahili;
    }
    if (key == 'lu' || key == 'luo' || key == 'dholuo') {
      return HymnLanguage.luo;
    }
    if (key == 'en' || key == 'english') {
      return HymnLanguage.english;
    }
    return null;
  }

  Future<void> _loadExplicitMidiMapIfAvailable() async {
    try {
      final raw = await rootBundle.loadString('assets/data/hymn_midi_map.json');
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return;

      for (final entry in decoded.entries) {
        final language = _languageFromMappingKey(entry.key.toString());
        if (language == null || language == HymnLanguage.english) continue;
        if (entry.value is! Map) continue;

        final map = Map<String, dynamic>.from(entry.value as Map);
        final idMap = _explicitIdMapByLanguage.putIfAbsent(
          language,
          () => <int, int>{},
        );
        final pathMap = _explicitPathMapByLanguage.putIfAbsent(
          language,
          () => <int, String>{},
        );

        for (final e in map.entries) {
          final int? hymnId = int.tryParse(e.key.toString());
          if (hymnId == null || hymnId <= 0) continue;

          final value = e.value;
          if (value is int) {
            idMap[hymnId] = value;
            continue;
          }
          if (value is String) {
            final trimmed = value.trim();
            if (trimmed.isEmpty) continue;
            final mappedId = int.tryParse(trimmed);
            if (mappedId != null && mappedId > 0) {
              idMap[hymnId] = mappedId;
            } else {
              pathMap[hymnId] = trimmed;
            }
          }
        }
      }
    } catch (_) {
      // Optional mapping file: absence should not break the app.
    }
  }

  // ✅ NEW: Uses AssetManifest class (Fixes the "Unable to load asset" error)
  Future<void> _loadMidiFiles() async {
    try {
      // Modern way to load assets in newer Flutter versions
      final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
      final assets = manifest.listAssets();

      // Filter for files inside assets/midi/
      final midiPaths = assets
          .where(
            (path) =>
                path.startsWith('assets/midi/') &&
                path.toLowerCase().endsWith('.mid'),
          )
          .toList();

      for (var path in midiPaths) {
        final fileName = path.split('/').last; // e.g. SAH001_Title.MID
        _allMidiByPathKey[path.toLowerCase()] = path;
        _allMidiByPathKey[fileName.toLowerCase()] = path;

        final hymnId = _extractHymnIdFromFileName(fileName);
        if (hymnId == null || hymnId <= 0) continue;

        final language = _detectMidiLanguage(path, fileName.toUpperCase());
        final map = _midiFilesByLanguage.putIfAbsent(
          language,
          () => <int, String>{},
        );
        map.putIfAbsent(hymnId, () => path);
      }

      await _loadExplicitMidiMapIfAvailable();
      _isMapLoaded = true;
      final enCount = _midiFilesByLanguage[HymnLanguage.english]?.length ?? 0;
      final swCount = _midiFilesByLanguage[HymnLanguage.swahili]?.length ?? 0;
      final luCount = _midiFilesByLanguage[HymnLanguage.luo]?.length ?? 0;
      final swMapped =
          _explicitIdMapByLanguage[HymnLanguage.swahili]?.length ?? 0;
      final luMapped = _explicitIdMapByLanguage[HymnLanguage.luo]?.length ?? 0;
      debugPrint(
        "Midi Map Loaded: English=$enCount, Swahili=$swCount, Dholuo=$luCount, "
        "explicitMap(sw=$swMapped, lu=$luMapped).",
      );
    } catch (e) {
      debugPrint("Error loading midi manifest: $e");
    }
  }

  Future<bool> playHymn(Hymn hymn) async {
    try {
      // 1. Resolve language-specific MIDI with fallback to English.
      final currentLang = ref.read(hymnLanguageProvider);

      // 2. Toggle if same hymn
      if (state.currentHymn?.id == hymn.id) {
        await togglePlay();
        return true;
      }

      // 3. Ensure Map is Loaded
      if (!_isMapLoaded) await _loadMidiFiles();

      String? fullPath;

      // 4a. Native language midi first.
      fullPath = _midiFilesByLanguage[currentLang]?[hymn.id];

      // 4b. Optional explicit path map (for mismatched numbering).
      if (fullPath == null && currentLang != HymnLanguage.english) {
        final mappedPath = _explicitPathMapByLanguage[currentLang]?[hymn.id];
        if (mappedPath != null && mappedPath.trim().isNotEmpty) {
          final normalized = mappedPath.trim();
          fullPath =
              _allMidiByPathKey[normalized.toLowerCase()] ??
              _allMidiByPathKey[normalized.split('/').last.toLowerCase()];
        }
      }

      // 4c. Optional explicit ID map to another midi index (typically English SAH id).
      if (fullPath == null && currentLang != HymnLanguage.english) {
        final mappedId = _explicitIdMapByLanguage[currentLang]?[hymn.id];
        if (mappedId != null && mappedId > 0) {
          fullPath = _midiFilesByLanguage[currentLang]?[mappedId];
          fullPath ??= _midiFilesByLanguage[HymnLanguage.english]?[mappedId];
        }
      }

      // 4d. English uses direct id map only.
      if (fullPath == null && currentLang == HymnLanguage.english) {
        fullPath = _midiFilesByLanguage[HymnLanguage.english]?[hymn.id];
      }

      if (fullPath == null) {
        debugPrint(
          "EXCEPTION: Audio missing for Hymn #${hymn.id} (${currentLang.label}); "
          "add a language midi file or hymn_midi_map.json mapping.",
        );
        return false;
      }

      // 5. Play using audioplayers because it handles the bundled MIDI assets
      // reliably on Android devices. Some media-session backends do not support
      // .mid files, which caused hymns to stop playing.
      if (fullPath.startsWith('assets/')) {
        fullPath = fullPath.substring('assets/'.length);
      }
      await _audioHandler.playAsset(
        assetPath: fullPath,
        hymnNumber: hymn.id.toString(),
        title: Hymn.cleanTitle(hymn.title),
      );

      state = state.copyWith(currentHymn: hymn, isPlaying: true);
      return true; // Success!
    } catch (e) {
      debugPrint("Error playing audio: $e");
      return false;
    }
  }

  Future<void> togglePlay() async {
    if (state.currentHymn == null) return;
    state.isPlaying ? await _audioHandler.pause() : await _audioHandler.play();
  }

  Future<void> stop() async {
    await _audioHandler.stop();
    // Setting currentHymn to null hides the MiniPlayer
    state = AudioState();
  }

  @override
  void dispose() {
    for (final subscription in _subscriptions) {
      subscription.cancel();
    }
    super.dispose();
  }
}
