import 'package:tmt_cio/design.dart';
import 'package:tmt_cio/main.dart' show marketIndex;
import 'package:flutter_test/flutter_test.dart';
import 'package:tmt_cio/chain.dart';
import 'package:tmt_cio/market.dart';

void main() {
  test(
    'ALL sentiment colors and labels match boundaries in either palette',
    () {
      expect(marketIndex(2), 0);
      expect(marketIndex(3), 3);
      for (final dark in [false, true]) {
        final p = InkSet(dark);
        for (final (value, label, color) in [
          (20.0, 'POSITIVE', p.green),
          (-20.0, 'NEGATIVE', p.red),
          (0.0, 'NEUTRAL', p.neutral),
          (-19.99, 'NEUTRAL', p.neutral),
          (19.99, 'NEUTRAL', p.neutral),
        ]) {
          expect(sentiment(value).toUpperCase(), label);
          expect(p.mood(value), color);
        }
      }
    },
  );
  test(
    '15-minute IST slots keep latest per index and include market close',
    () {
      final s = CioSession();
      for (final t in [0, 2, 1, 3, 75]) {
        s.add(0, sample(0, t, 0, 14), 'a');
      }
      s.add(1, sample(1, 2, 0, 14), 'b');
      expect(s.rows.keys, [555, 570, 915]);
      expect(s.rows[555]![0]!.value, sample(0, 2, 0, 14).score);
      expect(s.rows[555]![1]!.value, sample(1, 2, 0, 14).score);
      expect(s.rows[555], hasLength(2));
      expect(s.rows[915]![0]!.value, sample(0, 75, 0, 14).score);
    },
  );
  test('different day or expiry never mixes values', () {
    final s = CioSession();
    s.add(0, sample(0, 0, 0, 13), 'a');
    s.add(0, sample(0, 4, 1, 13), 'b');
    expect(s.rows[555]![0], isNull);
    s.add(1, sample(1, 0, 0, 14), 'c');
    s.add(0, sample(0, 5, 1, 13), 'b');
    expect(s.rows.keys, [555]);
    expect(s.rows[555]![0], isNull);
  });
}
