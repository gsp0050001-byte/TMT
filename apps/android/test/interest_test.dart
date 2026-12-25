import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tmt_cio/market.dart';
import 'package:tmt_cio/design.dart';
import 'package:tmt_cio/interest.dart';
import 'package:tmt_cio/trading_day.dart';

void main() {
  const day = '2026-12-24';
  final ts = DateTime.parse('${day}T09:15:00+05:30').millisecondsSinceEpoch;
  final session = TradingDay.parse(
    {
      'day': day,
      'items': [
        for (int i = 0; i < 2; i++)
          {
            'dates': ['2026-12-29'],
            'frames': [
              for (int n = 0; n < 3; n++)
                [
                  ts + 300000 * n,
                  105 + n,
                  [
                    for (int k = 100; k < 113; k++)
                      [k, 100000, 130000, 310000, 110000],
                  ],
                  [105 + n, 70, 30, 70 + n * 10, 20],
                ],
            ],
          },
      ],
    },
    day,
    0,
    false,
  );
  test('ATM changes, same-strike premium, decay and OI signs', () {
    for (final data in session.data.values) {
      expect(data.first.currentPremium, 100);
      expect(data.first.openPremium, 90);
      expect(data.first.decayPercent, closeTo(100 / 9, 1e-8));
      expect(data[1].decay, 0);
      expect(data.last.decay, -10);
      expect(data.last.near.length, 11);
      expect(data.last.near[5].price, 107);
      expect(data.last.near[0].call.change, -30000);
      expect(data.last.near[0].put.change, 200000);
      expect(
        Frame(
          data.last.stamp,
          107,
          data.last.rows,
          premium: [105, 1, 1, 1, 1],
        ).decay,
        isNull,
      );
      expect(
        Frame(
          data.last.stamp,
          107,
          data.last.rows,
          premium: [107, 1, 1, 0, 0],
        ).decayPercent,
        isNull,
      );
    }
  });
  testWidgets('compact and landscape OI tooltip, zoom and missing premium', (
    t,
  ) async {
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    for (final dark in [false, true]) {
      t.view.physicalSize = dark ? const Size(760, 360) : const Size(320, 620);
      final f = session.data[0]!.first;
      await t.pumpWidget(
        MaterialApp(
          theme: style(dark),
          home: Scaffold(
            body: SingleChildScrollView(
              child: Column(
                children: [
                  InterestChart(f, 'NIFTY'),
                  PremiumCard('NIFTY', Frame(f.stamp, f.spot, f.rows)),
                ],
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      final plot = find
          .descendant(
            of: find.byType(InterestChart),
            matching: find.byType(CustomPaint),
          )
          .last;
      final point = t.getCenter(plot);
      await t.tapAt(point);
      await t.pump(const Duration(milliseconds: 350));
      await t.pumpAndSettle();
      expect(find.text('Call −30,000'), findsOneWidget);
      expect(find.text('Put +200,000'), findsOneWidget);
      expect(find.text('Data Unavailable'), findsWidgets);
      final a = await t.startGesture(point - const Offset(15, 0));
      final b = await t.startGesture(point + const Offset(15, 0));
      await a.moveBy(const Offset(-50, 0));
      await b.moveBy(const Offset(50, 0));
      await t.pump();
      await a.up();
      await b.up();
      await t.drag(plot, const Offset(-50, 0));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    }
  });
}
