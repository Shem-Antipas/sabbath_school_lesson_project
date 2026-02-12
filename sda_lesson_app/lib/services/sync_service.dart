import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import '../database/db_helper.dart';
import '../models/quarterly.dart';

class SyncService {
  static Future<void> syncToLocal(List<Quarterly> remoteList) async {
    final db = DBHelper();
    for (var quarterly in remoteList) {
      // 1. Save metadata to SQLite
      await db.insertQuarterly(quarterly);

      // 2. Pre-cache the image (downloads it to local storage)
      // This ensures the image is available offline
      await DefaultCacheManager().downloadFile(quarterly.fullCoverUrl);
    }
  }
}