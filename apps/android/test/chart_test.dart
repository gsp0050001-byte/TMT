import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tmt_cio/main.dart';
import 'package:tmt_cio/chart.dart';
import 'package:tmt_cio/design.dart';
import 'package:tmt_cio/trading_day.dart';

void main() {
  final plot = find.byKey(const Key('fullscreen-trace'));
  test('IST grouping uses first observed open, session boundary and day', () {
    Point at(int day, int minute) =>
        (date: DateTime.utc(2026, 1, day, 9, minute), v: minute.toDouble());
    final data = [
      at(5, 15),
      at(5, 17),
      at(5, 18),
      at(5, 74),
      at(5, 75),
      at(6, 15),
    ];
    expect(bars(data, 3).first.length, 2);
    expect(bars(data, 60).first.length, 4);
    expect(bars(data, 1440).length, 2);
  });
  test('NIFTY and BANKNIFTY keep wick extrema, close and replay cutoff', () {
    const day = '2026-12-24';
    final ts = DateTime.parse('${day}T09:15:00+05:30').millisecondsSinceEpoch;
    final d = TradingDay.parse(
      {
        'day': day,
        'items': [
          for (final n in [25000, 63000])
            {
              'dates': [],
              'frames': [],
              'ohlc': [
                [ts, n, n + 20, n - 5, n + 10],
                [ts + 60000, n + 10, n + 12, n - 20, n - 10],
                [ts + 120000, n, n - 2, n + 1, n],
              ],
            },
        ],
      },
      day,
      0,
      false,
    );
    for (final i in [0, 1]) {
      final n = i == 0 ? 25000 : 63000;
      final series = d.spotBars(i, null);
      expect(bars(series, 1).length, 2);
      expect(bars(series, 5).single.map((pt) => pt.v), [
        n,
        n + 20,
        n - 5,
        n + 10,
        n + 10,
        n + 12,
        n - 20,
        n - 10,
      ]);
      expect(d.spotBars(i, DateTime.utc(2026, 12, 24, 9, 16)).length, 4);
    }
  });
  for (final momentum in [false, true]) {
    testWidgets(
      'Home opens and renders ${momentum ? 'CIO' : 'spot'} and restores scroll',
      (t) async {
        t.view.physicalSize = const Size(390, 812);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        SharedPreferences.setMockInitialValues({
          'ready': true,
          'index': 1,
          'expiry': 1,
          'theme': momentum ? 2 : 1,
        });
        await t.pumpWidget(Cio(await SharedPreferences.getInstance()));
        await t.pumpAndSettle();
        await t.pumpAndSettle();
        await t.tap(find.text('Preview sample data'));
        await t.pumpAndSettle();
        final icon = find.byTooltip(
          momentum ? 'View CIO momentum chart' : 'View spot chart',
        );
        await t.scrollUntilVisible(
          icon,
          260,
          scrollable: find.byType(Scrollable).first,
        );
        await t.pumpAndSettle();
        final y = t.getCenter(icon).dy;
        await t.tap(icon);
        await t.pumpAndSettle();
        expect(find.textContaining('BANKNIFTY  ·'), findsOneWidget);
        expect(find.textContaining('2024-03-27'), findsOneWidget);
        expect(t.getSize(plot).width, greaterThan(280));
        expect(t.getSize(plot).height, greaterThan(200));
        Trace trace() => t.widget<CustomPaint>(plot).painter! as Trace;
        expect(trace().m, momentum);
        expect(trace().rows.length, greaterThan(2));
        await t.tap(plot);
        await t.pumpAndSettle();
        expect(trace().focus, isNotNull);
        final n = trace().rows.length;
        final center = t.getCenter(plot);
        final a = await t.startGesture(center - const Offset(25, 0));
        final b = await t.startGesture(center + const Offset(25, 0));
        for (final dx in [45.0, 75.0, 110.0]) {
          await a.moveTo(center - Offset(dx, 0));
          await b.moveTo(center + Offset(dx, 0));
          await t.pump();
        }
        await a.up();
        await b.up();
        await t.pumpAndSettle();
        expect(trace().rows.length, lessThan(n));
        final latest = trace().rows.last.last.date;
        await t.drag(plot, const Offset(110, 0));
        await t.pumpAndSettle();
        expect(trace().rows.last.last.date.isBefore(latest), isTrue);
        await t.tap(find.byTooltip('Reset view'));
        await t.pumpAndSettle();
        expect(trace().rows.length, n);
        if (!momentum) {
          await t.tap(find.byTooltip('Candlestick'));
          await t.pumpAndSettle();
          expect(trace().candles, isTrue);
        }
        t.view.physicalSize = const Size(812, 390);
        await t.pumpAndSettle();
        await t.tap(find.text('1D'));
        await t.pumpAndSettle();
        expect(trace().rows.length, 1);
        await t.tap(find.byTooltip('Expand chart'));
        await t.pumpAndSettle();
        expect(t.getSize(plot).height, greaterThan(200));
        t.view.physicalSize = const Size(390, 812);
        await t.pumpAndSettle();
        await t.pageBack();
        await t.pumpAndSettle();
        expect(plot, findsNothing);
        expect(t.getCenter(icon).dy, closeTo(y, 1));
        expect(t.takeException(), isNull);
      },
    );
  }
  testWidgets('empty, retry, loading, single replay observation and updates', (
    t,
  ) async {
    final change = ValueNotifier(0);
    final data = <Point>[];
    await t.pumpWidget(
      MaterialApp(
        theme: style(false),
        home: TradingChart(
          momentum: true,
          mode: 0,
          minutes: 1,
          average: 0,
          changes: change,
          retry: () => change.value++,
          read: () => (
            symbol: 'NIFTY',
            expiry: '2026-01-01',
            source: 'Recorded replay',
            data: data,
            status: 'Waiting',
            loading: change.value == 1,
          ),
        ),
      ),
    );
    await t.tap(find.text('Retry'));
    await t.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    for (int n = 0; n < 2; n++) {
      data.add((date: DateTime.utc(2026, 1, 1, 9, 15 + n), v: n * 30.0));
      change.value++;
      await t.pump();
      expect(
        (t.widget<CustomPaint>(plot).painter! as Trace).rows.length,
        n + 1,
      );
    }
    expect(find.text('+30.00%'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    change.value++;
    await t.pump();
    expect(t.takeException(), isNull);
    change.dispose();
  });
}
