import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:flutter/material.dart';
class EgwApiService {
  // 🔑 1. CREDENTIALS
  static const String _clientId = '7ggQQELwFANXUdXUaXsNCGA4GVtLvgiD';
  static const String _clientSecret = 'bJvrvszA1RcWUsAnzV9DUyLDc4k5Qw2ohBUYb4zx2Desk7Z1sSQkLv4MrnY58Gav5Cwq7M4hn2ExVsacbrZtFsNLWc8EuT2P';

  // 🌐 2. ENDPOINTS
  static const String _authUrl = "https://cpanel.egwwritings.org/connect/token";
  static const String _baseUrl = "https://a.egwwritings.org";

  // 📚 3. ALLOWLIST (The only books we want to see)
  static const List<String> _libraryBookCodes = [
    'SC', // Steps to Christ
    'DA', // The Desire of Ages
    'GC', // The Great Controversy
    'PP', // Patriarchs & Prophets
    'AA', // The Acts of Apostles
    'AH', // The Adventist Home
    'CSA', // A Call To Stand Apart
    'CME', // A Call to Medical Evangelism
    'CG', // Child Guidance
    'CE', // Christian Education
    'CIS', // Christ in His Sanctuary
    'CET', // Christian Experience And Teachings
    'CL', // Christian Leadership
    'COL', // Christ's Object Lessons
    'CCh', // Counsels For the Church
    'CDF', // Counsels on Diet and Foods
    'MH', // The Ministry of Healing
    'CS', // Counsels on Stewardship
    'MB', // Thoughts from the Mount of Blessing
    // Testimonies Series (1-9)
    '1T', '2T', '3T', '4T', '5T', '6T', '7T', '8T', '9T', 
    'LDE', // Last Day Events
    'MM',  // Medical Ministry
    'MYP', // Messages to Young People
    'ChS', // Christian Service
    'EW',  // Early Writings
    'DD',  // Darkness Before Dawn
  ];
  static const List<String> _devotionalCodes = [
    'AG', 'CTr', 'CC', 'FLB', 'HP', 'LHU', 'Mar', 'ML', 
    'NL', 'OHC', 'RC', 'TDG', 'TMK', 'UL', 'YRP', 'OFC',
  ];

  // 💾 CACHE
  String? _accessToken;
  DateTime? _tokenExpiry;

  /// ---------------------------------------------------------
  /// 📚 FETCH BOOKS (FILTERED)
  /// ---------------------------------------------------------
  Future<List<dynamic>> fetchBooks({String language = 'en'}) async {
    try {
      final token = await _getAccessToken();

      // We ask for a higher limit (500) to ensure we grab all your specific books
      // from the main list so we can filter them effectively.
      final uri = Uri.parse('$_baseUrl/content/books');
      print("📡 Fetching Library...");

      final response = await http.get(
        uri.replace(queryParameters: {
          'lang': language, 
          'limit': '500' 
        }),
        headers: {
          'Authorization': 'Bearer $token',
          'Accept': 'application/json',
        },
      );

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        
        if (data['results'] != null) {
          final List<dynamic> allBooks = data['results'];
          
          // ✅ FILTERING LOGIC
          final filteredBooks = allBooks.where((book) {
            final String? code = book['code'];
            // Keep book ONLY if its code is in your _libraryBookCodes list
            return code != null && _libraryBookCodes.contains(code);
          }).toList();

          print("✅ Filtered Library: Found ${filteredBooks.length} matching books.");
          return filteredBooks;
        }
      }
      
      print("❌ Error fetching books: ${response.statusCode}");
      return [];
    } catch (e) {
      print("❌ Network Error: $e");
      return [];
    }
  }

  /// ---------------------------------------------------------
  /// 📑 FETCH TOC (Unchanged)
  /// ---------------------------------------------------------
  Future<List<dynamic>> fetchTableOfContents(dynamic bookId) async {
    try {
      final token = await _getAccessToken();
      final uri = Uri.parse('$_baseUrl/content/books/$bookId/toc');
      
      final response = await http.get(
        uri,
        headers: {'Authorization': 'Bearer $token', 'Accept': 'application/json'},
      );

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        if (data is List) return data;
        if (data['results'] != null) return data['results'];
      }
      return [];
    } catch (e) {
      return [];
    }
  }

  /// ---------------------------------------------------------
  /// 📖 FETCH CONTENT (Unchanged)
  /// ---------------------------------------------------------
  Future<String> fetchChapterContent(dynamic bookId, int chapterNum) async {
    try {
      final token = await _getAccessToken();
      final uri = Uri.parse('$_baseUrl/content/books/$bookId/chapter/$chapterNum');
      
      print("📡 Fetching Chapter content: $uri");

      final response = await http.get(
        uri,
        headers: {'Authorization': 'Bearer $token', 'Accept': 'application/json'},
      );

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        if (data is Map && data['content'] != null) return data['content'];
        if (data is List) return data.map((p) => p['content'] ?? '').join('\n\n');
        if (data['results'] != null) {
          return (data['results'] as List).map((p) => p['content'] ?? '').join('\n\n');
        }
        return "No text content found.";
      }
      return "Error ${response.statusCode}";
    } catch (e) {
      return "Connection Error: $e";
    }
  }

  /// ---------------------------------------------------------
  /// 🔐 AUTHENTICATION (Internal)
  /// ---------------------------------------------------------
  Future<String> _getAccessToken() async {
    if (_accessToken != null && 
        _tokenExpiry != null && 
        DateTime.now().isBefore(_tokenExpiry!)) {
      return _accessToken!;
    }

    final response = await http.post(
      Uri.parse(_authUrl),
      body: {
        'grant_type': 'client_credentials',
        'client_id': _clientId,
        'client_secret': _clientSecret,
        'scope': 'writings',
      },
    );

    if (response.statusCode == 200) {
      final data = json.decode(response.body);
      _accessToken = data['access_token'];
      int expiresIn = data['expires_in'] ?? 3600;
      _tokenExpiry = DateTime.now().add(Duration(seconds: expiresIn - 60));
      return _accessToken!;
    }
    throw Exception("Auth Failed: ${response.statusCode}");
  }
  Future<List<dynamic>> fetchFolderContent(int folderId) async {
    try {
      // 1. Get the same token used for books
      final token = await _getAccessToken();

      // 2. Use the primary API endpoint for folders
      final uri = Uri.parse('$_baseUrl/content/folders/$folderId');
      
      print("📡 Fetching Folder $folderId content...");

      final response = await http.get(
        uri,
        headers: {
          'Authorization': 'Bearer $token', // ✅ Token is mandatory
          'Accept': 'application/json',
        },
      );

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        
        // The API returns folder items inside the 'results' key
        if (data['results'] != null) {
          return data['results'];
        }
        // Fallback for different API versions
        if (data['content'] != null) return data['content'];
        return [];
      } else {
        debugPrint("❌ Server Error: ${response.statusCode} - ${response.body}");
        return [];
      }
    } catch (e) {
      debugPrint("❌ Network Error fetching folder: $e");
      return [];
    }
  }

  Future<List<dynamic>> _fetchFolderBackup(int folderId) async {
    final url = Uri.parse('$_baseUrl/content/folders/$folderId');
    final response = await http.get(url);
    if (response.statusCode == 200) {
      final data = json.decode(response.body);
      return data['content'] ?? [];
    }
    return [];
  }
  Future<List<dynamic>> fetchAllDevotionals() async {
    try {
      final token = await _getAccessToken();
      // We hit the 'collections' endpoint instead of a flat book list
      // This is often where the API groups devotionals together
      final uri = Uri.parse('$_baseUrl/content/books');

      final response = await http.get(
        uri.replace(queryParameters: {
          'lang': 'en',
          'limit': '1000', // Increase limit even further
        }),
        headers: {
          'Authorization': 'Bearer $token',
          'Accept': 'application/json',
        },
      );

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        final List<dynamic> allBooks = data['results'] ?? [];

        final devotionals = allBooks.where((book) {
          final String code = (book['code'] ?? '').toString().toUpperCase();
          final String title = (book['title'] ?? '').toString().toLowerCase();
          final String type = (book['type'] ?? '').toString().toLowerCase();
          
          // ✅ STRATEGY 1: Check our known codes
          bool isKnownCode = _devotionalCodes.contains(code);
          
          // ✅ STRATEGY 2: Check if the title mentions 'Devotional'
          bool isDevotionalTitle = title.contains('devotional');

          // ✅ STRATEGY 3: Check if 'type' is 'devotional'
          bool isDevotionalType = type == 'devotional';

          return isKnownCode || isDevotionalTitle || isDevotionalType;
        }).toList();

        debugPrint("📊 DEEP SEARCH: Found ${devotionals.length} items.");
        return devotionals;
      }
      return [];
    } catch (e) {
      debugPrint("❌ Deep Search Error: $e");
      return [];
    }
  }
}
