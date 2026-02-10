import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

// --- API SERVICE IMPORTS ---
import '../services/api_service.dart';
import '../services/youth_api_service.dart'; 
import '../models/quarterly.dart';
import '../models/lesson_content.dart' as reader;
import '../models/lesson.dart';

// --- API SERVICE PROVIDERS ---
final apiProvider = Provider((ref) => ApiService());
final youthApiProvider = Provider((ref) => YouthApiService()); 

// ============================================================================
// ✅ MAIN QUARTERLIES LIST (Adult, Youth, Children)
// ============================================================================
final quarterlyListProvider = FutureProvider<List<Quarterly>>((ref) async {
  final api = ref.watch(apiProvider);
  return api.getQuarterlies('en');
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
// ✅ LESSON CONTENT PROVIDER (The Smart Router)
// ============================================================================
final lessonContentProvider = FutureProvider.autoDispose
    .family<reader.LessonContent, String>((ref, lessonIndex) async {
  final apiService = ref.watch(apiProvider);
  final youthApiService = ref.watch(youthApiProvider); 

  ref.keepAlive(); 

  try {
    debugPrint("📡 Requesting content for: $lessonIndex");

    reader.LessonContent content;

    // ✅ LOGIC: Detect if this is a "Special" lesson type
    // We convert to LowerCase to ensure we don't miss anything due to capitalization.
    final id = lessonIndex.toLowerCase();

    bool isSpecialType = 
        // 1. ALIVE IN JESUS (All variants)
        id.contains('alive-in-jesus') ||
        id.contains('aij') ||  // Catches zaij, yaij, etc.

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
        id.contains('-kg') || // Common typo variant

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

    // Validation check
    if ((content.days?.isEmpty ?? true) && (content.content?.isEmpty ?? true) && (content.pdf?.isEmpty ?? true)) {
      debugPrint("⚠️ Warning: Lesson content loaded but seems empty (No days, no text, no PDF).");
    }

    return content;
  } catch (e, stack) {
    debugPrint("❌ Provider Error for $lessonIndex: $e");

    if (e.toString().contains("empty") ||
        e.toString().contains("404") ||
        e.toString().contains("500")) {
      throw Exception(
        "The study material for this date ($lessonIndex) is not yet available.",
      );
    }
    throw Exception(
      "Failed to load study content. Please check your internet connection.",
    );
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