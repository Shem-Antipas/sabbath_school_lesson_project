import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

class PdfLessonCacheService {
  final String cacheFolderName;

  const PdfLessonCacheService({this.cacheFolderName = 'aij_pdf_lessons'});

  String stableCacheKey(String value) {
    var hash = 0x811c9dc5;
    for (final unit in value.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0xffffffff;
    }
    return hash.toUnsigned(32).toRadixString(16);
  }

  Future<File> cacheFileForUrl(String pdfUrl) async {
    final directory = await getApplicationCacheDirectory();
    final pdfDir = Directory('${directory.path}/$cacheFolderName');
    await pdfDir.create(recursive: true);
    return File('${pdfDir.path}/${stableCacheKey(pdfUrl)}.pdf');
  }

  Future<bool> isCached(String pdfUrl) async {
    final file = await cacheFileForUrl(pdfUrl);
    return file.existsSync() && file.lengthSync() > 0;
  }

  Future<File> getCachedOrDownload(
    String pdfUrl, {
    Map<String, String>? headers,
    void Function(double progress)? onProgress,
  }) async {
    final file = await cacheFileForUrl(pdfUrl);
    if (file.existsSync() && file.lengthSync() > 0) return file;

    final client = http.Client();
    final request = http.Request('GET', Uri.parse(pdfUrl));
    if (headers != null) {
      request.headers.addAll(headers);
    }
    final response = await client
        .send(request)
        .timeout(const Duration(minutes: 5));

    if (response.statusCode < 200 || response.statusCode >= 300) {
      client.close();
      throw Exception('PDF download failed (${response.statusCode})');
    }

    final sink = file.openWrite();
    var received = 0;
    final total = response.contentLength ?? 0;
    try {
      await for (final chunk in response.stream) {
        received += chunk.length;
        sink.add(chunk);
        if (total > 0) onProgress?.call((received / total).clamp(0.0, 1.0));
      }
    } finally {
      await sink.close();
      client.close();
    }

    onProgress?.call(1);
    return file;
  }
}
