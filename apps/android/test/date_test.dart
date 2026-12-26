import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tmt_cio/main.dart';
import 'package:tmt_cio/interest.dart';
import 'package:tmt_cio/trading_day.dart';
import 'package:tmt_cio/chart.dart';

Map recording(String date) {
  final ts = DateTime.parse('${date}T09:15:00+05:30').millisecondsSinceEpoch;
  return {
    'day': date,
    'items': [
      for (int i = 0; i < 3; i++)
        {
          'dates': [date],
          'frames': [
            for (int k = 0; k < 4; k++)
              [
                ts + k * 300000,
                105 + i * 100,
                [
                  for (int j = 0; j < 11; j++)
                    [100 + i * 100 + j, 14800, 10000, 18400 + k + i, 10000],
                ],
                [105 + i * 100, 60 + k, 40, 50, 50],
              ],
          ],
        },
    ],
  };
}

void main() {
  test('rejects substituted dates and malformed readings', () {
    expect(
      () => TradingDay.parse(recording('2025-01-01'), '2025-01-02', 0, false),
      throwsFormatException,
    );
    final bad = recording('2025-01-01');
    bad['items'][1]['frames'][0][1] = 0;
    expect(
      () => TradingDay.parse(bad, '2025-01-01', 0, false),
      throwsFormatException,
    );
  });
  testWidgets(
    'a late response cannot overwrite another date or show samples on a missing date',
    (t) async {
      final delayed = Completer<Map>();
      SharedPreferences.setMockInitialValues({'ready': true});
      await t.pumpWidget(
        Cio(
          await SharedPreferences.getInstance(),
          dayLoader: (query) async {
            final key = Uri.splitQueryString(query)['day']!;
            if (key == '2025-01-02') return delayed.future;
            return {
              'day': key,
              'items': [
                for (int i = 0; i < 3; i++) {'dates': [], 'frames': []},
              ],
            };
          },
        ),
      );
      await t.pumpAndSettle();
      for (final day in [2, 3]) {
        await t.tap(find.byKey(const Key('select-day')));
        await t.pump();
        await t.pump(const Duration(milliseconds: 400));
        t
            .widget<CalendarDatePicker>(find.byType(CalendarDatePicker))
            .onDateChanged(DateTime(2025, 1, day));
        await t.pump(const Duration(milliseconds: 400));
        await t.pump(const Duration(milliseconds: 400));
      }
      delayed.complete(recording('2025-01-02'));
      await t.pumpAndSettle();
      expect(find.text('2025-01-03'), findsOneWidget);
      expect(find.text('No historical records available'), findsOneWidget);
      expect(find.text('Preview sample data'), findsNothing);
      expect(find.byTooltip('View spot chart'), findsNothing);
    },
  );
  testWidgets('Today runs backwards from latest, historical runs forward', (
    t,
  ) async {
    SharedPreferences.setMockInitialValues({'ready': true, 'speed': 5});
    await t.pumpWidget(
      Cio(
        await SharedPreferences.getInstance(),
        dayLoader: (query) async =>
            recording(Uri.splitQueryString(query)['day']!),
      ),
    );
    await t.pumpAndSettle();
    Future<void> tap(Finder f) async {
      await t.tap(f);
      await t.pumpAndSettle();
    }

    await tap(find.text('Replay'));
    expect(find.text('09:30 IST'), findsOneWidget);
    await tap(find.byTooltip('Play'));
    await t.pump(const Duration(seconds: 5));
    await tap(find.byTooltip('Pause'));
    expect(find.text('09:25 IST'), findsOneWidget);
    await tap(find.byTooltip('Play'));
    await t.pump(const Duration(seconds: 10));
    await t.pumpAndSettle();
    expect(find.text('09:15 IST'), findsOneWidget);
    await tap(find.byTooltip('Restart'));
    expect(find.text('09:30 IST'), findsOneWidget);
    await tap(find.byKey(const Key('select-day')));
    t
        .widget<CalendarDatePicker>(find.byType(CalendarDatePicker))
        .onDateChanged(DateTime(2025, 1, 2));
    await t.pumpAndSettle();
    expect(find.text('09:15 IST'), findsOneWidget);
    await tap(find.byTooltip('Play'));
    await t.pump(const Duration(seconds: 5));
    await tap(find.byTooltip('Pause'));
    expect(find.text('09:20 IST'), findsOneWidget);
    await tap(find.text('Today'));
    expect(find.text('09:30 IST'), findsOneWidget);
  });
  for (final size in [
    const Size(320, 568),
    const Size(412, 892),
    const Size(740, 360),
  ]) {
    testWidgets('date sync, recorded charts and safe controls $size', (
      t,
    ) async {
      final landscape = size.width > size.height;
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      final bottom = landscape ? 18.0 : 48.0;
      final padding = FakeViewPadding(
        top: 24,
        bottom: bottom,
        right: landscape ? 36 : 0,
      );
      t.view.padding = padding;
      t.view.viewPadding = padding;
      t.view.systemGestureInsets = const FakeViewPadding(bottom: 24);
      addTearDown(t.view.reset);
      SharedPreferences.setMockInitialValues({'ready': true});
      await t.pumpWidget(
        Cio(
          await SharedPreferences.getInstance(),
          dayLoader: (s) async => recording(Uri.splitQueryString(s)['day']!),
        ),
      );
      await t.pumpAndSettle();
      final picker = find.byKey(const Key('select-day'));
      Future<void> tap(Finder f) async {
        await t.ensureVisible(f.first);
        await t.pumpAndSettle();
        await t.tap(f.first);
        await t.pumpAndSettle();
      }

      expect(find.text('Market Replay'), findsNothing);
      expect(
        find.descendant(of: picker, matching: find.text(dayKey(todayIST()))),
        findsOneWidget,
      );
      expect(
        t.getBottomLeft(find.text('Home')).dy,
        lessThan(size.height - bottom),
      );
      await tap(picker);
      final calendar = t.widget<CalendarDatePicker>(
        find.byType(CalendarDatePicker),
      );
      expect(calendar.lastDate, todayIST());
      final past = DateTime(2025, 1, 2);
      calendar.onDateChanged(past);
      await t.pumpAndSettle();
      expect(find.text('Historical Data'), findsOneWidget);
      await tap(find.text('ALL'));
      final cards = find.byType(PremiumCard);
      final list = find.byType(Scrollable).first;
      final position = t.state<ScrollableState>(list).position;
      position.jumpTo(position.maxScrollExtent);
      await t.pumpAndSettle();
      expect(cards, findsNWidgets(2));
      expect(find.text('ATM Cost'), findsNWidgets(2));
      expect(find.text('₹103.00'), findsNWidgets(2));
      expect(find.text('Decay'), findsNWidgets(2));
      expect(find.text('Current premium'), findsNothing);
      expect(find.text('Opening premium'), findsNothing);
      expect(t.getTopLeft(cards.first).dy, t.getTopLeft(cards.last).dy);
      expect(find.byType(InterestChart), findsNothing);
      position.jumpTo(0);
      await t.pumpAndSettle();
      for (final symbol in ['BANKNIFTY', 'NIFTY']) {
        await tap(find.text(symbol));
        expect(find.text('ATM Cost'), findsOneWidget);
        expect(find.text('₹103.00'), findsOneWidget);
        expect(find.text('+3.00 pts'), findsOneWidget);
        expect(find.text('Put / Call Ratio'), findsNothing);
        expect(find.text('ATM strike'), findsNothing);
        expect(cards, findsNothing);
      }
      await tap(find.text('Chain'));
      expect(find.text(dayKey(past)), findsOneWidget);
      expect(find.text('BANKNIFTY'), findsOneWidget);
      await tap(find.text('Replay'));
      expect(find.text('RECORDED'), findsOneWidget);
      await tap(find.byTooltip('Step forward'));
      expect(find.text('09:20 IST'), findsOneWidget);
      final oi = find.byTooltip('View OI change chart');
      await t.scrollUntilVisible(
        oi,
        110,
        scrollable: find.byType(Scrollable).first,
      );
      await tap(oi);
      expect(find.byTooltip('Reset OI view'), findsOneWidget);
      await t.pump(const Duration(seconds: 2));
      expect(
        t
            .widget<InterestChart>(find.byType(InterestChart))
            .frame
            .currentPremium,
        101,
      );
      await t.pageBack();
      await t.pumpAndSettle();
      await tap(find.text('Home'));
      await tap(find.text('BANKNIFTY'));
      for (final title in ['View CIO momentum chart', 'View spot chart']) {
        final icon = find.byTooltip(title);
        await t.scrollUntilVisible(
          icon,
          100,
          scrollable: find.byType(Scrollable).first,
          maxScrolls: 50,
        );
        await t.pumpAndSettle();
        await tap(icon);
        final plot = find.byKey(const Key('fullscreen-trace'));
        final trace = t.widget<CustomPaint>(plot).painter! as Trace;
        expect(trace.rows.length, 4);
        expect(dayKey(trace.rows.last.last.date), dayKey(past));
        expect(
          t.getBottomLeft(plot).dy,
          lessThanOrEqualTo(size.height - bottom),
        );
        await t.pageBack();
        await t.pumpAndSettle();
      }
      await t.fling(find.byType(ListView).first, const Offset(0, 1700), 3600);
      await t.pumpAndSettle();
      await tap(find.text('Today'));
      expect(
        find.descendant(of: picker, matching: find.text(dayKey(todayIST()))),
        findsOneWidget,
      );
      expect(t.takeException(), isNull);
    });
  }
}
