import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

// --- API SERVICE IMPORTS ---
import '../services/api_service.dart';
import '../services/youth_api_service.dart';
import '../models/quarterly.dart';
import '../models/lesson_content.dart' as reader;
import '../models/lesson.dart';

// --- NEW STORAGE IMPORTS ---
import '../Database/db_helper.dart';
import '../services/sync_service.dart';

// --- API SERVICE PROVIDERS ---
final apiProvider = Provider((ref) => ApiService());
final youthApiProvider = Provider((ref) => YouthApiService());

// ============================================================================
// ✅ 1. NEW: LANGUAGE PROVIDER (State Management)
// ============================================================================
// This holds the current language ('en' or 'sw').
// Defaults to 'en'.
final languageProvider = StateProvider<String>((ref) => 'en');

// ============================================================================
// ✅ MAIN QUARTERLIES LIST (Combined Offline-First Logic)
// ============================================================================
final quarterlyListProvider = FutureProvider<List<Quarterly>>((ref) async {
  final api = ref.watch(apiProvider);
  final db = DBHelper();

  // ✅ 2. WATCH THE LANGUAGE
  // By watching 'languageProvider', this FutureProvider will automatically
  // RESTART and fetch new data whenever the language changes.
  final lang = ref.watch(languageProvider);

  try {
    debugPrint("🔄 Fetching Quarterlies for language: $lang");

    // 1. Try fetching from API using the selected language
    // We pass 'lang' dynamically instead of hardcoding 'en'
    final remoteData = await api.getQuarterlies(lang);

    // 2. Sync to local DB and download images in background
    // Using .catchError ensures the UI remains responsive even if sync fails
    SyncService.syncToLocal(remoteData, language: lang).catchError((e) {
      debugPrint("Background Sync Error: $e");
    });

    return remoteData;
  } catch (e) {
    debugPrint("🌐 Network failed, falling back to Local Database...");

    // 3. If internet fails, return the locally stored data
    final localData = await db.getStoredQuarterlies(language: lang);

    if (localData.isEmpty) {
      throw Exception("No internet connection and no cached data found.");
    }
    return localData;
  }
});

final quarterliesByGroupProvider =
    FutureProvider.family<List<Quarterly>, String>((ref, group) async {
      final api = ref.watch(apiProvider);
      final lang = ref.watch(languageProvider);
      return api.getQuarterliesByGroup(lang, group);
    });

final aliveInJesusResourcesProvider = FutureProvider<List<Quarterly>>((
  ref,
) async {
  final api = ref.watch(apiProvider);
  final lang = ref.watch(languageProvider);
  return api.getAliveInJesusResources(lang);
});

final recentAliveInJesusQuarterliesProvider = FutureProvider<List<Quarterly>>((
  ref,
) async {
  final api = ref.watch(apiProvider);
  final lang = ref.watch(languageProvider);
  return api.discoverRecentAliveInJesusQuarterlies(lang);
});

final babiesSiblingsProvider = FutureProvider.family<List<Quarterly>, String>((
  ref,
  seedQuarterlyId,
) async {
  final api = ref.watch(apiProvider);
  return api.discoverBabiesSiblingQuarterlies(seedQuarterlyId);
});

// --- LESSON LIST (Standard - Adult/Cornerstone) ---
final lessonsProvider = FutureProvider.family<List<Lesson>, String>((
  ref,
  quarterlyId,
) async {
  final api = ref.watch(apiProvider);
  final youthApi = ref.watch(youthApiProvider);

  // ✅ 1. WATCH LANGUAGE
  // Get the current language ('en' or 'sw')
  final lang = ref.watch(languageProvider);

  final id = quarterlyId.toLowerCase();
  final isSpecialType =
      id.contains('alive-in-jesus') ||
      id.contains('aij') ||
      id.contains('-cc') ||
      id.contains('cornerstone') ||
      id.contains('-rt') ||
      id.contains('real-time') ||
      id.contains('realtime') ||
      id.contains('rtf') ||
      id.contains('-pp') ||
      id.contains('powerpoints') ||
      id.contains('-jr') ||
      id.contains('junior') ||
      id.contains('-primary') ||
      id.contains('primary') ||
      id.contains('-pr') ||
      id.contains('-kd') ||
      id.contains('kindergarten') ||
      id.contains('-kg') ||
      id.contains('-bg') ||
      id.contains('beginner') ||
      id.contains('beginners') ||
      id.contains('-bb') ||
      id.contains('babies') ||
      id.contains('baby') ||
      id.contains('yaq') ||
      id.contains('teacher-guide');

  if (isSpecialType) {
    // YouthApiService expects "<lang>/<quarterly-id>"
    String normalizedId = quarterlyId;
    if (normalizedId.contains('/')) {
      final parts = normalizedId.split('/');
      normalizedId = "$lang/${parts.last}";
    } else {
      normalizedId = "$lang/$normalizedId";
    }
    return youthApi.fetchLessons(normalizedId);
  }

  // ✅ Standard adult / inverse / easy reading route
  return api.fetchLessons(quarterlyId, language: lang);
});

// ✅ ALIAS: So DashboardScreen can find 'lessonListProvider'
final lessonListProvider = lessonsProvider;

// ============================================================================
final lessonContentProvider = FutureProvider.autoDispose
    .family<reader.LessonContent, String>((ref, lessonIndex) async {
      final apiService = ref.watch(apiProvider);
      final youthApiService = ref.watch(youthApiProvider);

      // ✅ 1. WATCH LANGUAGE
      final lang = ref.watch(languageProvider);

      ref.keepAlive();

      try {
        debugPrint("📡 Requesting content for: $lessonIndex (Lang: $lang)");

        reader.LessonContent content; // ✅ FIXED: Added 'reader.' prefix
        final id = lessonIndex.toLowerCase();

        // ✅ 2. DEFINE 'isSpecialType'
        bool isSpecialType =
            id.contains('alive-in-jesus') ||
            id.contains('aij') ||
            id.contains('-cc') ||
            id.contains('cornerstone') ||
            id.contains('-cq') ||
            id.contains('collegiate') ||
            id.contains('-rt') ||
            id.contains('real-time') ||
            id.contains('realtime') ||
            id.contains('-pp') ||
            id.contains('powerpoints') ||
            id.contains('-jr') ||
            id.contains('junior') ||
            id.contains('teens') ||
            id.contains('-primary') ||
            id.contains('primary') ||
            id.contains('-pr') ||
            id.contains('-kd') ||
            id.contains('kindergarten') ||
            id.contains('-kg') ||
            id.contains('-bg') ||
            id.contains('beginner') ||
            id.contains('beginners') ||
            id.contains('inverse') ||
            id.contains('inv');

        // ✅ 3. ROUTING LOGIC
        if (isSpecialType) {
          debugPrint("🔄 Routing to YouthApiService ($id)...");
          content = await youthApiService.fetchLessonContent(lessonIndex);
        } else {
          debugPrint("➡️ Routing to Standard ApiService ($id)...");

          // ✅ 4. PASS LANGUAGE
          content = await apiService.fetchLessonContent(
            lessonIndex,
            language: lang,
          );
        }

        if ((content.days?.isEmpty ?? true) &&
            (content.content?.isEmpty ?? true) &&
            (content.pdf?.isEmpty ?? true)) {
          debugPrint("⚠️ Warning: Lesson content loaded but seems empty.");
        }

        return content;
      } catch (e) {
        debugPrint("❌ Provider Error for $lessonIndex: $e");
        if (e.toString().contains("404") || e.toString().contains("500")) {
          throw Exception("Study material for this date is not yet available.");
        }
        throw Exception("Failed to load study content. Check your connection.");
      }
    });
final navIndexProvider = StateProvider<int>((ref) => 0);

// ============================================================================
// ✅ ALIVE IN JESUS: DETAILS PROVIDER
// ============================================================================
final aliveInJesusDetailsProvider =
    FutureProvider.family<Map<String, dynamic>?, String>((ref, id) async {
      final api = ref.watch(apiProvider);
      return api.fetchQuarterlyDetailsWithFallback(id);
    });
