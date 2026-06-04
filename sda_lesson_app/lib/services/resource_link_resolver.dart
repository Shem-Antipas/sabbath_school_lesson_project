import 'dart:convert';

import 'package:hive/hive.dart';

import '../models/book_meta.dart';
import '../utils/egw_cover_resolver.dart';

class DevotionalResourceLink {
  final String id;
  final String title;
  final String code;
  final String imagePath;

  const DevotionalResourceLink({
    required this.id,
    required this.title,
    required this.code,
    required this.imagePath,
  });
}

class ResourceLinkResolver {
  static const String _egwLibraryBox = 'devotionals_cache';
  static const String _egwLibraryCacheKey = 'egw_library_books_en_v1';
  static const String _devotionalLibraryBox = 'library_list_box';
  static const String _devotionalLibraryCacheKey =
      'cached_devotional_books_list';
  static const String _defaultDevotionalCoverPath = 'assets/Images/egw.png';

  static RegExp get resourceCitationRegex => _resourceCitationRegex;

  static Future<BookMeta?> resolveEgwBook(String citation) async {
    final target = _targetFromCitation(citation);
    if (target == null) return null;

    final box = await Hive.openBox(_egwLibraryBox);
    final decoded = _decodeList(box.get(_egwLibraryCacheKey));
    for (final item in decoded.whereType<Map>()) {
      final json = Map<String, dynamic>.from(item);
      final code = (json['code'] ?? '').toString();
      final bookId = (json['book_id'] ?? json['id'] ?? '').toString();
      final title = (json['title'] ?? '').toString();
      if (bookId.isEmpty) continue;
      if (!_matchesTarget(target, code: code, title: title)) continue;

      return BookMeta(
        id: bookId,
        title: title.isEmpty ? target.label : title,
        author: 'Ellen G. White',
        coverImage: EgwCoverResolver.resolve(bookId: bookId, code: code),
        filePath: '',
        tags: [if (code.isNotEmpty) code],
      );
    }

    return null;
  }

  static Future<DevotionalResourceLink?> resolveDevotionalBook(
    String citation,
  ) async {
    final target = _targetFromCitation(citation);
    if (target == null) return null;

    final box = await Hive.openBox(_devotionalLibraryBox);
    final decoded = _decodeList(box.get(_devotionalLibraryCacheKey));
    for (final item in decoded.whereType<Map>()) {
      final json = Map<String, dynamic>.from(item);
      final id = (json['id'] ?? json['book_id'] ?? '').toString();
      final title = (json['title'] ?? '').toString();
      final code = (json['code'] ?? '').toString();
      if (id.isEmpty) continue;
      if (!_matchesTarget(target, code: code, title: title)) continue;

      return DevotionalResourceLink(
        id: id,
        title: title.isEmpty ? target.label : title,
        code: code,
        imagePath:
            (json['imagePath'] ?? json['image_path'] ?? '').toString().isEmpty
            ? _defaultDevotionalCoverPath
            : (json['imagePath'] ?? json['image_path']).toString(),
      );
    }

    return null;
  }

  static List<dynamic> _decodeList(dynamic raw) {
    if (raw is List) return raw;
    if (raw is String && raw.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is List) return decoded;
      } catch (_) {
        return const <dynamic>[];
      }
    }
    return const <dynamic>[];
  }

  static bool _matchesTarget(
    _ResourceTarget target, {
    required String code,
    required String title,
  }) {
    final normalizedCode = code.trim().toUpperCase();
    if (normalizedCode.isNotEmpty && target.codes.contains(normalizedCode)) {
      return true;
    }

    final normalizedTitle = _normalizeTitle(title);
    if (normalizedTitle.isEmpty) return false;
    return target.titleKeys.contains(normalizedTitle);
  }

  static _ResourceTarget? _targetFromCitation(String citation) {
    final normalized = citation
        .replaceAll('\u00A0', ' ')
        .replaceAll('’', "'")
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (normalized.isEmpty) return null;

    final sortedAliases = _aliasTargets.keys.toList()
      ..sort((a, b) => b.length.compareTo(a.length));
    for (final alias in sortedAliases) {
      final pattern = RegExp(
        r'(^|[^A-Za-z0-9])' + RegExp.escape(alias) + r'($|[^A-Za-z0-9])',
        caseSensitive: false,
      );
      if (pattern.hasMatch(normalized)) return _aliasTargets[alias];
    }
    return null;
  }

  static String _normalizeTitle(String value) {
    return value
        .toLowerCase()
        .replaceAll('&', 'and')
        .replaceAll("'", '')
        .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
        .trim();
  }

  static _ResourceTarget _target(
    String label, {
    required List<String> codes,
    required List<String> titles,
  }) {
    return _ResourceTarget(
      label: label,
      codes: codes.map((code) => code.toUpperCase()).toSet(),
      titleKeys: titles.map(_normalizeTitle).toSet(),
    );
  }

  static final RegExp _resourceCitationRegex = RegExp(
    r'\b(?:' +
        _buildAliasPattern() +
        r')\.?(?:\s*,?\s*(?:Vol\.\s*\d+)?\s*,?\s*(?:p\.|pp\.)?)?\s*\d+(?:[.:]\d+)?(?:\s*[–—-]\s*\d+(?:[.:]\d+)?)?',
    caseSensitive: false,
  );

  static String _buildAliasPattern() {
    final aliases = _aliasTargets.keys
        .where((alias) => alias.trim().isNotEmpty)
        .toList();
    aliases.sort((a, b) => b.length.compareTo(a.length));
    return aliases.map(RegExp.escape).join('|');
  }

  static final Map<String, _ResourceTarget> _aliasTargets = {
    for (final entry in <String, _ResourceTarget>{
      'SC': _target(
        'Steps to Christ',
        codes: ['SC'],
        titles: ['Steps to Christ'],
      ),
      'Steps to Christ': _target(
        'Steps to Christ',
        codes: ['SC'],
        titles: ['Steps to Christ'],
      ),
      'DA': _target(
        'The Desire of Ages',
        codes: ['DA'],
        titles: ['The Desire of Ages', 'Desire of Ages'],
      ),
      'The Desire of Ages': _target(
        'The Desire of Ages',
        codes: ['DA'],
        titles: ['The Desire of Ages', 'Desire of Ages'],
      ),
      'Desire of Ages': _target(
        'The Desire of Ages',
        codes: ['DA'],
        titles: ['The Desire of Ages', 'Desire of Ages'],
      ),
      'GC': _target(
        'The Great Controversy',
        codes: ['GC'],
        titles: ['The Great Controversy', 'Great Controversy'],
      ),
      'The Great Controversy': _target(
        'The Great Controversy',
        codes: ['GC'],
        titles: ['The Great Controversy', 'Great Controversy'],
      ),
      'Great Controversy': _target(
        'The Great Controversy',
        codes: ['GC'],
        titles: ['The Great Controversy', 'Great Controversy'],
      ),
      'PP': _target(
        'Patriarchs and Prophets',
        codes: ['PP'],
        titles: ['Patriarchs and Prophets', 'Patriarchs & Prophets'],
      ),
      'Patriarchs and Prophets': _target(
        'Patriarchs and Prophets',
        codes: ['PP'],
        titles: ['Patriarchs and Prophets', 'Patriarchs & Prophets'],
      ),
      'Patriarchs & Prophets': _target(
        'Patriarchs and Prophets',
        codes: ['PP'],
        titles: ['Patriarchs and Prophets', 'Patriarchs & Prophets'],
      ),
      'PK': _target(
        'Prophets and Kings',
        codes: ['PK'],
        titles: ['Prophets and Kings', 'Prophets & Kings'],
      ),
      'Prophets and Kings': _target(
        'Prophets and Kings',
        codes: ['PK'],
        titles: ['Prophets and Kings', 'Prophets & Kings'],
      ),
      'Prophets & Kings': _target(
        'Prophets and Kings',
        codes: ['PK'],
        titles: ['Prophets and Kings', 'Prophets & Kings'],
      ),
      'AA': _target(
        'The Acts of the Apostles',
        codes: ['AA'],
        titles: ['The Acts of the Apostles', 'Acts of the Apostles'],
      ),
      'The Acts of the Apostles': _target(
        'The Acts of the Apostles',
        codes: ['AA'],
        titles: ['The Acts of the Apostles', 'Acts of the Apostles'],
      ),
      'Acts of the Apostles': _target(
        'The Acts of the Apostles',
        codes: ['AA'],
        titles: ['The Acts of the Apostles', 'Acts of the Apostles'],
      ),
      'Education': _target('Education', codes: ['ED'], titles: ['Education']),
      'Ed': _target('Education', codes: ['ED'], titles: ['Education']),
      'COL': _target(
        "Christ's Object Lessons",
        codes: ['COL'],
        titles: ["Christ's Object Lessons", 'Christ’s Object Lessons'],
      ),
      "Christ's Object Lessons": _target(
        "Christ's Object Lessons",
        codes: ['COL'],
        titles: ["Christ's Object Lessons", 'Christ’s Object Lessons'],
      ),
      'Christ’s Object Lessons': _target(
        "Christ's Object Lessons",
        codes: ['COL'],
        titles: ["Christ's Object Lessons", 'Christ’s Object Lessons'],
      ),
      'MH': _target(
        'The Ministry of Healing',
        codes: ['MH'],
        titles: ['The Ministry of Healing', 'Ministry of Healing'],
      ),
      'The Ministry of Healing': _target(
        'The Ministry of Healing',
        codes: ['MH'],
        titles: ['The Ministry of Healing', 'Ministry of Healing'],
      ),
      'Ministry of Healing': _target(
        'The Ministry of Healing',
        codes: ['MH'],
        titles: ['The Ministry of Healing', 'Ministry of Healing'],
      ),
      'MB': _target(
        'Thoughts from the Mount of Blessing',
        codes: ['MB'],
        titles: ['Thoughts from the Mount of Blessing'],
      ),
      'Thoughts from the Mount of Blessing': _target(
        'Thoughts from the Mount of Blessing',
        codes: ['MB'],
        titles: ['Thoughts from the Mount of Blessing'],
      ),
      'EW': _target(
        'Early Writings',
        codes: ['EW'],
        titles: ['Early Writings'],
      ),
      'Early Writings': _target(
        'Early Writings',
        codes: ['EW'],
        titles: ['Early Writings'],
      ),
      'AH': _target(
        'The Adventist Home',
        codes: ['AH'],
        titles: ['The Adventist Home', 'Adventist Home'],
      ),
      'The Adventist Home': _target(
        'The Adventist Home',
        codes: ['AH'],
        titles: ['The Adventist Home', 'Adventist Home'],
      ),
      'Adventist Home': _target(
        'The Adventist Home',
        codes: ['AH'],
        titles: ['The Adventist Home', 'Adventist Home'],
      ),
      'MYP': _target(
        'Messages to Young People',
        codes: ['MYP'],
        titles: ['Messages to Young People'],
      ),
      'Messages to Young People': _target(
        'Messages to Young People',
        codes: ['MYP'],
        titles: ['Messages to Young People'],
      ),
      'CDF': _target(
        'Counsels on Diet and Foods',
        codes: ['CDF'],
        titles: ['Counsels on Diet and Foods'],
      ),
      'Counsels on Diet and Foods': _target(
        'Counsels on Diet and Foods',
        codes: ['CDF'],
        titles: ['Counsels on Diet and Foods'],
      ),
      'CS': _target(
        'Counsels on Stewardship',
        codes: ['CS'],
        titles: ['Counsels on Stewardship'],
      ),
      'Counsels on Stewardship': _target(
        'Counsels on Stewardship',
        codes: ['CS'],
        titles: ['Counsels on Stewardship'],
      ),
      'Ev': _target('Evangelism', codes: ['EV'], titles: ['Evangelism']),
      'Evangelism': _target(
        'Evangelism',
        codes: ['EV'],
        titles: ['Evangelism'],
      ),
      'GW': _target(
        'Gospel Workers',
        codes: ['GW'],
        titles: ['Gospel Workers'],
      ),
      'Gospel Workers': _target(
        'Gospel Workers',
        codes: ['GW'],
        titles: ['Gospel Workers'],
      ),
      'LS': _target('Life Sketches', codes: ['LS'], titles: ['Life Sketches']),
      'Life Sketches': _target(
        'Life Sketches',
        codes: ['LS'],
        titles: ['Life Sketches'],
      ),
      'LDE': _target(
        'Last Day Events',
        codes: ['LDE'],
        titles: ['Last Day Events'],
      ),
      'Last Day Events': _target(
        'Last Day Events',
        codes: ['LDE'],
        titles: ['Last Day Events'],
      ),
      'MM': _target(
        'Medical Ministry',
        codes: ['MM'],
        titles: ['Medical Ministry'],
      ),
      'Medical Ministry': _target(
        'Medical Ministry',
        codes: ['MM'],
        titles: ['Medical Ministry'],
      ),
      '1T': _target(
        'Testimonies for the Church, vol. 1',
        codes: ['1T'],
        titles: ['Testimonies for the Church, vol. 1'],
      ),
      '2T': _target(
        'Testimonies for the Church, vol. 2',
        codes: ['2T'],
        titles: ['Testimonies for the Church, vol. 2'],
      ),
      '3T': _target(
        'Testimonies for the Church, vol. 3',
        codes: ['3T'],
        titles: ['Testimonies for the Church, vol. 3'],
      ),
      '4T': _target(
        'Testimonies for the Church, vol. 4',
        codes: ['4T'],
        titles: ['Testimonies for the Church, vol. 4'],
      ),
      '5T': _target(
        'Testimonies for the Church, vol. 5',
        codes: ['5T'],
        titles: ['Testimonies for the Church, vol. 5'],
      ),
      '6T': _target(
        'Testimonies for the Church, vol. 6',
        codes: ['6T'],
        titles: ['Testimonies for the Church, vol. 6'],
      ),
      '7T': _target(
        'Testimonies for the Church, vol. 7',
        codes: ['7T'],
        titles: ['Testimonies for the Church, vol. 7'],
      ),
      '8T': _target(
        'Testimonies for the Church, vol. 8',
        codes: ['8T'],
        titles: ['Testimonies for the Church, vol. 8'],
      ),
      '9T': _target(
        'Testimonies for the Church, vol. 9',
        codes: ['9T'],
        titles: ['Testimonies for the Church, vol. 9'],
      ),
      '1SM': _target(
        'Selected Messages, book 1',
        codes: ['1SM'],
        titles: ['Selected Messages, book 1'],
      ),
      '2SM': _target(
        'Selected Messages, book 2',
        codes: ['2SM'],
        titles: ['Selected Messages, book 2'],
      ),
      '3SM': _target(
        'Selected Messages, book 3',
        codes: ['3SM'],
        titles: ['Selected Messages, book 3'],
      ),
      'MR': _target(
        'Manuscript Releases',
        codes: ['MR'],
        titles: ['Manuscript Releases'],
      ),
      'Manuscript Releases': _target(
        'Manuscript Releases',
        codes: ['MR'],
        titles: ['Manuscript Releases'],
      ),
      'AG': _target(
        "God's Amazing Grace",
        codes: ['AG'],
        titles: ["God's Amazing Grace"],
      ),
      "God's Amazing Grace": _target(
        "God's Amazing Grace",
        codes: ['AG'],
        titles: ["God's Amazing Grace"],
      ),
      'HP': _target(
        'In Heavenly Places',
        codes: ['HP'],
        titles: ['In Heavenly Places'],
      ),
      'In Heavenly Places': _target(
        'In Heavenly Places',
        codes: ['HP'],
        titles: ['In Heavenly Places'],
      ),
      'OHC': _target(
        'Our High Calling',
        codes: ['OHC'],
        titles: ['Our High Calling'],
      ),
      'Our High Calling': _target(
        'Our High Calling',
        codes: ['OHC'],
        titles: ['Our High Calling'],
      ),
      'RC': _target(
        'Reflecting Christ',
        codes: ['RC'],
        titles: ['Reflecting Christ'],
      ),
      'Reflecting Christ': _target(
        'Reflecting Christ',
        codes: ['RC'],
        titles: ['Reflecting Christ'],
      ),
      'SD': _target(
        'Sons and Daughters of God',
        codes: ['SD', 'SDG'],
        titles: ['Sons and Daughters of God'],
      ),
      'Sons and Daughters of God': _target(
        'Sons and Daughters of God',
        codes: ['SD', 'SDG'],
        titles: ['Sons and Daughters of God'],
      ),
      'TDG': _target(
        'This Day With God',
        codes: ['TDG'],
        titles: ['This Day With God'],
      ),
      'This Day With God': _target(
        'This Day With God',
        codes: ['TDG'],
        titles: ['This Day With God'],
      ),
      'TMK': _target(
        'That I May Know Him',
        codes: ['TMK'],
        titles: ['That I May Know Him'],
      ),
      'That I May Know Him': _target(
        'That I May Know Him',
        codes: ['TMK'],
        titles: ['That I May Know Him'],
      ),
      'UL': _target(
        'The Upward Look',
        codes: ['UL'],
        titles: ['The Upward Look'],
      ),
      'The Upward Look': _target(
        'The Upward Look',
        codes: ['UL'],
        titles: ['The Upward Look'],
      ),
      'YRP': _target(
        'Ye Shall Receive Power',
        codes: ['YRP'],
        titles: ['Ye Shall Receive Power'],
      ),
      'Ye Shall Receive Power': _target(
        'Ye Shall Receive Power',
        codes: ['YRP'],
        titles: ['Ye Shall Receive Power'],
      ),
      'FLB': _target(
        'The Faith I Live By',
        codes: ['FLB'],
        titles: ['The Faith I Live By'],
      ),
      'The Faith I Live By': _target(
        'The Faith I Live By',
        codes: ['FLB'],
        titles: ['The Faith I Live By'],
      ),
      'ML': _target('My Life Today', codes: ['ML'], titles: ['My Life Today']),
      'My Life Today': _target(
        'My Life Today',
        codes: ['ML'],
        titles: ['My Life Today'],
      ),
      'Mar': _target('Maranatha', codes: ['MAR'], titles: ['Maranatha']),
      'MAR': _target('Maranatha', codes: ['MAR'], titles: ['Maranatha']),
      'Maranatha': _target('Maranatha', codes: ['MAR'], titles: ['Maranatha']),
    }.entries)
      entry.key: entry.value,
  };
}

class _ResourceTarget {
  final String label;
  final Set<String> codes;
  final Set<String> titleKeys;

  const _ResourceTarget({
    required this.label,
    required this.codes,
    required this.titleKeys,
  });
}
