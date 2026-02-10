import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'dart:convert';
import 'dart:developer';
import '../models/lesson_content.dart';
import '../models/quarterly.dart';
import '../models/lesson.dart';

// ✅ Provider definition
final youthApiProvider = Provider((ref) => YouthApiService());

class YouthApiService {
  final Dio _dio = Dio();
  // Base endpoint for the V2 API
  static const String _baseUrl = 'https://sabbath-school.adventech.io/api/v2';

  // 1. FETCH QUARTERLIES
  Future<List<Quarterly>> getQuarterlies(String lang, String type) async {
    try {
      final url = '$_baseUrl/$lang/quarterlies/index.json';
      log("👶 Fetching Youth Quarterlies: $url");

      final response = await _dio.get(url);
      var rawData = response.data;
      if (rawData is String) rawData = json.decode(rawData);

      List<dynamic> allQuarterlies = [];
      if (rawData is Map && rawData.containsKey('quarterlies')) {
        allQuarterlies = rawData['quarterlies'];
      } else if (rawData is List) {
        allQuarterlies = rawData;
      }

      return allQuarterlies
          .where((q) {
            final id = q['index'] ?? q['id'];
            return id.toString().endsWith(type);
          })
          .map((e) => Quarterly.fromJson(e))
          .toList();
    } catch (e) {
      log("❌ Error fetching youth quarterlies: $e");
      throw Exception('Failed to load $type lessons');
    }
  }

  // 2. FETCH LESSONS
  Future<List<Lesson>> fetchLessons(String quarterlyId) async {
    try {
      // Input: en/2026-01-cc
      // Target: https://sabbath-school.adventech.io/api/v2/en/quarterlies/2026-01-cc/index.json
      
      List<String> parts = quarterlyId.split('/');
      String url;
      
      // Standard V2 construction
      if (parts.length >= 2) {
         url = '$_baseUrl/${parts[0]}/quarterlies/${parts[1]}/index.json';
      } else {
         url = '$_baseUrl/$quarterlyId/index.json';
      }

      log("👶 Fetching Youth Lessons: $url");

      final response = await _dio.get(url);
      var rawData = response.data;
      if (rawData is String) rawData = json.decode(rawData);

      return (rawData['lessons'] as List? ?? [])
          .map((json) => Lesson.fromJson(json))
          .toList();
    } catch (e) {
      log("❌ Error fetching youth lessons: $e");
      rethrow;
    }
  }

  // 3. FETCH CONTENT (FIXED for provided URLs)
  Future<LessonContent> fetchLessonContent(String fullLessonId) async {
    try {
      List<String> parts = fullLessonId.split('/');
      String url;

      // ---------------------------------------------------------
      // CASE 1: Alive In Jesus (Special Handling)
      // ---------------------------------------------------------
      if (fullLessonId.contains('alive-in-jesus') || fullLessonId.contains('zaij')) {
        // v2/en/quarterlies/.../lessons/.../days/.../read/index.json
        if (parts.length >= 4) {
           url = '$_baseUrl/${parts[0]}/quarterlies/${parts[1]}/lessons/${parts[2]}/days/${parts[3]}/read/index.json';
        } else {
           // ✅ ADDED: Handle the 3-part ID (Lesson Level) for AIJ
           // This fetches the "Table of Contents" for the lesson
           url = '$_baseUrl/${parts[0]}/quarterlies/${parts[1]}/lessons/${parts[2]}/index.json';
        }
      }
      
      // ---------------------------------------------------------
      // CASE 2: Standard (Cornerstone, RTF, PowerPoints)
      // ---------------------------------------------------------
      else {
        if (parts.length >= 4) {
          url = '$_baseUrl/${parts[0]}/quarterlies/${parts[1]}/lessons/${parts[2]}/days/${parts[3]}/read/index.json';
        } else {
          // RTF hits this path: lessons/01/index.json (Returns Content)
          // Cornerstone hits this path: lessons/01/index.json (Returns Days List)
          url = '$_baseUrl/${parts[0]}/quarterlies/${parts[1]}/lessons/${parts[2]}/index.json';
        }
      }

      log("📡 Requesting Content URL: $url");
      final response = await _dio.get(url);
      return _parseResponse(response.data);

    } catch (e) {
      log("⚠️ Primary fetch failed ($e), trying fallback...");
      return _fetchFallbackContent(fullLessonId);
    }
  }

  // Helper to parse JSON safely
  LessonContent _parseResponse(dynamic data) {
    if (data is String) data = json.decode(data);
    
    final content = LessonContent.fromJson(data);
    
    // Strict validation
    bool isEmpty = (content.content?.isEmpty ?? true) && 
                   (content.days?.isEmpty ?? true) && 
                   (content.pdf?.isEmpty ?? true);

    if (isEmpty) {
       throw Exception("Empty content structure");
    }
    return content;
  }

  // 4. FALLBACK (Resource API)
  Future<LessonContent> _fetchFallbackContent(String id) async {
    try {
      final parts = id.split('/');
      if (parts.length < 3) throw Exception("Invalid ID");

      // Try replacing 'quarterlies' with 'resources'
      // This is common for miscellaneous books
      String url = '$_baseUrl/${parts[0]}/resources/${parts[1]}/${parts[2]}/index.json';
      
      log("🔄 Trying Resource API: $url");

      final response = await _dio.get(url);
      return _parseResponse(response.data);
    } catch (e) {
      return LessonContent(days: [], title: "Content Unavailable");
    }
  }
}