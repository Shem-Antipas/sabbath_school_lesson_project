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
      version: 1,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE quarterlies(
            id TEXT PRIMARY KEY,
            title TEXT,
            description TEXT,
            human_date TEXT,
            cover TEXT,
            fullCoverUrl TEXT
          )
        ''');
      },
    );
  }

  Future<void> insertQuarterly(Quarterly q) async {
    final db = await database;
    await db.insert('quarterlies', {
      'id': q.id,
      'title': q.title,
      'description': q.description,
      'human_date': q.humanDate,
      'cover': q.coverUrl,
      'fullCoverUrl': q.fullCoverUrl,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<List<Quarterly>> getStoredQuarterlies() async {
    final db = await database;
    final List<Map<String, dynamic>> maps = await db.query('quarterlies');
    return List.generate(maps.length, (i) => Quarterly.fromJson(maps[i]));
  }
}