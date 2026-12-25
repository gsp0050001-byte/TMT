import 'package:flutter/material.dart';
import 'market.dart';
import 'chart.dart' show Point;

String dayKey(DateTime d) => d.toIso8601String().substring(0, 10);
DateTime todayIST() => DateUtils.dateOnly(ist());

class TradingDay {
  final String day;
  final bool holiday;
  // Each completed minute contributes its OHLC extrema to a single bucket.
  final candles = <int, List<Point>>{};
  List<Point> spotBars(int i, DateTime? through) => [
    for (final pt in candles[i] ?? const <Point>[])
      if (through == null ||
          !pt.date.add(const Duration(minutes: 1)).isAfter(through))
        pt,
  ];
  final Map<int, List<Frame>> data = {};
  final Map<int, List<String>> contracts = {};
  TradingDay(this.day, {this.holiday = false});
  factory TradingDay.parse(Map payload, String request, int rank, bool latest) {
    final key = payload['day'] as String;
    if ((key != request && !latest) ||
        key.compareTo(request) > 0 ||
        ![2, 3].contains(payload['items'].length))
      throw const FormatException('Unexpected day');
    final session = TradingDay(key, holiday: payload['holiday'] == true);
    for (int i = 0; i < 2; i++) {
      final item = payload['items'][i];
      final prices = session.candles[i] = [];
      if (item['ohlc'] is List) {
        for (final bar in item['ohlc']) {
          if (bar is! List ||
              bar.length != 5 ||
              bar.first is! int ||
              !bar.skip(1).every((v) => v is num && v.isFinite && v > 0))
            continue;
          final t = receipt(bar.first);
          if (dayKey(t) != key ||
              t.second != 0 ||
              t.minute + t.hour * 60 < 555 ||
              t.minute + t.hour * 60 >= 930 ||
              prices.isNotEmpty && !t.isAfter(prices.last.date) ||
              bar[2] < bar[1] ||
              bar[2] < bar[4] ||
              bar[3] > bar[1] ||
              bar[3] > bar[4])
            continue;
          for (final v in bar.skip(1)) {
            prices.add((date: t, v: (v as num).toDouble()));
          }
        }
      }
      final dates = List<String>.from(item['dates']);
      session.contracts[i] = dates;
      final frames = session.data[i] = [];
      for (final row in item['frames']) {
        final date = receipt(row[0]);
        final spot = (row[1] as num).toDouble();
        if (dayKey(date) != key ||
            rank >= dates.length ||
            !spot.isFinite ||
            spot <= 0 ||
            frames.isNotEmpty && !date.isAfter(frames.last.stamp))
          throw const FormatException('Invalid receipt');
        final strikes = <Strike>[];
        for (final r in row[2]) {
          if (r.length != 5 ||
              r.any((n) => n is! int || n < 0) ||
              strikes.isNotEmpty && r[0] <= strikes.last.price)
            throw const FormatException('Invalid OI');
          strikes.add(
            Strike(
              r[0],
              Side(r[1], r[2], const []),
              Side(r[3], r[4], const []),
            ),
          );
        }
        final frame = Frame(
          date,
          spot,
          strikes,
          premium: row.length > 3 && row[3] is List ? row[3] : null,
        );
        if (strikes.length < 11 ||
            frame.center < 5 ||
            frame.center + 5 >= strikes.length)
          throw const FormatException('Incomplete recording');
        frames.add(frame);
      }
    }
    return session;
  }
}

Future<DateTime?> selectTradingDay(BuildContext context, DateTime date) {
  final today = todayIST();
  return showDialog<DateTime>(
    context: context,
    builder: (ctx) => Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 390),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CalendarDatePicker(
                initialDate: date.isAfter(today) ? today : date,
                currentDate: today,
                firstDate: DateTime(1990),
                lastDate: today,
                onDateChanged: (d) => Navigator.pop(ctx, d),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('Cancel'),
                  ),
                  TextButton(
                    onPressed: () => Navigator.pop(ctx, today),
                    child: const Text('Today'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
