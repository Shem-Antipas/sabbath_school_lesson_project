import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:flutter/material.dart';

class EgwApiService {
  // 🔑 1. CREDENTIALS
  static const String _clientId = '7ggQQELwFANXUdXUaXsNCGA4GVtLvgiD';
  static const String _clientSecret =
      'bJvrvszA1RcWUsAnzV9DUyLDc4k5Qw2ohBUYb4zx2Desk7Z1sSQkLv4MrnY58Gav5Cwq7M4hn2ExVsacbrZtFsNLWc8EuT2P';

  // 🌐 2. ENDPOINTS
  static const String _authUrl = "https://cpanel.egwwritings.org/connect/token";
  static const String _baseUrl = "https://a.egwwritings.org";
  static const String _authScope = 'writings search';

  // 📚 3. ALLOWLIST (The only books we want to see)
  static const List<String> _libraryBookCodes = [
    'SC', // Steps to Christ
    'DA', // The Desire of Ages
    'GC', // The Great Controversy
    'PP', // Patriarchs & Prophets
    'PK', // Prophets and Kings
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
    'MM', // Medical Ministry
    'MYP', // Messages to Young People
    'NL', // A New Life (Revival and Beyond)
    'ChS', // Christian Service
    'EW', // Early Writings
    'DD', // Darkness Before Dawn
  ];

  static const Set<String> _libraryBookIds = {
    '20', // Counsels on Health
    '21', // Counsels on Sabbath School Work
    '25', // Country Living
    '27', // Daughters of God
    '30', // Evangelism
    '31', // Faith and Works
    '41', // Life Sketches of Ellen G. White
    '42', // Life Sketches of James White and Ellen G. White (1880 ed.)
    '43', // Life Sketches of James White and Ellen G. White (1888 ed.)
    '77', // Mind, Character, and Personality, vol. 1
    '78', // Mind, Character, and Personality, vol. 2
    '87', // Prayer
    '133', // The Great Controversy (1888 ed.)
    '138', // The Sanctified Life
    '145', // The Story of Redemption
    '146', // The Truth About Angels
    '384', // Counsels on Diet and Foods
    '387', // The Health Food Ministry
    '388', // Healthful Living
    '390', // The Publishing Ministry
    '1445', // A Word to the Little Flock
    '12320', // The Great Hope (Condensed)
    '14648', // The Three Angels' Messages
  };

  // 💾 CACHE
  String? _accessToken;
  DateTime? _tokenExpiry;

  /// ---------------------------------------------------------
  /// 📚 FETCH BOOKS (FILTERED)
  /// ---------------------------------------------------------
  Future<List<dynamic>> fetchBooks({String language = 'en'}) async {
    try {
      print("📡 Fetching Library with pagination...");
      final Set<String> allowedCodes = _libraryBookCodes
          .map((c) => c.toUpperCase())
          .toSet();

      final List<dynamic> allBooks = [];
      String? nextUrl = '$_baseUrl/content/books?lang=$language&limit=100';
      final Set<String> visitedUrls = <String>{};
      int pageCount = 0;

      while (nextUrl != null && pageCount < 30) {
        if (visitedUrls.contains(nextUrl)) {
          break;
        }
        visitedUrls.add(nextUrl);
        pageCount++;

        final token = await _getAccessToken();
        final response = await http
            .get(
              Uri.parse(nextUrl),
              headers: {
                'Authorization': 'Bearer $token',
                'Accept': 'application/json',
              },
            )
            .timeout(const Duration(seconds: 25));

        if (response.statusCode != 200) {
          print("❌ Error fetching books page: ${response.statusCode}");
          break;
        }

        final data = json.decode(response.body);
        List<dynamic> pageBooks = [];
        if (data is List) {
          pageBooks = data;
          nextUrl = null;
        } else if (data['results'] != null) {
          pageBooks = data['results'];
          nextUrl = data['next']?.toString();
        } else if (data['rows'] != null) {
          pageBooks = data['rows'];
          nextUrl = data['next']?.toString();
        } else {
          break;
        }

        allBooks.addAll(pageBooks);
      }

      final filteredBooks = allBooks.where((book) {
        final code = (book['code'] ?? '').toString().toUpperCase();
        final bookId = (book['book_id'] ?? book['id'] ?? '').toString();
        return allowedCodes.contains(code) || _libraryBookIds.contains(bookId);
      }).toList();

      print(
        "✅ Filtered Library: Found ${filteredBooks.length} matching books.",
      );
      return filteredBooks;
    } catch (e) {
      print("❌ Network Error: $e");
      return [];
    }
  }

  Future<List<Map<String, dynamic>>> searchLibrary({
    required String query,
    String language = 'en',
    int limit = 30,
  }) async {
    final searchQuery = query.trim();
    if (searchQuery.isEmpty) return <Map<String, dynamic>>[];

    try {
      final token = await _getAccessToken();
      final uri = Uri.parse('$_baseUrl/search/').replace(
        queryParameters: {
          'query': searchQuery,
          'type': 'basic',
          'lang': language,
          'limit': limit.clamp(1, 100).toString(),
          'snippet': 'long',
          'offset': '0',
          'order': 'seq',
        },
      );

      final response = await http
          .get(
            uri,
            headers: {
              'Authorization': 'Bearer $token',
              'Accept': 'application/json',
            },
          )
          .timeout(const Duration(seconds: 12));

      if (response.statusCode != 200) {
        debugPrint('❌ EGW search failed: ${response.statusCode}');
        return <Map<String, dynamic>>[];
      }

      final decoded = jsonDecode(response.body);
      final dynamic rawResults = decoded is Map
          ? (decoded['results'] ?? decoded['rows'])
          : decoded;
      if (rawResults is! List) return <Map<String, dynamic>>[];

      return rawResults
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList();
    } catch (e) {
      debugPrint('❌ EGW online search error: $e');
      return <Map<String, dynamic>>[];
    }
  }

  /// ---------------------------------------------------------
  /// 📑 FETCH TOC (Unchanged)
  Future<List<dynamic>> fetchTableOfContents(dynamic bookId) async {
    try {
      final token = await _getAccessToken();
      List<dynamic> allToc = [];
      const int pageSize = 100;
      int offset = 0;
      String? nextUrl = '$_baseUrl/content/books/$bookId/toc?limit=$pageSize';
      final Set<String> seenPageFingerprints = {};

      print("📡 Fetching TOC for book $bookId...");

      while (nextUrl != null) {
        final uri = Uri.parse(nextUrl);

        final response = await http.get(
          uri,
          headers: {
            'Authorization': 'Bearer $token',
            'Accept': 'application/json',
          },
        );

        if (response.statusCode != 200) {
          print("❌ Error fetching TOC page: ${response.statusCode}");
          break;
        }

        final dynamic data = json.decode(response.body);
        List<dynamic> pageItems = [];
        String? serverNext;

        if (data is List) {
          pageItems = data;
        } else if (data['results'] != null) {
          pageItems = data['results'];
          serverNext = data['next']?.toString();
        } else if (data['rows'] != null) {
          pageItems = data['rows'];
          serverNext = data['next']?.toString();
        } else {
          break;
        }

        if (pageItems.isEmpty) {
          break;
        }

        final String fingerprint = pageItems
            .take(5)
            .map((e) => e.toString())
            .join('|');
        if (fingerprint.isNotEmpty &&
            seenPageFingerprints.contains(fingerprint)) {
          break;
        }
        if (fingerprint.isNotEmpty) {
          seenPageFingerprints.add(fingerprint);
        }

        allToc.addAll(pageItems);

        if (serverNext != null && serverNext.isNotEmpty) {
          nextUrl = serverNext;
          continue;
        }

        // Fallback pagination when endpoint omits "next"
        if (pageItems.length < pageSize) {
          break;
        }
        offset += pageItems.length;
        if (offset > 5000) {
          break;
        }
        nextUrl =
            '$_baseUrl/content/books/$bookId/toc?limit=$pageSize&offset=$offset';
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
      final uri = Uri.parse(
        '$_baseUrl/content/books/$bookId/chapter/$chapterNum',
      );

      print("📡 Fetching Chapter content: $uri");

      final response = await http.get(
        uri,
        headers: {
          'Authorization': 'Bearer $token',
          'Accept': 'application/json',
        },
      );

      if (response.statusCode != 200) {
        throw Exception("Chapter request failed (${response.statusCode})");
      }

      final data = json.decode(response.body);
      if (data is Map && data['content'] != null) return data['content'];
      if (data is List) return data.map((p) => p['content'] ?? '').join('\n\n');
      if (data['results'] != null) {
        return (data['results'] as List)
            .map((p) => p['content'] ?? '')
            .join('\n\n');
      }

      throw Exception("No text content found.");
    } catch (e) {
      throw Exception("Connection error: $e");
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

    final response = await http
        .post(
          Uri.parse(_authUrl),
          body: {
            'grant_type': 'client_credentials',
            'client_id': _clientId,
            'client_secret': _clientSecret,
            'scope': _authScope,
          },
        )
        .timeout(const Duration(seconds: 25));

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

  Future<List<dynamic>> fetchAllDevotionals() async {
    print('📖 Fetching Devotional Books with Pagination...');

    // 1. Define your Allowlist
    const List<String> devotionalCodes = [
      'AG', 'CTR', 'CC', 'FLB', 'HP', 'LHU', 'MAR', 'ML',
      'OHC', 'RC', 'SD', 'TDG', 'TMK', 'UL', 'YRP', 'OFC',
      // Additional possible codes for newly-requested devotionals
      'RR', 'WGD', 'SDG', 'JNAN',
      // Add any missing codes here
    ];
    const List<String> devotionalTitleAllowlist = [
      'Radiant Religion',
      'With God at Dawn',
      'Sons and Daughters of God',
      'Jesus, Name Above All Names',
    ];

    List<dynamic> allBooks = [];
    String? nextUrl =
        '$_baseUrl/content/books?lang=en&limit=100'; // Start with 100 per page

    try {
      // 2. Loop until there are no more pages
      while (nextUrl != null) {
        final currentUrl = nextUrl;
        // Rate limit protection (polite to the server)
        await Future.delayed(const Duration(milliseconds: 100));

        final token = await _getAccessToken();

        // Ensure we print what we are fetching
        print("📡 Fetching: $nextUrl");

        final response = await http.get(
          Uri.parse(currentUrl),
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

        print(
          '   → Loaded ${pageBooks.length} books (Total: ${allBooks.length})',
        );
      }

      print("✅ Finished fetching. Total Library Size: ${allBooks.length}");

      // 5. Client-Side Filtering
      String normalize(String value) {
        return value
            .toLowerCase()
            .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
            .trim();
      }

      final normalizedAllowedTitles = devotionalTitleAllowlist
          .map(normalize)
          .toSet();
      final devotionals = allBooks.where((book) {
        final code = (book['code'] ?? '').toString().toUpperCase();
        if (devotionalCodes.contains(code)) return true;

        final title = (book['title'] ?? '').toString();
        final normalizedTitle = normalize(title);
        return normalizedAllowedTitles.contains(normalizedTitle);
      }).toList();

      print('✅ Filtered down to ${devotionals.length} devotionals.');
      return devotionals;
    } catch (e) {
      print('❌ Error in pagination loop: $e');
      return [];
    }
  }
}
