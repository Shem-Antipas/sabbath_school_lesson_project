import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';
import '../models/quarterly.dart';

class DBHelper {
  static final DBHelper _instance = DBHelper._internal();
  factory DBHelper() => _instance;
  DBHelper._internal();

  static Database? _database;

  Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDB();
    return _database!;
  }

  Future<Database> _initDB() async {
    String path = join(await getDatabasesPath(), 'library.db');
    return await openDatabase(
      path,
      version: 3,
      onCreate: (db, version) async {
        await _createQuarterliesTable(db);
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          final columns = await db.rawQuery('PRAGMA table_info(quarterlies)');
          final hasGroup = columns.any(
            (column) => column['name'] == 'group_name',
          );
          if (!hasGroup) {
            await db.execute(
              'ALTER TABLE quarterlies ADD COLUMN group_name TEXT',
            );
          }
        }
        if (oldVersion < 3) {
          await _migrateQuarterliesToLanguageScopedCache(db);
        }
      },
    );
  }

  Future<void> _createQuarterliesTable(Database db) async {
    await db.execute('''
      CREATE TABLE quarterlies(
        id TEXT,
        lang TEXT NOT NULL DEFAULT 'en',
        title TEXT,
        description TEXT,
        group_name TEXT,
        human_date TEXT,
        cover TEXT,
        fullCoverUrl TEXT,
        PRIMARY KEY (id, lang)
      )
    ''');
  }

  Future<void> _migrateQuarterliesToLanguageScopedCache(Database db) async {
    await db.execute('''
      CREATE TABLE quarterlies_new(
        id TEXT,
        lang TEXT NOT NULL DEFAULT 'en',
        title TEXT,
        description TEXT,
        group_name TEXT,
        human_date TEXT,
        cover TEXT,
        fullCoverUrl TEXT,
        PRIMARY KEY (id, lang)
      )
    ''');

    await db.execute('''
      INSERT OR REPLACE INTO quarterlies_new(
        id,
        lang,
        title,
        description,
        group_name,
        human_date,
        cover,
        fullCoverUrl
      )
      SELECT
        id,
        'en',
        title,
        description,
        group_name,
        human_date,
        cover,
        fullCoverUrl
      FROM quarterlies
    ''');

    await db.execute('DROP TABLE quarterlies');
    await db.execute('ALTER TABLE quarterlies_new RENAME TO quarterlies');
  }

  Future<void> insertQuarterly(Quarterly q, {String language = 'en'}) async {
    final db = await database;
    await db.insert('quarterlies', {
      'id': q.id,
      'lang': language,
      'title': q.title,
      'description': q.description,
      'group_name': q.group,
      'human_date': q.humanDate,
      'cover': q.coverUrl,
      'fullCoverUrl': q.fullCoverUrl,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<List<Quarterly>> getStoredQuarterlies({String? language}) async {
    final db = await database;
    final List<Map<String, dynamic>> maps = await db.query(
      'quarterlies',
      where: language == null ? null : 'lang = ?',
      whereArgs: language == null ? null : [language],
    );
    final quarterlies = List.generate(maps.length, (i) {
      final row = Map<String, dynamic>.from(maps[i]);
      row['group'] = row['group_name'] ?? row['group'] ?? '';
      return Quarterly.fromJson(row);
    });
    quarterlies.sort(_compareQuarterliesForLibrary);
    return quarterlies;
  }

  int _compareQuarterliesForLibrary(Quarterly a, Quarterly b) {
    final bQuarter = _quarterSortKey(b.id);
    final aQuarter = _quarterSortKey(a.id);
    if (bQuarter != aQuarter) return bQuarter.compareTo(aQuarter);

    final aCategory = _categoryPriority(a);
    final bCategory = _categoryPriority(b);
    if (aCategory != bCategory) return aCategory.compareTo(bCategory);

    return a.title.toLowerCase().compareTo(b.title.toLowerCase());
  }

  int _quarterSortKey(String idRaw) {
    final match = RegExp(r'(\d{4})-(\d{2})').firstMatch(idRaw.toLowerCase());
    if (match == null) return 0;
    final year = int.tryParse(match.group(1) ?? '') ?? 0;
    final quarter = int.tryParse(match.group(2) ?? '') ?? 0;
    return (year * 10) + quarter;
  }

  int _categoryPriority(Quarterly quarterly) {
    final value = '${quarterly.id} ${quarterly.title} ${quarterly.group}'
        .toLowerCase();
    if (value.contains('alive in jesus') ||
        value.contains('aij') ||
        value.contains('junior') ||
        value.contains('powerpoint') ||
        value.contains('primary') ||
        value.contains('kindergarten') ||
        value.contains('beginner') ||
        value.contains('baby') ||
        value.contains('babies') ||
        value.contains('cornerstone') ||
        value.contains('real time') ||
        value.contains('real-time') ||
        value.contains('realtime') ||
        RegExp(
          r'(^|[-_/])(pr|kd|bg|bb|pp|jr|cc|rtf?)($|[-_/])',
        ).hasMatch(quarterly.id.toLowerCase())) {
      return 4;
    }
    if (value.contains('easy')) return 1;
    if (value.contains('inverse') ||
        value.contains('young adult') ||
        value.contains('-cq') ||
        value.endsWith('cq')) {
      return 2;
    }
    return 0;
  }
}
