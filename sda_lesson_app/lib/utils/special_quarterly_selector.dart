import '../models/quarterly.dart';

List<String> specialQuarterlyKeywords(String kind) {
  switch (kind) {
    case 'inverse':
      return const ['inverse', 'invers', 'young adult', 'collegiate'];
    case 'cornerstone':
      return const ['cornerstone', 'cornerstone connections'];
    case 'realtime':
      return const ['real time', 'real-time', 'realtime', 'rtf'];
    default:
      return const [];
  }
}

bool specialQuarterlyMatches(Quarterly quarterly, String kind) {
  final title = quarterly.title.toLowerCase();
  final id = quarterly.id.toLowerCase();
  final group = quarterly.group.toLowerCase();
  final haystack = '$id $title $group';

  switch (kind) {
    case 'inverse':
      if (haystack.contains('inverse') ||
          haystack.contains('invers') ||
          haystack.contains('young adult') ||
          haystack.contains('collegiate') ||
          RegExp(r'(^|[-_/])(cq|inv)($|[-_/])').hasMatch(id)) {
        return true;
      }
      break;
    case 'cornerstone':
      if (haystack.contains('cornerstone') ||
          RegExp(r'(^|[-_/])cc($|[-_/])').hasMatch(id)) {
        return true;
      }
      break;
    case 'realtime':
      if (haystack.contains('real time') ||
          haystack.contains('real-time') ||
          haystack.contains('realtime') ||
          RegExp(r'(^|[-_/])rtf?($|[-_/])').hasMatch(id)) {
        return true;
      }
      break;
  }

  return false;
}

Quarterly? selectBestSpecialQuarterly(
  Iterable<Quarterly> quarterlies,
  String kind,
) {
  final keywords = specialQuarterlyKeywords(kind);
  Quarterly? bestMatch;
  var bestScore = 0;

  for (final quarterly in quarterlies) {
    if (!specialQuarterlyMatches(quarterly, kind)) continue;

    final title = quarterly.title.toLowerCase();
    final id = quarterly.id.toLowerCase();
    final group = quarterly.group.toLowerCase();

    var score = 0;
    for (final keyword in keywords) {
      final lower = keyword.toLowerCase();
      if (title.contains(lower)) score += 12;
      if (id.contains(lower)) score += 8;
      if (group.contains(lower)) score += 4;
    }

    if (kind == 'inverse' &&
        RegExp(r'(^|[-_/])(cq|inv)($|[-_/])').hasMatch(id)) {
      score += 10;
    }

    if (kind == 'cornerstone' && RegExp(r'(^|[-_/])cc($|[-_/])').hasMatch(id)) {
      score += 10;
    }

    if (kind == 'realtime' && RegExp(r'(^|[-_/])rtf?($|[-_/])').hasMatch(id)) {
      score += 10;
    }

    if (score > 0) score += _quarterCurrencyScore(id);

    if (score > bestScore) {
      bestScore = score;
      bestMatch = quarterly;
    }
  }

  return bestScore > 0 ? bestMatch : null;
}

int _quarterCurrencyScore(String idRaw) {
  final candidate = _quarterIndexFromId(idRaw);
  if (candidate == null) return 0;

  final current = _currentQuarterIndex(DateTime.now());
  final delta = candidate - current;
  if (delta == 0) return 100;
  if (delta < 0) return (48 - ((-delta) * 6)).clamp(0, 48).toInt();

  // Pre-published future quarterlies should not beat the current study.
  return (16 - (delta * 6)).clamp(0, 16).toInt();
}

int _currentQuarterIndex(DateTime date) {
  final quarter = ((date.month - 1) ~/ 3) + 1;
  return (date.year * 4) + quarter;
}

int? _quarterIndexFromId(String idRaw) {
  final match = RegExp(r'(\d{4})-(\d{2})').firstMatch(idRaw.toLowerCase());
  if (match == null) return null;

  final year = int.tryParse(match.group(1) ?? '');
  final quarter = int.tryParse(match.group(2) ?? '');
  if (year == null || quarter == null || quarter < 1 || quarter > 4) {
    return null;
  }

  return (year * 4) + quarter;
}
