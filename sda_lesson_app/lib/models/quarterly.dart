import 'package:json_annotation/json_annotation.dart';

part 'quarterly.g.dart';

@JsonSerializable()
class Quarterly {
  final String id;
  final String title;
  final String description;
  final String group;

  @JsonKey(name: 'human_date')
  final String humanDate;

  @JsonKey(name: 'cover')
  final String coverUrl;

  Quarterly({
    required this.id,
    required this.title,
    required this.description,
    this.group = '',
    required this.humanDate,
    required this.coverUrl,
  });

  factory Quarterly.fromJson(Map<String, dynamic> json) =>
      _$QuarterlyFromJson(json);

  // --- ADD THIS GETTER TO FIX IMAGES ---
  String get fullCoverUrl {
    String sanitize(String value) {
      final trimmed = value.trim();
      if (trimmed.isEmpty) return '';
      if (trimmed.startsWith('/')) {
        return "https://sabbath-school.adventech.io$trimmed";
      }
      return trimmed;
    }

    String idTail(String rawId) {
      return rawId.contains('/') ? rawId.split('/').last : rawId;
    }

    bool isPrimaryContainer(String rawId) {
      final clean = rawId.contains('/') ? rawId.split('/').last : rawId;
      return RegExp(r'^\d{4}-\d{2}-pr$').hasMatch(clean);
    }

    bool isKindergartenContainer(String rawId) {
      final clean = rawId.contains('/') ? rawId.split('/').last : rawId;
      return RegExp(r'^\d{4}-\d{2}-kd$').hasMatch(clean);
    }

    bool looksLikeImageUrl(String url) {
      if (url.isEmpty) return false;
      final lower = url.toLowerCase().split('?').first;
      return lower.endsWith('.png') ||
          lower.endsWith('.jpg') ||
          lower.endsWith('.jpeg') ||
          lower.endsWith('.webp') ||
          lower.contains('/cover.');
    }

    bool isAijPrimaryOrKindergartenGuide(String rawId) {
      final lower = rawId.toLowerCase();
      return lower.contains('aijpr') || lower.contains('aijkd');
    }

    bool looksLikeLeafAutoCoverUrl(String url, String rawId) {
      final lowerUrl = url.toLowerCase();
      final lowerTail = idTail(rawId).toLowerCase();
      return (lowerUrl.contains('/api/v1/') || lowerUrl.contains('/api/v2/')) &&
          lowerUrl.contains('/$lowerTail/') &&
          lowerUrl.contains('/cover.');
    }

    String fallbackCoverForId(String idRaw) {
      String langFromId(String rawId) {
        final normalized = rawId.trim().replaceAll(RegExp(r'^/+|/+$'), '');
        if (normalized.isEmpty) return 'en';
        final parts = normalized.split('/');
        if (parts.length > 1 && RegExp(r'^[a-z]{2}$').hasMatch(parts.first)) {
          return parts.first.toLowerCase();
        }
        return 'en';
      }

      String slugFromId(String rawId) {
        final normalized = rawId.trim().replaceAll(RegExp(r'^/+|/+$'), '');
        if (normalized.isEmpty) return '';
        final parts = normalized.split('/');
        return parts.isEmpty ? normalized : parts.last;
      }

      String? expectedAijCover(String slug) {
        switch (slug) {
          case '2026-01-zaijprsg':
            return "https://sabbath-school-resources-assets.adventech.io/en/aij/2026-01-pr/assets/cover.png";
          case '2026-01-yaijprtgtg':
            return "https://sabbath-school-resources-assets.adventech.io/en/aij/2026-01-pr-tg/assets/cover.png";
          case '2026-01-zaijkdsg':
            return "https://sabbath-school-resources-assets.adventech.io/en/aij/2026-01-kd/assets/cover.png";
          case '2026-01-yaijkdtgtg':
            return "https://sabbath-school-resources-assets.adventech.io/en/aij/2026-01-kd-tg/assets/cover.png";
          case '2026-01-pr':
            return "https://sabbath-school-resources-assets.adventech.io/en/aij/2026-01-pr/assets/cover.png";
          case '2026-01-pr-tg':
            return "https://sabbath-school-resources-assets.adventech.io/en/aij/2026-01-pr-tg/assets/cover.png";
          case '2026-01-kd':
            return "https://sabbath-school-resources-assets.adventech.io/en/aij/2026-01-kd/assets/cover.png";
          case '2026-01-kd-tg':
            return "https://sabbath-school-resources-assets.adventech.io/en/aij/2026-01-kd-tg/assets/cover.png";
          default:
            return null;
        }
      }

      final slug = slugFromId(idRaw);
      final lower = slug.toLowerCase();
      final lang = langFromId(idRaw);
      final explicit = expectedAijCover(lower);
      if (explicit != null) return explicit;

      if (isKindergartenContainer(lower) ||
          isPrimaryContainer(lower) ||
          lower.contains('aijkd') ||
          lower.contains('aijpr') ||
          lower.contains('aijbb') ||
          lower.contains('zaij') ||
          lower.contains('yaij') ||
          lower.contains('bb')) {
        return "https://sabbath-school.adventech.io/resources/$lang/aij/$slug/cover.png";
      }

      if (slug.isEmpty) return '';
      return "https://sabbath-school.adventech.io/api/v1/$lang/$slug/cover.png";
    }

    // 1. If the API already gives a full link (http...), use it.
    final normalizedCover = sanitize(coverUrl);
    final isAijPkGuide = isAijPrimaryOrKindergartenGuide(id);

    if (normalizedCover.isEmpty &&
        (isAijPkGuide || id.toLowerCase().contains('aijbb'))) {
      return fallbackCoverForId(id);
    }

    if (normalizedCover.startsWith('http') &&
        looksLikeImageUrl(normalizedCover)) {
      if (isAijPkGuide && looksLikeLeafAutoCoverUrl(normalizedCover, id)) {
        return fallbackCoverForId(id);
      }
      return normalizedCover;
    }

    // 1b. Use fallback for malformed/non-image URLs.
    if (normalizedCover.startsWith('http') &&
        !looksLikeImageUrl(normalizedCover)) {
      return fallbackCoverForId(id);
    }

    // 2. Otherwise, construct the full URL using the official CDN.
    // The format is: https://sabbath-school.adventech.io/api/v1/<ID>/cover.png
    if (isAijPkGuide || id.toLowerCase().contains('aijbb')) {
      return fallbackCoverForId(id);
    }

    final generated =
        "https://sabbath-school.adventech.io/api/v1/$id/cover.png";
    if (looksLikeImageUrl(generated)) {
      return generated;
    }

    return fallbackCoverForId(id);
  }
}
