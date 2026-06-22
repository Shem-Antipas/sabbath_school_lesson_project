import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class LocalAssetImage extends StatelessWidget {
  final String assetPath;
  final BoxFit? fit;
  final AlignmentGeometry alignment;
  final double? width;
  final double? height;
  final Color? color;
  final ImageErrorWidgetBuilder? errorBuilder;

  const LocalAssetImage(
    this.assetPath, {
    super.key,
    this.fit,
    this.alignment = Alignment.center,
    this.width,
    this.height,
    this.color,
    this.errorBuilder,
  });

  static Future<Set<String>>? _assetManifestFuture;

  static Future<Set<String>> _assetManifest() {
    return _assetManifestFuture ??=
        AssetManifest.loadFromAssetBundle(rootBundle)
            .then((manifest) => manifest.listAssets().toSet());
  }

  static String? _resolvePath(String path, Set<String> assets) {
    final trimmed = path.trim();
    if (assets.contains(trimmed)) return trimmed;

    final decoded = _safeDecode(trimmed);
    if (assets.contains(decoded)) return decoded;

    if (trimmed.startsWith('assets/Images/')) {
      final lower = 'assets/images/${trimmed.substring(14)}';
      if (assets.contains(lower)) return lower;
    }

    return null;
  }

  static String _safeDecode(String path) {
    try {
      return Uri.decodeFull(path);
    } catch (_) {
      return path;
    }
  }

  Widget _fallback(BuildContext context, Object error, StackTrace? stackTrace) {
    final builder = errorBuilder;
    if (builder != null) return builder(context, error, stackTrace);
    return const SizedBox.shrink();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Set<String>>(
      future: _assetManifest(),
      builder: (context, snapshot) {
        final assets = snapshot.data;
        final resolved =
            assets == null ? assetPath.trim() : _resolvePath(assetPath, assets);

        if (assets != null && resolved == null) {
          if (kDebugMode) {
            debugPrint('Local asset missing from manifest: $assetPath');
          }
          return _fallback(context, assetPath, null);
        }

        return Image.asset(
          resolved ?? assetPath.trim(),
          fit: fit,
          alignment: alignment,
          width: width,
          height: height,
          color: color,
          errorBuilder: _fallback,
        );
      },
    );
  }
}
