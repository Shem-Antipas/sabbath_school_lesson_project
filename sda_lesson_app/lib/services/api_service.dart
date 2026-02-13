import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sda_lesson_app/models/quarterly.dart';
import 'package:sda_lesson_app/models/lesson.dart';
import 'package:sda_lesson_app/models/lesson_content.dart';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'dart:developer'; 

final apiProvider = Provider((ref) => ApiService());

class ApiService {
  final Dio _dio = Dio();
  
  // 1. URLS - V2 API (Supports Alive in Jesus)
  static const String _localProxy = 'http://127.0.0.1:8787';
  static const String _publicApi = 'https://sabbath-school.adventech.io/api/v2'; 

  // 2. DYNAMIC BASE URL
  String get baseUrl {
    if (kIsWeb) return _localProxy;
    if (Platform.isAndroid || Platform.isIOS) return _publicApi;
    return _localProxy;
  }

  Map<String, String> get _headers => {'Content-Type': 'application/json'};

  // 3. GET QUARTERLIES
  Future<List<Quarterly>> getQuarterlies(String lang) async {
    try {
      String url = (baseUrl == _publicApi) 
          ? '$baseUrl/$lang/quarterlies/index.json' 
          : '$baseUrl/quarterlies/$lang';
          
      log("📡 Fetching Quarterlies from: $url");
      
      final response = await _dio.get(url);
      var rawData = response.data;

      if (rawData is String) {
        rawData = json.decode(rawData);
      }

      List<dynamic> listData = [];

      if (rawData is Map && rawData.containsKey('quarterlies')) {
        listData = rawData['quarterlies'];
      } else if (rawData is List) {
        listData = rawData;
      }

      return listData.map((e) => Quarterly.fromJson(e)).toList();
    } catch (e) {
      log("❌ Error fetching quarterlies: $e");
      throw Exception('Failed to fetch quarterlies: $e');
    }
  }

  // 4. FETCH LESSONS
  Future<List<Lesson>> fetchLessons(String quarterlyId, {String language = 'en'}) async {
    try {
      // 1. CLEAN THE ID (Adapted from your original code)
      // Extracts "2025-01" from strings like "en/2025-01" or "sw-2025-01"
      String cleanId = quarterlyId.contains('/') ? quarterlyId.split('/').last : quarterlyId;

      // Remove the specific language prefix if present (e.g., "sw-" or "en-")
      if (cleanId.startsWith('$language-')) {
        cleanId = cleanId.substring(language.length + 1); // +1 removes the dash
      } 
      // Safety: Always remove "en-" if it lingers (common in data)
      else if (cleanId.startsWith('en-')) {
        cleanId = cleanId.substring(3);
      }
      
      // 2. BUILD URL (Using your original 'index.json' pattern)
      // Old: .../en/quarterlies/$cleanId/index.json
      // New: .../$language/quarterlies/$cleanId/index.json
      final String url = "https://sabbath-school.adventech.io/api/v1/$language/quarterlies/$cleanId/index.json";
      
      debugPrint("📡 Fetching lessons from: $url");

      final response = await http.get(Uri.parse(url));

      // 3. CHECK FOR HTML ERROR (The "Safety Shield")
      if (response.body.trim().startsWith('<')) {
        debugPrint("❌ Received HTML instead of JSON. Language '$language' might be missing.");
        
        // Auto-fallback to English if Swahili fails
        if (language != 'en') {
           debugPrint("🔄 Falling back to English...");
           return fetchLessons(quarterlyId, language: 'en');
        }
        throw Exception("Invalid content format.");
      }

      if (response.statusCode == 200) {
        var rawData = json.decode(response.body);
        Map<String, dynamic> data = Map<String, dynamic>.from(rawData);

        // Map the 'lessons' list just like your original code did
        return (data['lessons'] as List? ?? []).map((json) => Lesson.fromJson(json)).toList();
      } else {
        throw Exception('Failed to load lessons');
      }
    } catch (e) {
      debugPrint("❌ Error: $e");
      rethrow;
    }
  }

  // 5. FETCH QUARTERLY DETAILS
  Future<Map<String, dynamic>?> fetchQuarterlyDetailsWithFallback(String id) async {
    final client = http.Client();
    final url = '$_publicApi/en/quarterlies/$id/index.json';

    try {
      log("📡 Fetching details: $url");
      final response = await client.get(Uri.parse(url));
      
      if (response.statusCode == 200) {
        if (response.body.trim().startsWith('<')) {
          return null; 
        }
        return json.decode(response.body) as Map<String, dynamic>;
      }
    } catch (e) {
      log("Failed to fetch details: $e");
    } finally {
      client.close();
    }
    return null;
  }

Future<LessonContent> fetchLessonContent(String index, {String language = 'en'}) async {
  // 1. THE NUCLEAR STRIKE: Force replace "en/" with the chosen "language/"
  // This takes "en/2026-01/03/01" and forces it to "sw/2026-01/03/01"
  String fixedIndex = index;
  if (index.startsWith('en/')) {
    fixedIndex = index.replaceFirst('en/', '$language/');
  } else if (!index.startsWith('$language/')) {
    // If it doesn't start with the right language, prepend it
    fixedIndex = '$language/$index';
  }

  // 2. LOG IT SO WE CAN SEE THE ATTACK
  debugPrint("🎯 FORCE OVERRIDE: Original [$index] -> Target [$fixedIndex]");

  // 3. CONSTRUCT THE URL USING THE FIXED INDEX
  // We use your original working logic: split it and build the path
  List<String> parts = fixedIndex.split('/');
  String url = "";
  const baseUrl = "https://sabbath-school.adventech.io/api/v1";

  if (parts.length >= 4) {
    // Language / Quarterly / Lesson / Day
    url = "$baseUrl/${parts[0]}/quarterlies/${parts[1]}/lessons/${parts[2]}/days/${parts[3]}/read/index.json";
  } else if (parts.length == 3) {
    // Language / Quarterly / Lesson
    url = "$baseUrl/${parts[0]}/quarterlies/${parts[1]}/lessons/${parts[2]}/index.json";
  }

  debugPrint("🚀 [ATTEMPTING URL] $url");

  try {
    var response = await http.get(Uri.parse(url));

    if (response.statusCode != 200 || response.body.trim().startsWith('<')) {
      if (language != 'en') {
        debugPrint("🔄 Swahili missing at this path, falling back to English...");
        return fetchLessonContent(index, language: 'en');
      }
      return LessonContent(days: [], title: "Content Unavailable");
    }

    return LessonContent.fromJson(json.decode(response.body));
  } catch (e) {
    return LessonContent(days: [], title: "Connection Error");
  }
}
}