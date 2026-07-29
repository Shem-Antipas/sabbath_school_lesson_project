import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';

import '../utils/search_highlight_helper.dart';

// --- 0. VERSION DEFINITIONS ---
enum BibleVersion {
  kjv('KJV (King James)', 'bible', ''),
  luo('Dholuo', 'verses_luo', 'assets/bibles/luo.json'),
  suv('Swahili Union Version', 'verses_swahili', 'assets/bibles/swahili.json'),
  swahili('Swahili', 'verses_swahili', 'assets/bibles/swahili.json'),
  niv('NIV (New Int. Version)', 'verses_niv', 'assets/bibles/niv.json'),
  nkjv('NKJV (New King James)', 'verses_nkjv', 'assets/bibles/nkjv.json'),
  asv('ASV (American Standard)', 'verses_asv', 'assets/bibles/asv.json'),
  nasb('NASB (New American Std)', 'verses_nasb', 'assets/bibles/nasb.json'),
  gdn('Good News Bible', 'verses_gdn', 'assets/bibles/gdn.json'),
  bsb('Berean Study Bible', 'verses_bsb', 'assets/bibles/bsb.json'),
  amp('Amplified Bible', 'verses_amp', 'assets/bibles/amp.json'),
  ylt('Young\'s Literal Trans.', 'verses_ylt', 'assets/bibles/ylt.json'),
  shona('Shona Bible', 'verses_shona', 'assets/bibles/shona_bible.json'),
  ndebele('Ndebele Bible', 'verses_ndebele', 'assets/bibles/ndebele_bible.json'),
  kikuyu('Kikuyu Bible', 'verses_kikuyu', 'assets/bibles/kikuyu_bible.json'),
  sabaot('Sabaot Bible', 'verses_sabaot', 'assets/bibles/sabaot_bible.json'),
  soli('Soli Bible', 'verses_soli', 'assets/bibles/soli_bible.json'),
  luyana('Luyana Bible', 'verses_luyana', 'assets/bibles/luyana_bible.json'),
  ekegusiiBible('Ekegusii Bible', 'verses_ekegusii', 'assets/bibles/ekegusii_bible.json');

  final String label;
  final String tableName;
  final String assetPath;
  const BibleVersion(this.label, this.tableName, this.assetPath);
}

class BibleApiService {
  static final BibleApiService _instance = BibleApiService._internal();
  factory BibleApiService() => _instance;
  BibleApiService._internal();

  static Database? _database;
  static final Set<BibleVersion> _ensuredVersions = <BibleVersion>{};
  static Map<String, String> get englishNames => _englishNames;
  static Map<String, String> get swahiliNames => _swahiliNames;
  static Map<String, String> get luoNames => _luoNames;

  static String displayBookName(
    String bookId, {
    BibleVersion version = BibleVersion.kjv,
  }) {
    if (bookId.isEmpty) return '';
    if (version == BibleVersion.suv || version == BibleVersion.swahili) {
      return _swahiliNames[bookId] ?? _englishNames[bookId] ?? bookId;
    }
    if (version == BibleVersion.luo) {
      return _luoNames[bookId] ?? _englishNames[bookId] ?? bookId;
    }
    if (version == BibleVersion.kikuyu) {
      return _kikuyuNames[bookId] ?? _englishNames[bookId] ?? bookId;
    }
    if (version == BibleVersion.ndebele) {
      return _ndebeleNames[bookId] ?? _englishNames[bookId] ?? bookId;
    }
    if (version == BibleVersion.shona) {
      return _shonaNames[bookId] ?? _englishNames[bookId] ?? bookId;
    }
    if (version == BibleVersion.soli) {
      return _soliNames[bookId] ?? _englishNames[bookId] ?? bookId;
    }
    if (version == BibleVersion.luyana) {
      return _luyanaNames[bookId] ?? _englishNames[bookId] ?? bookId;
    }
    if (version == BibleVersion.sabaot) {
      return _sabaotNames[bookId] ?? _englishNames[bookId] ?? bookId;
    }
    if (version == BibleVersion.ekegusiiBible) {
      return _ekegusiiNames[bookId] ?? _englishNames[bookId] ?? bookId;
    }
    return _englishNames[bookId] ?? bookId;
  }

  // ✅ 1. DEFINE TESTAMENT LISTS
  static const List<String> otBooks = [
    'Gen',
    'Exod',
    'Lev',
    'Num',
    'Deut',
    'Josh',
    'Judg',
    'Ruth',
    '1Sam',
    '2Sam',
    '1Kgs',
    '2Kgs',
    '1Chr',
    '2Chr',
    'Ezra',
    'Neh',
    'Esth',
    'Job',
    'Ps',
    'Prov',
    'Eccl',
    'Song',
    'Isa',
    'Jer',
    'Lam',
    'Ezek',
    'Dan',
    'Hos',
    'Joel',
    'Amos',
    'Obad',
    'Jonah',
    'Mic',
    'Nah',
    'Hab',
    'Zeph',
    'Hag',
    'Zech',
    'Mal',
  ];

  static const List<String> ntBooks = [
    'Matt',
    'Mark',
    'Luke',
    'John',
    'Acts',
    'Rom',
    '1Cor',
    '2Cor',
    'Gal',
    'Eph',
    'Phil',
    'Col',
    '1Thess',
    '2Thess',
    '1Tim',
    '2Tim',
    'Titus',
    'Phlm',
    'Heb',
    'Jas',
    '1Pet',
    '2Pet',
    '1John',
    '2John',
    '3John',
    'Jude',
    'Rev',
  ];

  // --- ENGLISH MAPPING (Standard IDs) ---
  static const Map<String, String> _englishNames = {
    'Gen': 'Genesis',
    'Exod': 'Exodus',
    'Lev': 'Leviticus',
    'Num': 'Numbers',
    'Deut': 'Deuteronomy',
    'Josh': 'Joshua',
    'Judg': 'Judges',
    'Ruth': 'Ruth',
    '1Sam': '1 Samuel',
    '2Sam': '2 Samuel',
    '1Kgs': '1 Kings',
    '2Kgs': '2 Kings',
    '1Chr': '1 Chronicles',
    '2Chr': '2 Chronicles',
    'Ezra': 'Ezra',
    'Neh': 'Nehemiah',
    'Esth': 'Esther',
    'Job': 'Job',
    'Ps': 'Psalms',
    'Prov': 'Proverbs',
    'Eccl': 'Ecclesiastes',
    'Song': 'Song of Solomon',
    'Isa': 'Isaiah',
    'Jer': 'Jeremiah',
    'Lam': 'Lamentations',
    'Ezek': 'Ezekiel',
    'Dan': 'Daniel',
    'Hos': 'Hosea',
    'Joel': 'Joel',
    'Amos': 'Amos',
    'Obad': 'Obadiah',
    'Jonah': 'Jonah',
    'Mic': 'Micah',
    'Nah': 'Nahum',
    'Hab': 'Habakkuk',
    'Zeph': 'Zephaniah',
    'Hag': 'Haggai',
    'Zech': 'Zechariah',
    'Mal': 'Malachi',
    'Matt': 'Matthew',
    'Mark': 'Mark',
    'Luke': 'Luke',
    'John': 'John',
    'Acts': 'Acts',
    'Rom': 'Romans',
    '1Cor': '1 Corinthians',
    '2Cor': '2 Corinthians',
    'Gal': 'Galatians',
    'Eph': 'Ephesians',
    'Phil': 'Philippians',
    'Col': 'Colossians',
    '1Thess': '1 Thessalonians',
    '2Thess': '2 Thessalonians',
    '1Tim': '1 Timothy',
    '2Tim': '2 Timothy',
    'Titus': 'Titus',
    'Phlm': 'Philemon',
    'Heb': 'Hebrews',
    'Jas': 'James',
    '1Pet': '1 Peter',
    '2Pet': '2 Peter',
    '1John': '1 John',
    '2John': '2 John',
    '3John': '3 John',
    'Jude': 'Jude',
    'Rev': 'Revelation',
  };

  // --- LUO MAPPING ---
  static const Map<String, String> _luoNames = {
    'Gen': 'Chakruok',
    'Exod': 'Wuok',
    'Lev': 'Tim Jo-Lawi',
    'Num': 'Kwan',
    'Deut': 'Rapar mar Chik',
    'Josh': 'Joshua',
    'Judg': 'Jong\'ad Bura',
    'Ruth': 'Ruth',
    '1Sam': '1 Samuel',
    '2Sam': '2 Samuel',
    '1Kgs': '1 Ruodhi',
    '2Kgs': '2 Ruodhi',
    '1Chr': '1 Weche mag Ndalo',
    '2Chr': '2 Weche mag Ndalo',
    'Ezra': 'Ezra',
    'Neh': 'Nehemia',
    'Esth': 'Esta',
    'Job': 'Ayub',
    'Ps': 'Zaburi',
    'Prov': 'Ngeche',
    'Eccl': 'Eklesiastes',
    'Song': 'Wer Mamit',
    'Isa': 'Isaya',
    'Jer': 'Jeremia',
    'Lam': 'Ywagruok',
    'Ezek': 'Ezekiel',
    'Dan': 'Daniel',
    'Hos': 'Hosea',
    'Joel': 'Joel',
    'Amos': 'Amos',
    'Obad': 'Obadia',
    'Jonah': 'Jona',
    'Mic': 'Mika',
    'Nah': 'Nahum',
    'Hab': 'Habakuk',
    'Zeph': 'Zefania',
    'Hag': 'Hagai',
    'Zech': 'Zekaria',
    'Mal': 'Malaki',
    'Matt': 'Mathayo',
    'Mark': 'Mariko',
    'Luke': 'Luka',
    'John': 'Johana',
    'Acts': 'Tich Joote',
    'Rom': 'Jo-Rumi',
    '1Cor': '1 Jo-Korintho',
    '2Cor': '2 Jo-Korintho',
    'Gal': 'Jo-Galatia',
    'Eph': 'Jo-Efeso',
    'Phil': 'Jo-Filipi',
    'Col': 'Jo-Kolosai',
    '1Thess': '1 Jo-Thesalonika',
    '2Thess': '2 Jo-Thesalonika',
    '1Tim': '1 Timotheo',
    '2Tim': '2 Timotheo',
    'Titus': 'Tito',
    'Phlm': 'Filemon',
    'Heb': 'Jo-Hibrania',
    'Jas': 'Jakobo',
    '1Pet': '1 Petro',
    '2Pet': '2 Petro',
    '1John': '1 Johana',
    '2John': '2 Johana',
    '3John': '3 Johana',
    'Jude': 'Juda',
    'Rev': 'Fweny',
  };

  // --- SWAHILI MAPPING ---
  static const Map<String, String> _swahiliNames = {
    'Gen': 'Mwanzo',
    'Exod': 'Kutoka',
    'Lev': 'Mambo ya Walawi',
    'Num': 'Hesabu',
    'Deut': 'Kumbukumbu',
    'Josh': 'Yoshua',
    'Judg': 'Waamuzi',
    'Ruth': 'Ruthu',
    '1Sam': '1 Samweli',
    '2Sam': '2 Samweli',
    '1Kgs': '1 Wafalme',
    '2Kgs': '2 Wafalme',
    '1Chr': '1 Mambo ya Nyakati',
    '2Chr': '2 Mambo ya Nyakati',
    'Ezra': 'Ezra',
    'Neh': 'Nehemia',
    'Esth': 'Esta',
    'Job': 'Ayubu',
    'Ps': 'Zaburi',
    'Prov': 'Mithali',
    'Eccl': 'Mhubiri',
    'Song': 'Wimbo Ulio Bora',
    'Isa': 'Isaya',
    'Jer': 'Yeremia',
    'Lam': 'Maombolezo',
    'Ezek': 'Ezekieli',
    'Dan': 'Danieli',
    'Hos': 'Hosea',
    'Joel': 'Yoeli',
    'Amos': 'Amosi',
    'Obad': 'Obadia',
    'Jonah': 'Yona',
    'Mic': 'Mika',
    'Nah': 'Nahumu',
    'Hab': 'Habakuki',
    'Zeph': 'Sefania',
    'Hag': 'Hagai',
    'Zech': 'Zekaria',
    'Mal': 'Malaki',
    'Matt': 'Mathayo',
    'Mark': 'Marko',
    'Luke': 'Luka',
    'John': 'Yohana',
    'Acts': 'Matendo',
    'Rom': 'Warumi',
    '1Cor': '1 Wakorintho',
    '2Cor': '2 Wakorintho',
    'Gal': 'Wagalatia',
    'Eph': 'Waefeso',
    'Phil': 'Wafilipi',
    'Col': 'Wakolosai',
    '1Thess': '1 Wathesalonike',
    '2Thess': '2 Wathesalonike',
    '1Tim': '1 Timotheo',
    '2Tim': '2 Timotheo',
    'Titus': 'Tito',
    'Phlm': 'Filemoni',
    'Heb': 'Waebrania',
    'Jas': 'Yakobo',
    '1Pet': '1 Petro',
    '2Pet': '2 Petro',
    '1John': '1 Yohana',
    '2John': '2 Yohana',
    '3John': '3 Yohana',
    'Jude': 'Yuda',
    'Rev': 'Ufunuo',
  };

  static const Map<String, String> _kikuyuNames = {
    'Gen': 'Kĩambĩrĩria',
    'Exod': 'Thaama',
    'Lev': 'Alawii',
    'Num': 'Ndari',
    'Deut': 'Gũcookerithia',
    'Josh': 'Joshua',
    'Judg': 'Atiirĩrĩri',
    'Ruth': 'Ruthu',
    '1Sam': '1 Samũeli',
    '2Sam': '2 Samũeli',
    '1Kgs': '1 Athamaki',
    '2Kgs': '2 Athamaki',
    '1Chr': '1 Maũndũ Ma Matukũ Ma Tene',
    '2Chr': '2 Maũndũ ma Matukũ ma Tene',
    'Ezra': 'Ezara',
    'Neh': 'Nehemia',
    'Esth': 'Esiteri',
    'Job': 'Ayubu',
    'Ps': 'Thaburi',
    'Prov': 'Thimo',
    'Eccl': 'Kohelethu',
    'Song': 'Rwĩmbo',
    'Isa': 'Isaia',
    'Jer': 'Jeremia',
    'Lam': 'Macakaya',
    'Ezek': 'Ezekieli',
    'Dan': 'Danieli',
    'Hos': 'Hosea',
    'Joel': 'Joeli',
    'Amos': 'Amosi',
    'Obad': 'Obadia',
    'Jonah': 'Jona',
    'Mic': 'Mika',
    'Nah': 'Nahumu',
    'Hab': 'Habakuku',
    'Zeph': 'Zefania',
    'Hag': 'Hagai',
    'Zech': 'Zekaria',
    'Mal': 'Malaki',
    'Matt': 'Mathayo',
    'Mark': 'Mariko',
    'Luke': 'Luka',
    'John': 'Johana',
    'Acts': 'Atũmwo',
    'Rom': 'Aroma',
    '1Cor': '1 Akorinitho',
    '2Cor': '2 Akorinitho',
    'Gal': 'Agalatia',
    'Eph': 'Aefeso',
    'Phil': 'Afilipi',
    'Col': 'Akolosai',
    '1Thess': '1 Athesalonike',
    '2Thess': '2 Athesalonike',
    '1Tim': '1 Timotheo',
    '2Tim': '2 Timotheo',
    'Titus': 'Tito',
    'Phlm': 'Filemona',
    'Heb': 'Ahibirania',
    'Jas': 'Jakubu',
    '1Pet': '1 Petero',
    '2Pet': '2 Petero',
    '1John': '1 Johana',
    '2John': '2 Johana',
    '3John': '3 Johana',
    'Jude': 'Judasi',
    'Rev': 'Kũguũrĩrio',
  };

  static const Map<String, String> _ndebeleNames = {
    'Gen': 'UGenesisi',
    'Exod': 'U-Eksodasi',
    'Lev': 'ULevi',
    'Num': 'AmaNani',
    'Deut': 'UDutheronomi',
    'Josh': 'UJoshuwa',
    'Judg': 'Abahluleli',
    'Ruth': 'URuthe',
    '1Sam': '1 USamuyeli',
    '2Sam': '2 USamuyeli',
    '1Kgs': '1 AmaKhosi',
    '2Kgs': '2 AmaKhosi',
    '1Chr': '1 ImiLando',
    '2Chr': '2 ImiLando',
    'Ezra': 'U-Ezra',
    'Neh': 'UNehemiya',
    'Esth': 'U-Esta',
    'Job': 'UJobe',
    'Ps': 'AmaHubo',
    'Prov': 'Izaga',
    'Eccl': 'UMtshumayeli',
    'Song': 'Ingoma',
    'Isa': 'U-Isaya',
    'Jer': 'UJeremiya',
    'Lam': 'Izililo',
    'Ezek': 'UHezekhiyeli',
    'Dan': 'UDanyeli',
    'Hos': 'UHosiya',
    'Joel': 'UJoweli',
    'Amos': 'U-Amosi',
    'Obad': 'U-Obhadaya',
    'Jonah': 'UJona',
    'Mic': 'UMikha',
    'Nah': 'UNahume',
    'Hab': 'UHabhakhukhi',
    'Zeph': 'UZefaniya',
    'Hag': 'UHagayi',
    'Zech': 'UZakhariya',
    'Mal': 'UMalaki',
    'Matt': 'UMatewu',
    'Mark': 'UMakho',
    'Luke': 'ULukha',
    'John': 'UJohane',
    'Acts': 'Imisebenzi',
    'Rom': 'AbaseRoma',
    '1Cor': '1 AbaseKhorinte',
    '2Cor': '2 AbaseKhorinte',
    'Gal': 'AbaseGalathiya',
    'Eph': 'Abase-Efesu',
    'Phil': 'AbaseFiliphi',
    'Col': 'AbaseKholose',
    '1Thess': '1 AbaseThesalonika',
    '2Thess': '2 AbaseThesalonika',
    '1Tim': '1 UThimothi',
    '2Tim': '2 UThimothi',
    'Titus': 'UThithu',
    'Phlm': 'UFilimoni',
    'Heb': 'AmaHebheru',
    'Jas': 'UJakhobe',
    '1Pet': '1 UPhethro',
    '2Pet': '2 UPhethro',
    '1John': '1 UJohane',
    '2John': '2 UJohane',
    '3John': '3 UJohane',
    'Jude': 'UJuda',
    'Rev': 'Isambulo',
  };

  static const Map<String, String> _shonaNames = {
    'Gen': 'Genesisi',
    'Exod': 'Ekisodho',
    'Lev': 'Revhitiko',
    'Num': 'Numeri',
    'Deut': 'Dhuteronomi',
    'Josh': 'Joshua',
    'Judg': 'Vatongi',
    'Ruth': 'Rute',
    '1Sam': '1 Samueri',
    '2Sam': '2 Samueri',
    '1Kgs': '1 Madzimambo',
    '2Kgs': '2 Madzimambo',
    '1Chr': '1 Makoronike',
    '2Chr': '2 Makoronike',
    'Ezra': 'Ezira',
    'Neh': 'Nehemia',
    'Esth': 'Esteri',
    'Job': 'Jobho',
    'Ps': 'MAPISAREMA',
    'Prov': 'Zvirevo',
    'Eccl': 'Muparidzi',
    'Song': 'Rwiyo Rukuru rwaSoromoni',
    'Isa': 'Isaya',
    'Jer': 'Jeremia',
    'Lam': 'Kuungudza kwaJeremia',
    'Ezek': 'Ezekieri',
    'Dan': 'Dhanieri',
    'Hos': 'Hosea',
    'Joel': 'JOERE',
    'Amos': 'Amosi',
    'Obad': 'Obhadhia',
    'Jonah': 'Jona',
    'Mic': 'Mika',
    'Nah': 'Nahumi',
    'Hab': 'Habhakuki',
    'Zeph': 'Zefania',
    'Hag': 'Hagai',
    'Zech': 'Zekaria',
    'Mal': 'Maraki',
    'Matt': 'Mateo',
    'Mark': 'Mako',
    'Luke': 'Ruka',
    'John': 'Johani',
    'Acts': 'Mabasa aVapostori',
    'Rom': 'VaRoma',
    '1Cor': '1 VaKorinde',
    '2Cor': '2 VaKorinde',
    'Gal': 'VaGaratia',
    'Eph': 'VaEfeso',
    'Phil': 'VaFiripi',
    'Col': 'VaKorose',
    '1Thess': '1 VaTesaronika',
    '2Thess': '2 VaTesaronika',
    '1Tim': '1 Timoti',
    '2Tim': '2 Timoti',
    'Titus': 'Tito',
    'Phlm': 'Firimoni',
    'Heb': 'VaHebheru',
    'Jas': 'Jakobho',
    '1Pet': '1 Petro',
    '2Pet': '2 Petro',
    '1John': '1 Johani',
    '2John': '2 Johani',
    '3John': '3 Johani',
    'Jude': 'Judha',
    'Rev': 'Zvakazarurwa',
  };

  static const Map<String, String> _soliNames = {
    'Matt': 'Mateyo',
    'Mark': 'MALIKO',
    'Luke': 'LUKA',
    'John': 'Yohane',
    'Acts': 'Incito sha batumwa',
    'Rom': 'BALOMA',
    '1Cor': '1 BAKOLINTO',
    '2Cor': '2 Bakolinto',
    'Gal': 'Bagalatiya',
    'Eph': 'Baefenso',
    'Phil': 'BAFILIPI',
    'Col': 'Bakolose',
    '1Thess': '1 Batesalonika',
    '2Thess': 'Kalata ya cibili ya Paulo ku Batesalonika',
    '1Tim': 'Timoti',
    '2Tim': '2 Timoti',
    'Titus': 'Tito',
    'Phlm': 'Filimoni',
    'Heb': 'Bahebeli',
    'Jas': 'Jemusi',
    '1Pet': '1 PETULO',
    '2Pet': '2 PETULO',
    '1John': '1 Yohane',
    '2John': 'Yohane',
    '3John': 'Yohane',
    'Jude': 'Yuda',
    'Rev': 'Kuyubulula',
  };

  static const Map<String, String> _luyanaNames = {
    'Matt': 'MATEU',
    'Mark': 'MALEKA',
    'Luke': 'Luka',
    'John': 'Jowani',
    'Acts': 'Tikezo',
    'Rom': 'MALOMA',
    '1Cor': '1 MAKOLINTE',
    '2Cor': '2 MAKOLINTE',
    'Gal': 'Magalata',
    'Eph': 'Maefese',
    'Phil': 'Mafilipi',
    'Col': 'Makolose',
    '1Thess': 'Mateselonika no matatekelo',
    '2Thess': 'MATESELONIKA NO WIILI',
    '1Tim': 'Timoteya',
    '2Tim': 'Timoteya no wiili',
    'Titus': 'TITE',
    'Phlm': 'Filimoni',
    'Heb': 'Mahebelu',
    'Jas': 'Jakobo',
    '1Pet': '1Pitolosi',
    '2Pet': '2 PITOLOSI',
    '1John': '1 Jodani',
    '2John': '2 Jodani',
    '3John': '3 Jodani',
    'Jude': 'JUDA',
    'Rev': 'Sinulo',
  };

  static const Map<String, String> _sabaotNames = {
    'Matt': 'Mataayo',
    'Mark': 'Māārkō',
    'Luke': 'Luuka',
    'John': 'Yoowaana',
    'Acts': 'Yēyuutēk',
    'Rom': 'Roomeek',
    '1Cor': '1 Kōōriintēēk',
    '2Cor': '2 Kōōriintēēk',
    'Gal': 'Kalatyeek',
    'Eph': 'Ēfēēsēēk',
    'Phil': 'Filibiik',
    'Col': 'Kolosaayeek',
    '1Thess': '1 Tēēsālōōnikēēk',
    '2Thess': '2 Tēēsālōōnikēēk',
    '1Tim': '1 Tēmētēēwō',
    '2Tim': '2 Tēmētēēwō',
    'Titus': 'Tiitō',
    'Phlm': 'Filēmōōn',
    'Heb': 'Iburaneek',
    'Jas': 'Yāākōbō',
    '1Pet': '1 Bētērō',
    '2Pet': '2 Bētērō',
    '1John': '1 Yoowaana',
    '2John': '2 Yoowaana',
    '3John': '3 Yoowaana',
    'Jude': 'Yuuta',
    'Rev': 'Ng\'oong\'uutyēēt',
  };

  static const Map<String, String> _ekegusiiNames = {
    'Gen': 'Omochakano',
    'Exod': 'Okong\'anya',
    'Lev': 'Abalawi',
    'Num': 'Egetabu Kw\'omobaro',
    'Deut': 'Okoiranerera Kw\'amachiiko',
    'Josh': 'Yoshua',
    'Judg': 'Ki\'abagaambi',
    'Ruth': 'Rutu',
    '1Sam': 'Samweli',
    '2Sam': 'Samweli',
    '1Kgs': 'Ki\'abarwoti',
    '2Kgs': 'Ki\'abarwoti',
    '1Chr': 'Amang\'ana \'ebiro',
    '2Chr': 'Amang\'ana \'ebiro',
    'Ezra': 'Ezra',
    'Neh': 'Nehemia',
    'Esth': 'Esiteri',
    'Job': 'Ayubu',
    'Ps': 'Zaburi',
    'Prov': 'Ki\'emebeyano',
    'Eccl': 'Omorandia',
    'Song': 'Ogoteera Gwa Sulemani',
    'Isa': 'Isaya',
    'Jer': 'Yeremia',
    'Lam': 'Ekerero Gia Yeremia',
    'Ezek': 'Ezekieli',
    'Dan': 'Danieli',
    'Hos': 'Hosea',
    'Joel': 'Yoeli',
    'Amos': 'Amosi',
    'Obad': 'Obadia',
    'Jonah': 'Yona',
    'Mic': 'Mika',
    'Nah': 'Nahumu',
    'Hab': 'Habakuki',
    'Zeph': 'Sefania',
    'Hag': 'Hagai',
    'Zech': 'Zakaria',
    'Mal': 'Malaki',
    'Matt': 'Matayo',
    'Mark': 'Mariko',
    'Luke': 'Luka',
    'John': 'Yohana',
    'Acts': 'Ogokora Kw\'abatomwa',
    'Rom': 'Abarumi',
    '1Cor': 'Abakorinto',
    '2Cor': 'Abakorinto',
    'Gal': 'Abagalatia',
    'Eph': 'Abaefeso',
    'Phil': 'Abafilipi',
    'Col': 'Abakolosai',
    '1Thess': 'Abatesaloniki',
    '2Thess': 'Abatesaloniki',
    '1Tim': 'Timotheo',
    '2Tim': 'Timotheo',
    'Titus': 'Tito',
    'Phlm': 'Filemoni',
    'Heb': 'Abaiberania',
    'Jas': 'Yakobo',
    '1Pet': 'Petero',
    '2Pet': 'Petero',
    '1John': 'Yohana',
    '2John': 'Yohana',
    '3John': 'Yohana',
    'Jude': 'Yuda',
    'Rev': 'Okomaanoka Kwa Yohana',
  };

  static const List<String> _bookIdsOrdered = [
    "Gen",
    "Exod",
    "Lev",
    "Num",
    "Deut",
    "Josh",
    "Judg",
    "Ruth",
    "1Sam",
    "2Sam",
    "1Kgs",
    "2Kgs",
    "1Chr",
    "2Chr",
    "Ezra",
    "Neh",
    "Esth",
    "Job",
    "Ps",
    "Prov",
    "Eccl",
    "Song",
    "Isa",
    "Jer",
    "Lam",
    "Ezek",
    "Dan",
    "Hos",
    "Joel",
    "Amos",
    "Obad",
    "Jonah",
    "Mic",
    "Nah",
    "Hab",
    "Zeph",
    "Hag",
    "Zech",
    "Mal",
    "Matt",
    "Mark",
    "Luke",
    "John",
    "Acts",
    "Rom",
    "1Cor",
    "2Cor",
    "Gal",
    "Eph",
    "Phil",
    "Col",
    "1Thess",
    "2Thess",
    "1Tim",
    "2Tim",
    "Titus",
    "Phlm",
    "Heb",
    "Jas",
    "1Pet",
    "2Pet",
    "1John",
    "2John",
    "3John",
    "Jude",
    "Rev",
  ];

  Future<Database> get _db async {
    if (_database != null) return _database!;
    _database = await _initDatabase();
    return _database!;
  }

  Future<void> warmUpAllVersions() async {
    final db = await _db;
    for (final version in BibleVersion.values) {
      await _ensureVersionImported(db, version);
    }
  }

  Future<Database> _initDatabase() async {
    final dbPath = await getDatabasesPath();
    final path = join(dbPath, "bible.db");

    final exists = await databaseExists(path);

    if (!exists) {
      debugPrint("Creating new copy of database from assets...");
      try {
        await Directory(dirname(path)).create(recursive: true);
      } catch (_) {}

      ByteData data = await rootBundle.load("assets/bible.db");
      List<int> bytes = data.buffer.asUint8List(
        data.offsetInBytes,
        data.lengthInBytes,
      );
      await File(path).writeAsBytes(bytes, flush: true);
      debugPrint("Database copied successfully!");
    }

    return openDatabase(path, version: 1, readOnly: false);
  }

  Future<void> _ensureVersionImported(Database db, BibleVersion version) async {
    if (version == BibleVersion.kjv || _ensuredVersions.contains(version)) {
      return;
    }

    await db.execute(
      'CREATE TABLE IF NOT EXISTS ${version.tableName} (book TEXT, chapter INTEGER, verse INTEGER, content TEXT)',
    );

    final countResult = await db.rawQuery(
      'SELECT COUNT(*) as count FROM ${version.tableName}',
    );
    final int count = Sqflite.firstIntValue(countResult) ?? 0;

    if (count > 0) {
      _ensuredVersions.add(version);
      return;
    }

    debugPrint("Importing ${version.label}...");
    try {
      final String jsonString = await rootBundle.loadString(version.assetPath);
      final dynamic decodedData = json.decode(jsonString);
      final batch = db.batch();

      if (decodedData is Map<String, dynamic> &&
          decodedData.containsKey('BIBLEBOOK') &&
          decodedData['BIBLEBOOK'] is List) {
        _parseListStructure(decodedData, batch, version.tableName);
      } else if (decodedData is Map<String, dynamic>) {
        _parseMapStructure(decodedData, batch, version.tableName);
      } else {
        debugPrint("Unknown JSON format for ${version.label}");
      }

      await batch.commit(noResult: true);
      _ensuredVersions.add(version);
      debugPrint("Imported ${version.label} successfully!");
    } catch (e) {
      debugPrint("Error importing ${version.label}: $e");
    }
  }

  void _parseListStructure(
    Map<String, dynamic> data,
    Batch batch,
    String tableName,
  ) {
    if (!data.containsKey('BIBLEBOOK')) return;
    final List<dynamic> books = data['BIBLEBOOK'];

    for (var book in books) {
      var bookNumRaw = book['book_number'];
      int bookNum = int.tryParse(bookNumRaw.toString()) ?? 0;

      if (bookNum < 1 || bookNum > _bookIdsOrdered.length) continue;

      String bookId = _bookIdsOrdered[bookNum - 1];

      if (book['CHAPTER'] is! List) continue;
      final List<dynamic> chapters = book['CHAPTER'];

      for (var chapter in chapters) {
        var chapNumRaw = chapter['chapter_number'];
        String cleanChap = chapNumRaw.toString().replaceAll(
          RegExp(r'[^0-9]'),
          '',
        );
        int chapterNum = int.tryParse(cleanChap) ?? 0;

        if (chapterNum == 0) continue;

        if (chapter['VERSES'] is! List) continue;
        final List<dynamic> verses = chapter['VERSES'];

        for (var verse in verses) {
          var verseNumRaw = verse['verse_number'];
          var verseText = verse['verse_text'];

          String cleanVerse = verseNumRaw.toString().replaceAll(
            RegExp(r'[^0-9]'),
            '',
          );
          int verseNum = int.tryParse(cleanVerse) ?? 0;

          if (verseNum > 0 && verseText != null) {
            batch.insert(tableName, {
              'book': bookId,
              'chapter': chapterNum,
              'verse': verseNum,
              'content': verseText.toString().trim(),
            });
          }
        }
      }
    }
  }

  void _parseMapStructure(
    Map<String, dynamic> rawData,
    Batch batch,
    String tableName,
  ) {
    rawData.forEach((bookKey, chaptersMap) {
      String bookId = bookKey;
      String cleanKey = bookKey.trim().replaceAll('.', '').toLowerCase();

      if (cleanKey == 'isaya' || cleanKey == 'isaiah') {
        bookId = 'Isa';
      } else if (cleanKey == 'jeremia' || cleanKey == 'jeremiah') {
        bookId = 'Jer';
      } else {
        var match = _englishNames.entries.firstWhere(
          (e) =>
              e.value.toLowerCase() == cleanKey ||
              e.key.toLowerCase() == cleanKey,
          orElse: () => const MapEntry('', ''),
        );

        if (match.key.isEmpty) {
          match = _luoNames.entries.firstWhere(
            (e) => e.value.toLowerCase() == cleanKey,
            orElse: () => const MapEntry('', ''),
          );
        }

        if (match.key.isEmpty) {
          match = _swahiliNames.entries.firstWhere(
            (e) => e.value.toLowerCase() == cleanKey,
            orElse: () => const MapEntry('', ''),
          );
        }

        if (match.key.isEmpty) {
          match = _kikuyuNames.entries.firstWhere(
            (e) => e.value.toLowerCase() == cleanKey,
            orElse: () => const MapEntry('', ''),
          );
        }

        if (match.key.isEmpty) {
          match = _ndebeleNames.entries.firstWhere(
            (e) => e.value.toLowerCase() == cleanKey,
            orElse: () => const MapEntry('', ''),
          );
        }

        if (match.key.isEmpty) {
          match = _shonaNames.entries.firstWhere(
            (e) => e.value.toLowerCase() == cleanKey,
            orElse: () => const MapEntry('', ''),
          );
        }

        if (match.key.isEmpty) {
          match = _soliNames.entries.firstWhere(
            (e) => e.value.toLowerCase() == cleanKey,
            orElse: () => const MapEntry('', ''),
          );
        }

        if (match.key.isEmpty) {
          match = _luyanaNames.entries.firstWhere(
            (e) => e.value.toLowerCase() == cleanKey,
            orElse: () => const MapEntry('', ''),
          );
        }

        if (match.key.isEmpty) {
          match = _sabaotNames.entries.firstWhere(
            (e) => e.value.toLowerCase() == cleanKey,
            orElse: () => const MapEntry('', ''),
          );
        }

        if (match.key.isEmpty) {
          match = _ekegusiiNames.entries.firstWhere(
            (e) => e.value.toLowerCase() == cleanKey,
            orElse: () => const MapEntry('', ''),
          );
        }

        if (match.key.isNotEmpty) {
          bookId = match.key;
        }
      }

      if (chaptersMap is Map) {
        chaptersMap.forEach((chapterNumStr, versesMap) {
          String cleanChapterStr = chapterNumStr.toString().replaceAll(
            RegExp(r'[^0-9]'),
            '',
          );
          int chapter = int.tryParse(cleanChapterStr) ?? 0;

          if (versesMap is Map) {
            versesMap.forEach((verseNumStr, text) {
              String cleanVerseStr = verseNumStr.toString().replaceAll(
                RegExp(r'[^0-9]'),
                '',
              );
              int verse = int.tryParse(cleanVerseStr) ?? 0;

              if (chapter > 0 && verse > 0) {
                batch.insert(tableName, {
                  'book': bookId,
                  'chapter': chapter,
                  'verse': verse,
                  'content': text.toString().trim(),
                });
              }
            });
          }
        });
      }
    });
  }

  String _getStandardBookId(String inputName) {
    // Normalize input (e.g., "phil" or "Philippians")
    String cleanInput = inputName.trim().replaceAll('.', '');

    // 1. Check if it's already a standard key (case-insensitive)
    // This catches "Phil" or "Matt" directly
    for (var key in _englishNames.keys) {
      if (key.toLowerCase() == cleanInput.toLowerCase()) return key;
    }

    // 2. Check English Names ("Philippians" -> "Phil")
    var match = _englishNames.entries.firstWhere(
      (e) => e.value.toLowerCase() == cleanInput.toLowerCase(),
      orElse: () => const MapEntry('', ''),
    );
    if (match.key.isNotEmpty) return match.key;

    // 3. Check Luo/Swahili Names
    var luoMatch = _luoNames.entries.firstWhere(
      (e) => e.value.toLowerCase() == cleanInput.toLowerCase(),
      orElse: () => const MapEntry('', ''),
    );
    if (luoMatch.key.isNotEmpty) return luoMatch.key;

    var swahiliMatch = _swahiliNames.entries.firstWhere(
      (e) => e.value.toLowerCase() == cleanInput.toLowerCase(),
      orElse: () => const MapEntry('', ''),
    );
    if (swahiliMatch.key.isNotEmpty) return swahiliMatch.key;

    // 4. Check New Localised Names
    var kikuyuMatch = _kikuyuNames.entries.firstWhere(
      (e) => e.value.toLowerCase() == cleanInput.toLowerCase(),
      orElse: () => const MapEntry('', ''),
    );
    if (kikuyuMatch.key.isNotEmpty) return kikuyuMatch.key;

    var ndebeleMatch = _ndebeleNames.entries.firstWhere(
      (e) => e.value.toLowerCase() == cleanInput.toLowerCase(),
      orElse: () => const MapEntry('', ''),
    );
    if (ndebeleMatch.key.isNotEmpty) return ndebeleMatch.key;

    var shonaMatch = _shonaNames.entries.firstWhere(
      (e) => e.value.toLowerCase() == cleanInput.toLowerCase(),
      orElse: () => const MapEntry('', ''),
    );
    if (shonaMatch.key.isNotEmpty) return shonaMatch.key;

    var soliMatch = _soliNames.entries.firstWhere(
      (e) => e.value.toLowerCase() == cleanInput.toLowerCase(),
      orElse: () => const MapEntry('', ''),
    );
    if (soliMatch.key.isNotEmpty) return soliMatch.key;

    var luyanaMatch = _luyanaNames.entries.firstWhere(
      (e) => e.value.toLowerCase() == cleanInput.toLowerCase(),
      orElse: () => const MapEntry('', ''),
    );
    if (luyanaMatch.key.isNotEmpty) return luyanaMatch.key;

    var sabaotMatch = _sabaotNames.entries.firstWhere(
      (e) => e.value.toLowerCase() == cleanInput.toLowerCase(),
      orElse: () => const MapEntry('', ''),
    );
    if (sabaotMatch.key.isNotEmpty) return sabaotMatch.key;

    var ekegusiiMatch = _ekegusiiNames.entries.firstWhere(
      (e) => e.value.toLowerCase() == cleanInput.toLowerCase(),
      orElse: () => const MapEntry('', ''),
    );
    if (ekegusiiMatch.key.isNotEmpty) return ekegusiiMatch.key;

    return inputName; // Fallback
  }

  Future<List<Map<String, dynamic>>> fetchBooks({
    BibleVersion version = BibleVersion.kjv,
  }) async {
    final db = await _db;
    await _ensureVersionImported(db, version);
    final String table = version == BibleVersion.kjv ? 'bible' : version.tableName;
    final List<Map<String, dynamic>> rawMaps = await db.rawQuery(
      'SELECT DISTINCT book FROM $table',
    );
    final Set<String> dbBookKeys = rawMaps
        .map((m) => m['book'] as String)
        .toSet();
    List<Map<String, dynamic>> sortedList = [];

    Map<String, String> nameMap = _englishNames;
    if (version == BibleVersion.luo) nameMap = _luoNames;
    if (version == BibleVersion.swahili || version == BibleVersion.suv) {
      nameMap = _swahiliNames;
    }
    if (version == BibleVersion.kikuyu) nameMap = _kikuyuNames;
    if (version == BibleVersion.ndebele) nameMap = _ndebeleNames;
    if (version == BibleVersion.shona) nameMap = _shonaNames;
    if (version == BibleVersion.soli) nameMap = _soliNames;
    if (version == BibleVersion.luyana) nameMap = _luyanaNames;
    if (version == BibleVersion.sabaot) nameMap = _sabaotNames;
    if (version == BibleVersion.ekegusiiBible) nameMap = _ekegusiiNames;

    _englishNames.forEach((standardKey, defaultName) {
      if (dbBookKeys.contains(standardKey)) {
        String displayName = nameMap[standardKey] ?? defaultName;
        sortedList.add({
          'id': standardKey,
          'name': displayName,
          'nameLong': displayName,
          'abbreviation': standardKey,
        });
        dbBookKeys.remove(standardKey);
      }
    });

    return sortedList;
  }

  Future<List<Map<String, dynamic>>> fetchChapters(
    String bookId, {
    BibleVersion version = BibleVersion.kjv,
  }) async {
    final db = await _db;
    await _ensureVersionImported(db, version);
    String standardId = _getStandardBookId(bookId);
    final String table = version == BibleVersion.kjv ? 'bible' : version.tableName;

    final List<Map<String, dynamic>> result = await db.rawQuery(
      'SELECT DISTINCT chapter FROM $table WHERE book = ? ORDER BY chapter ASC',
      [standardId],
    );

    return List.generate(result.length, (i) {
      final chapterNum = result[i]['chapter'].toString();
      return {
        'id': '$standardId.$chapterNum',
        'number': chapterNum,
        'reference': '$bookId $chapterNum',
      };
    });
  }

  Future<List<Map<String, String>>> fetchChapterVerses(
    String chapterId, {
    BibleVersion version = BibleVersion.kjv,
  }) async {
    final int lastDotIndex = chapterId.lastIndexOf('.');
    if (lastDotIndex == -1) return [];

    String bookName = chapterId.substring(0, lastDotIndex);
    final String chapterNum = chapterId.substring(lastDotIndex + 1);

    bookName = _getStandardBookId(bookName);

    final db = await _db;
    await _ensureVersionImported(db, version);
    final List<Map<String, dynamic>> maps = await db.query(
      version.tableName,
      columns: ['verse', 'content'],
      where: 'book = ? AND chapter = ?',
      whereArgs: [bookName, chapterNum],
      orderBy: 'verse ASC',
    );

    return List.generate(maps.length, (i) {
      String rawContent = maps[i]['content'].toString();
      String cleanText = rawContent.replaceAll(RegExp(r'<[^>]*>'), '');
      return {'number': maps[i]['verse'].toString(), 'text': cleanText.trim()};
    });
  }

  // --- ✅ 2. UPDATED SEARCH with TESTAMENT FILTER ---
  Future<List<Map<String, dynamic>>> searchVerses(
    String query, {
    String? bookId,
    BibleVersion version = BibleVersion.kjv,
    String testament = 'ALL', // Options: 'ALL', 'OT', 'NT'
  }) async {
    final db = await _db;
    await _ensureVersionImported(db, version);

    String cleanQuery = query.replaceAll(RegExp(r'[^\w\s]'), '').trim();
    if (cleanQuery.isEmpty) return [];
    List<String> keywords = cleanQuery.split(RegExp(r'\s+'));

    StringBuffer sqlBuilder = StringBuffer(
      "SELECT * FROM ${version.tableName} WHERE 1=1",
    );
    List<dynamic> args = [];

    // 1. Keyword Search
    for (String word in keywords) {
      sqlBuilder.write(" AND content LIKE ?");
      args.add('%$word%');
    }

    // 2. Specific Book Filter
    if (bookId != null && bookId != 'ALL') {
      String standardId = _getStandardBookId(bookId);
      sqlBuilder.write(" AND book = ?");
      args.add(standardId);
    }

    // 3. ✅ TESTAMENT FILTER LOGIC
    if (testament == 'OT') {
      final placeholders = List.filled(otBooks.length, '?').join(',');
      sqlBuilder.write(" AND book IN ($placeholders)");
      args.addAll(otBooks);
    } else if (testament == 'NT') {
      final placeholders = List.filled(ntBooks.length, '?').join(',');
      sqlBuilder.write(" AND book IN ($placeholders)");
      args.addAll(ntBooks);
    }

    sqlBuilder.write(" LIMIT 100");

    final List<Map<String, dynamic>> results = await db.rawQuery(
      sqlBuilder.toString(),
      args,
    );

    Map<String, String> nameMap = _englishNames;
    if (version == BibleVersion.luo) nameMap = _luoNames;
    if (version == BibleVersion.swahili || version == BibleVersion.suv) {
      nameMap = _swahiliNames;
    }
    if (version == BibleVersion.kikuyu) nameMap = _kikuyuNames;
    if (version == BibleVersion.ndebele) nameMap = _ndebeleNames;
    if (version == BibleVersion.shona) nameMap = _shonaNames;
    if (version == BibleVersion.soli) nameMap = _soliNames;
    if (version == BibleVersion.luyana) nameMap = _luyanaNames;
    if (version == BibleVersion.sabaot) nameMap = _sabaotNames;
    if (version == BibleVersion.ekegusiiBible) nameMap = _ekegusiiNames;

    return results
        .map<Map<String, dynamic>>((row) {
          String rawContent = row['content'].toString();
          String cleanText = rawContent.replaceAll(RegExp(r'<[^>]*>'), '');

          final niceBookName = nameMap[row['book']] ?? row['book'];

          return {
            'bookId': row['book'],
            'chapter': row['chapter'],
            'verse': row['verse'],
            'bookName': niceBookName,
            'chapterId': "${row['book']}.${row['chapter']}",
            'verseNum': row['verse'],
            'reference': "$niceBookName ${row['chapter']}:${row['verse']}",
            'text': cleanText,
          };
        })
        .where((row) {
          return SearchHighlightHelper.countMatches(
                (row['text'] ?? '').toString(),
                query,
              ) >
              0;
        })
        .toList();
  }
}
