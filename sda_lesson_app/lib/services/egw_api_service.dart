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
  Future<List<dynamic>> fetchTableOfContents(dynamic bookId) async {
    try {
      final token = await _getAccessToken();
      List<dynamic> allToc = [];
      
      // Start with the first page
      String? nextUrl = '$_baseUrl/content/books/$bookId/toc?limit=100';
      
      print("📡 Fetching TOC for book $bookId...");

      while (nextUrl != null) {
        final uri = Uri.parse(nextUrl);
        final response = await http.get(
          uri,
          headers: {'Authorization': 'Bearer $token', 'Accept': 'application/json'},
        );

        if (response.statusCode == 200) {
          final data = json.decode(response.body);
          
          if (data is List) {
            allToc.addAll(data);
            break; // Flat list, no pagination needed
          } else if (data['results'] != null) {
            allToc.addAll(data['results']);
            nextUrl = data['next']; // Grab the URL for the next 100 items
          } else if (data['rows'] != null) {
            allToc.addAll(data['rows']);
            nextUrl = data['next'];
          } else {
            break;
          }
        } else {
          print("❌ Error fetching TOC page: ${response.statusCode}");
          break;
        }
      }
      
      print("✅ Finished fetching TOC. Total chapters found: ${allToc.length}");
      return allToc;
    } catch (e) {
      debugPrint("❌ TOC Fetch Error: $e");
      return [];
    }
  }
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
    print('📖 Fetching Devotional Books with Pagination...');

    // 1. Define your Allowlist
    const List<String> devotionalCodes = [
      'AG', 'CTr', 'CC', 'FLB', 'HP', 'LHU', 'Mar', 'ML', 
      'NL', 'OHC', 'RC', 'TDG', 'TMK', 'UL', 'YRP', 'OFC',
      // Add any missing codes here
    ];

    List<dynamic> allBooks = [];
    String? nextUrl = '$_baseUrl/content/books?lang=en&limit=100'; // Start with 100 per page

    try {
      // 2. Loop until there are no more pages
      while (nextUrl != null) {
        // Rate limit protection (polite to the server)
        await Future.delayed(const Duration(milliseconds: 100)); 

        final token = await _getAccessToken();
        
        // Ensure we print what we are fetching
        print("📡 Fetching: $nextUrl");

        final response = await http.get(
          Uri.parse(nextUrl!),
          headers: {
            'Authorization': 'Bearer $token',
            'Accept': 'application/json',
          },
        );

        if (response.statusCode != 200) {
          print('❌ Error fetching page: ${response.statusCode}');
          break;
        }

        final data = json.decode(response.body);

        // 3. Extract Books (Handle 'results' vs 'rows')
        List<dynamic> pageBooks = [];
        if (data['results'] != null) {
          pageBooks = data['results'];
        } else if (data['rows'] != null) {
          pageBooks = data['rows'];
        }

        allBooks.addAll(pageBooks);
        
        // 4. Check for Next Page
        // The API returns a 'next' field with the URL for the next page, or null if done.
        nextUrl = data['next']; 
        
        print('   → Loaded ${pageBooks.length} books (Total: ${allBooks.length})');
      }

      print("✅ Finished fetching. Total Library Size: ${allBooks.length}");

      // 5. Client-Side Filtering
      final devotionals = allBooks.where((book) {
        final code = (book['code'] ?? '').toString().toUpperCase();
        return devotionalCodes.contains(code);
      }).toList();

      print('✅ Filtered down to ${devotionals.length} devotionals.');
      return devotionals;

    } catch (e) {
      print('❌ Error in pagination loop: $e');
      return [];
    }
  }
}
