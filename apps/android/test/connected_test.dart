import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tmt_cio/main.dart';
import 'package:tmt_cio/market.dart';
import 'package:tmt_cio/services.dart';

void main() {
  test('recording decoder retains observation and prior session OI', () {
    Map side(int change) => {
      'market_data': {'oi': 10000 + change, 'prev_oi': 10000},
    };
    final f = decodeFrame({
      'spot': 105.0,
      'ts': DateTime.utc(2025, 1, 2, 3, 45).millisecondsSinceEpoch,
      'rows': [
        for (int i = 100; i <= 110; i++)
          {
            'strike_price': i,
            'call_options': side(4800),
            'put_options': side(8400),
          },
      ],
    });
    expect(time(f.stamp), '09:15');
    expect(f.atm, 105);
    expect(f.score, closeTo(42.85714, .00001));
    expect(f.ratio(false), closeTo(18400 / 14800, .00001));
    expect(
      () => decodeFrame({'spot': 100, 'ts': 1, 'rows': []}),
      throwsFormatException,
    );
  });
  test('unsigned requests cannot access a feed', () async {
    await expectLater(requestApi('/snapshot'), throwsStateError);
  });
  testWidgets(
    'guest profile, service boundaries, all wizard steps, replay and alert editing',
    (t) async {
      t.view.physicalSize = const Size(412, 920);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      SharedPreferences.setMockInitialValues({'ready': true});
      final prefs = await SharedPreferences.getInstance();
      await t.pumpWidget(Cio(prefs));
      await t.pumpAndSettle();
      Future<void> tap(Finder f) async {
        await t.ensureVisible(f.first);
        await t.pumpAndSettle();
        await t.tap(f.first);
        await t.pumpAndSettle();
      }

      await tap(find.byTooltip('Profile'));
      expect(find.text('Login or sign up'), findsNothing);
      await t.enterText(find.byType(TextFormField).last, 'Asha');
      await tap(find.text('Save profile'));
      expect(Guest.load(prefs).name, 'Asha');
      await t.pumpAndSettle();
      await t.tap(find.text('Preview sample data'));
      await t.pumpAndSettle();
      await tap(find.text('Replay'));
      await tap(find.byTooltip('Play'));
      await t.pump(const Duration(seconds: 2));
      await tap(find.byTooltip('Pause'));
      await tap(find.byTooltip('Step forward'));
      await tap(find.byTooltip('Restart'));
      expect(find.text('09:15 IST'), findsOneWidget);
      await tap(find.text('Alerts'));
      await tap(find.text('Create'));
      await t.enterText(find.byType(TextFormField).last, '500');
      await tap(find.text('Save alert'));
      await tap(find.byTooltip('Edit'));
      await t.enterText(find.byType(TextFormField).last, '600');
      await tap(find.text('Save alert'));
      expect(prefs.getStringList('alerts2')!.first, contains('600'));
      await tap(find.byTooltip('Delete'));
      expect(prefs.getStringList('alerts2'), isEmpty);
      await tap(find.text('Settings'));
      await tap(find.text('White'));
      await t.drag(find.byType(ListView).first, const Offset(0, -420));
      await t.pumpAndSettle();
      expect(find.text('Upstox'), findsNothing);
      expect(find.text('PCR scope'), findsNothing);
      await tap(find.text('About TMT CIO'));
      expect(find.text('TMT CIO – Market Intelligence'), findsOneWidget);
      expect(find.textContaining('CIO ='), findsNothing);
      for (final label in [
        'Developed by The Marathi Trader',
        'www.themarathitrader.com',
        'YouTube',
        'Instagram',
        'Telegram',
      ]) {
        expect(find.text(label), findsOneWidget);
      }
      await t.ensureVisible(find.text('Close'));
      await tap(find.text('Close'));
      await tap(find.text('Restart introduction'));
      expect(prefs.getBool('ready'), false);
      await tap(find.text('Next'));
      expect(find.textContaining('Use the CIO gauge'), findsOneWidget);
      await tap(find.text('Back'));
      await tap(find.text('Skip'));
      expect(prefs.getBool('ready'), true);
    },
  );
}
