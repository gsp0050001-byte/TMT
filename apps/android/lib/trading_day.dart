import 'package:flutter/material.dart';
import 'market.dart';

String dayKey(DateTime d) => d.toIso8601String().substring(0, 10);
DateTime todayIST() => DateUtils.dateOnly(ist());

class TradingDay {
  final String day;
  final bool holiday;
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
        final frame = Frame(date, spot, strikes);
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
