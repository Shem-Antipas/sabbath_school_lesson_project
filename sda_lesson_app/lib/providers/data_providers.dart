import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

// --- API SERVICE IMPORTS ---
import '../services/api_service.dart';
import '../services/youth_api_service.dart'; 
import '../models/quarterly.dart';
import '../models/lesson_content.dart' as reader;
import '../models/lesson.dart';

// --- NEW STORAGE IMPORTS ---
import '../database/db_helper.dart';
import '../services/sync_service.dart';

// --- API SERVICE PROVIDERS ---
final apiProvider = Provider((ref) => ApiService());
final youthApiProvider = Provider((ref) => YouthApiService()); 

// ============================================================================
// ✅ MAIN QUARTERLIES LIST (Combined Offline-First Logic)
// ============================================================================
final quarterlyListProvider = FutureProvider<List<Quarterly>>((ref) async {
  final api = ref.watch(apiProvider);
  final db = DBHelper();
  
  try {
    // 1. Try fetching from API
    final remoteData = await api.getQuarterlies('en');
    
    // 2. Sync to local DB and download images in background
    // Using .catchError ensures the UI remains responsive even if sync fails
    SyncService.syncToLocal(remoteData).catchError((e) {
      debugPrint("Background Sync Error: $e");
    });
    
    return remoteData;
  } catch (e) {
    debugPrint("🌐 Network failed, falling back to Local Database...");
    
    // 3. If internet fails, return the locally stored data
    final localData = await db.getStoredQuarterlies();
    
    if (localData.isEmpty) {
      throw Exception("No internet connection and no cached data found.");
    }
    return localData;
  }
});

// --- LESSON LIST (Standard - Adult/Cornerstone) ---
final lessonsProvider = FutureProvider.family<List<Lesson>, String>((
  ref,
  quarterlyId,
) async {
  final api = ref.watch(apiProvider);
  return api.fetchLessons(quarterlyId);
});

// ✅ ALIAS: So DashboardScreen can find 'lessonListProvider'
final lessonListProvider = lessonsProvider;

// ============================================================================
// ✅ LESSON CONTENT PROVIDER (The Smart Router - Fully Restored)
// ============================================================================
final lessonContentProvider = FutureProvider.autoDispose
    .family<reader.LessonContent, String>((ref, lessonIndex) async {
  final apiService = ref.watch(apiProvider);
  final youthApiService = ref.watch(youthApiProvider); 

  ref.keepAlive(); 

  try {
    debugPrint("📡 Requesting content for: $lessonIndex");

    reader.LessonContent content;
    final id = lessonIndex.toLowerCase();

    // ✅ FULL LOGIC RESTORED
    bool isSpecialType = 
        // 1. ALIVE IN JESUS (All variants)
        id.contains('alive-in-jesus') ||
        id.contains('aij') ||

        // 2. CORNERSTONE & COLLEGIATE
        id.contains('-cc') || 
        id.contains('cornerstone') ||
        id.contains('-cq') || 
        id.contains('collegiate') ||

        // 3. REAL TIME FAITH
        id.contains('-rt') || 
        id.contains('real-time') ||
        id.contains('realtime') ||

        // 4. JUNIOR & POWERPOINTS
        id.contains('-pp') ||
        id.contains('powerpoints') ||
        id.contains('-jr') || 
        id.contains('junior') ||
        id.contains('teens') ||

        // 5. PRIMARY
        id.contains('-primary') ||
        id.contains('primary') ||
        id.contains('-pr') || 

        // 6. KINDERGARTEN
        id.contains('-kd') ||
        id.contains('kindergarten') ||
        id.contains('-kg') || 

        // 7. BEGINNER
        id.contains('-bg') || 
        id.contains('beginner') ||
        id.contains('beginners') ||

        // 8. OTHERS
        id.contains('inverse') ||
        id.contains('inv');

    if (isSpecialType) {
      debugPrint("🔄 Routing to YouthApiService for specialized content ($id)...");
      content = await youthApiService.fetchLessonContent(lessonIndex);
    } else {
      debugPrint("➡️ Routing to Standard ApiService ($id)...");
      content = await apiService.fetchLessonContent(lessonIndex);
    }

    if ((content.days?.isEmpty ?? true) && (content.content?.isEmpty ?? true) && (content.pdf?.isEmpty ?? true)) {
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
final aliveInJesusDetailsProvider = FutureProvider.family<Map<String, dynamic>?, String>((ref, id) async {
  final api = ref.watch(apiProvider);
  return api.fetchQuarterlyDetailsWithFallback(id);
});