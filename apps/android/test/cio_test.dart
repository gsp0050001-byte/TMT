import 'package:flutter_test/flutter_test.dart';
import 'package:tmt_cio/chain.dart';
import 'package:tmt_cio/market.dart';

void main() {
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
      expect(s.rows[555]![2], isNull);
      expect(s.rows[915]![0]!.value, sample(0, 75, 0, 14).score);
    },
  );
  test('different day or expiry never mixes values', () {
    final s = CioSession();
    s.add(0, sample(0, 0, 0, 13), 'a');
    s.add(0, sample(0, 4, 1, 13), 'b');
    expect(s.rows[555]![0], isNull);
    s.add(2, sample(2, 0, 0, 14), 'c');
    s.add(0, sample(0, 5, 1, 13), 'b');
    expect(s.rows.keys, [555]);
    expect(s.rows[555]![0], isNull);
  });
}
