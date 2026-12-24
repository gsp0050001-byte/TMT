import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tmt_cio/main.dart';
import 'package:tmt_cio/market.dart';

void main() {
  test('PCR guards zero and OI matches strike totals', () {
    expect(pcr(0, 10), '—');
    expect(pcr(40, 50), '1.25');
    for (int i = 0; i < 3; i++) {
      final rows = chain(i, 12);
      expect(rows.length, 11);
      expect(sum(rows, (r) => r.call), 11 * (830 + i * 178 + 48) * 100);
      expect(sum(rows, (r) => r.put), 11 * (1010 - i * 86 + 84) * 100);
      expect(prices(i).last, spots[i]);
    }
  });
  testWidgets('onboarding, markets, replay, alerts and preferences', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(Cio(prefs));
    Future<void> tap(String title) async {
      await tester.tap(find.text(title).first);
      await tester.pumpAndSettle();
    }

    await tap('Dark');
    await tap('Continue');
    await tap('BANKNIFTY');
    await tap('Open dashboard');
    expect(prefs.getBool('ready'), true);
    expect(find.text('38%'), findsOneWidget);
    await tap('Chain');
    await tap('Near the money only');
    expect(tester.widget<DataTable>(find.byType(DataTable)).rows.length, 5);
    expect(find.byType(DataTable), findsOneWidget);
    await tap('Replay');
    await tap('Play');
    await tester.pump(const Duration(seconds: 1));
    await tap('Pause');
    expect(find.textContaining('09:45'), findsOneWidget);
    await tap('Alerts');
    await tester.enterText(find.byType(TextField).first, '48000');
    await tap('Create alert');
    expect(prefs.getStringList('rules'), ['BANKNIFTY ≥ 48000.0']);
    await tap('Settings');
    await tap('White');
    expect(prefs.getInt('theme'), 1);
    await tap('Home');
    await tap('ALL');
    expect(prefs.getInt('index'), 3);
  });
}
