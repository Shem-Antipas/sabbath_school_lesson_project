import 'package:flutter_test/flutter_test.dart';
import 'package:sda_lesson_app/utils/search_highlight_helper.dart';

void main() {
  group('SearchHighlightHelper', () {
    test('prefers a multi-word phrase over individual keyword hits', () {
      const text =
          'Those who talk of sanctification. '
          'Those who are really seeking to perfect Christian character.';
      const query = 'Those who are really seeking to perfect Christian';

      final ranges = SearchHighlightHelper.ranges(text, query);

      expect(ranges, hasLength(1));
      expect(text.substring(ranges.single.start, ranges.single.end), query);
    });

    test(
      'can suppress token fallback when a phrase match exists elsewhere',
      () {
        const text = 'Those who talk of sanctification.';
        const query = 'Those who are really seeking to perfect Christian';

        final ranges = SearchHighlightHelper.ranges(
          text,
          query,
          allowKeywordFallback: false,
        );

        expect(ranges, isEmpty);
      },
    );

    test('does not match a token inside a longer word', () {
      const text = 'Perfect character is different from perfection.';

      final ranges = SearchHighlightHelper.ranges(text, 'perfect');

      expect(ranges, hasLength(1));
      expect(text.substring(ranges.single.start, ranges.single.end), 'Perfect');
    });

    test('matches phrase terms across line breaks', () {
      const text =
          'Those who are really seeking to\nperfect Christian character.';

      final ranges = SearchHighlightHelper.ranges(
        text,
        'Those who are really seeking to perfect Christian',
      );

      expect(ranges, hasLength(1));
      expect(
        text.substring(ranges.single.start, ranges.single.end),
        'Those who are really seeking to\nperfect Christian',
      );
    });
  });
}
