import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tmt_cio/main.dart';
import 'package:tmt_cio/market.dart';

void main() {
  test('previous close baseline, signed range and thresholds', () {
    final f = sample(0, 75, 0, 14);
    expect(f.near.length, 11);
    expect(f.near[5].price, f.atm);
    expect(f.dc, 52800);
    expect(f.dp, 92400);
    expect(f.score, closeTo(42.857142857, 1e-8));
    expect(cio(0, 0), 0);
    expect(cio(-5, 5), 200);
    expect(cio(5, -5), -200);
    expect(sentiment(19.99999), 'Neutral');
    expect(sentiment(-20), 'Negative');
    expect(sentiment(20), 'Positive');
    for (int i = 0; i < 3; i++) {
      for (int t = 0; t <= 75; t++) {
        final frame = sample(i, t, 0, 14);
        expect(frame.score.abs(), lessThanOrEqualTo(200));
        expect(frame.ratio(true), isNotNull);
      }
    }
  });
  for (final w in [360, 393, 412, 800]) {
    testWidgets('layout and navigation at $w dp', (t) async {
      t.view.physicalSize = Size(w.toDouble(), w == 360 ? 740 : 880);
      t.view.devicePixelRatio = 1;
      t.view.padding = const FakeViewPadding(top: 24, bottom: 16);
      addTearDown(t.view.reset);
      SharedPreferences.setMockInitialValues({'ready': true});
      final prefs = await SharedPreferences.getInstance();
      await t.pumpWidget(Cio(prefs));
      await t.pumpAndSettle();
      Future<void> tap(String label) async {
        await t.tap(find.text(label).first);
        await t.pumpAndSettle();
      }

      await t.pumpAndSettle();
      await t.tap(find.text('Preview sample data'));
      await t.pumpAndSettle();
      expect(find.text('+42.86%'), findsOneWidget);
      expect(find.textContaining('11 strikes'), findsNothing);
      expect(find.text('SENSEX'), findsNothing);
      await tap('ALL');
      expect(
        find.textContaining(RegExp('^(POSITIVE|NEGATIVE|NEUTRAL)\$')),
        findsNWidgets(2),
      );

      await tap('NIFTY');
      await t.tap(find.byTooltip('Dark theme'));
      await t.pumpAndSettle();
      expect(prefs.getInt('theme'), 2);
      await tap('Chain');
      for (final label in ['CIO Chain', 'NIFTY', 'BANKNIFTY', '15:15']) {
        expect(find.text(label), findsOneWidget);
      }
      expect(find.text('SENSEX'), findsNothing);
      await t.drag(find.byType(CustomScrollView).first, const Offset(0, -500));
      await t.pumpAndSettle();
      final top = t.getTopLeft(find.text('TIME · IST')).dy;
      await t.drag(find.byType(CustomScrollView).first, const Offset(0, -700));
      await t.pumpAndSettle();
      for (final label in ['TIME · IST', 'NIFTY', 'BANKNIFTY']) {
        expect(t.getTopLeft(find.text(label)).dy, closeTo(top, 3));
      }
      expect(find.text('9:15'), findsOneWidget);
      await tap('Replay');
      expect(find.text('SENSEX'), findsNothing);
      await t.tap(find.byTooltip('Step forward'));
      await t.pumpAndSettle();
      expect(find.text('09:20 IST'), findsOneWidget);
      await tap('Alerts');
      await tap('Create');
      await t.enterText(find.byType(TextFormField).last, '25000');
      t.view.viewInsets = const FakeViewPadding(bottom: 280);
      await t.pumpAndSettle();
      await t.ensureVisible(find.text('Save alert'));
      await tap('Save alert');
      t.view.resetViewInsets();
      await t.pumpAndSettle();
      expect(prefs.getStringList('alerts2'), hasLength(1));
      await tap('Settings');
      await tap('System');
      expect(prefs.getInt('theme'), 0);
      await tap('Home');
      expect(find.text('Market Replay'), findsNothing);
      expect(find.text('+42.86%'), findsOneWidget);
    });
  }
  testWidgets('eight screens and persistence', (t) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await t.pumpWidget(Cio(prefs));
    await t.pumpAndSettle();
    for (int i = 0; i < 7; i++) {
      await t.tap(find.text('Next'));
      await t.pumpAndSettle();
    }
    await t.tap(find.text('Get Started'));
    await t.pump();
    expect(find.text('TMT CIO'), findsOneWidget);
    expect(find.text('Home'), findsNothing);
    await t.pumpAndSettle();
    expect(prefs.getBool('ready'), true);
  });
}
