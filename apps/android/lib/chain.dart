import 'package:flutter/material.dart';
import 'design.dart';
import 'market.dart';

typedef Reading = ({DateTime at, double value});

class CioSession {
  DateTime? day;
  final rows = <int, List<Reading?>>{};
  final _expiry = <int, String>{};
  void clear() {
    rows.clear();
    _expiry.clear();
    day = null;
  }

  void add(int index, Frame frame, String expiry) {
    if (index < 0 || index >= 2) return;
    final t = frame.stamp;
    final date = DateTime.utc(t.year, t.month, t.day);
    if (day != null && date.isBefore(day!)) return;
    final minutes = t.hour * 60 + t.minute;
    if (minutes < 555 ||
        minutes > 930 ||
        (minutes == 930 &&
            (t.second != 0 || t.millisecond != 0 || t.microsecond != 0)))
      return;
    if (day != date) {
      clear();
      day = date;
    }
    if (_expiry[index] != expiry) {
      for (final row in rows.values) {
        row[index] = null;
      }
      _expiry[index] = expiry;
    }
    final start = minutes == 930 ? 915 : minutes ~/ 15 * 15;
    final row = rows.putIfAbsent(start, () => List<Reading?>.filled(2, null));
    if (row[index] == null || t.isAfter(row[index]!.at)) {
      row[index] = (at: t, value: frame.score);
    }
  }
}

class CioChain extends StatelessWidget {
  final CioSession session;
  final bool sampleMode, replay;
  final DateTime clock;
  final List<Widget> leading;
  final String scope;
  final String sourceLabel;
  const CioChain(
    this.session,
    this.clock,
    this.scope, {
    this.leading = const [],
    this.sourceLabel = 'Upstox',
    required this.sampleMode,
    required this.replay,
    super.key,
  });
  @override
  Widget build(BuildContext context) {
    final p = colors(context);
    final day = session.day;
    final sameDay = day == DateTime.utc(clock.year, clock.month, clock.day);
    final date = day == null
        ? ''
        : '${two(day.day)}/${two(day.month)}/${day.year}';
    final source = sampleMode
        ? (replay ? 'Sample replay' : 'Sample data')
        : replay
        ? 'Recorded replay'
        : sourceLabel;
    final slots =
        session.rows.keys
            .where((k) => session.rows[k]!.any((v) => v != null))
            .toList()
          ..sort((a, b) => b.compareTo(a));
    String stamp(int m) => '${m ~/ 60}:${two(m % 60)}';
    Widget cell(String label, Color color, {bool first = false, Color? fill}) =>
        Expanded(
          flex: first ? 7 : 10,
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 2),
            height: 34,
            decoration: BoxDecoration(
              color: fill,
              borderRadius: BorderRadius.circular(7),
            ),
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 3),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: text(label, first ? 11 : 12, color, FontWeight.w700),
            ),
          ),
        );
    Widget number(Reading? reading) {
      if (reading == null) return cell('—', p.sub);
      final c = p.mood(reading.value);
      return cell(
        '${signed(reading.value, 2)}%',
        c,
        fill: c.withAlpha(p.dark ? 35 : 19),
      );
    }

    Widget row(int start) {
      final active =
          sameDay &&
          clock.hour * 60 + clock.minute >= start &&
          clock.hour * 60 + clock.minute < start + 15;
      return Container(
        key: ValueKey(start),
        padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 4),
        decoration: BoxDecoration(
          color: active
              ? Color.alphaBlend(p.blue.withAlpha(15), p.card)
              : p.card,
          border: Border(top: BorderSide(color: p.line)),
        ),
        child: Row(
          children: [
            cell(stamp(start), active ? p.blue : p.ink, first: true),
            for (final v in session.rows[start] ?? const [null, null])
              number(v),
          ],
        ),
      );
    }

    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          sliver: SliverList.list(
            children: [
              ...leading,
              pair(
                text('CIO Chain', 22, p.ink, FontWeight.w800),
                tag('15 min', p.blue),
              ),
              small,
              pair(
                text(
                  date.isEmpty ? source : '$source  •  $date',
                  12,
                  sampleMode ? (p.dark ? Colors.orangeAccent : amber) : p.sub,
                ),
                text(scope, 11, p.sub),
              ),
              gap,
              text(
                'Last CIO % in each interval. The current interval updates as data arrives.',
                12,
                p.sub,
                FontWeight.w500,
              ),
              gap,
            ],
          ),
        ),
        PinnedHeaderSliver(
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 12),
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 5),
            color: Color.alphaBlend(p.line.withAlpha(115), p.card),
            child: Row(
              children: [
                cell('TIME · IST', p.sub, first: true),
                cell('NIFTY', p.ink),
                cell('BANKNIFTY', p.ink),
              ],
            ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          sliver: SliverList.list(
            children: [
              if (slots.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(24),
                  child: text(
                    'No CIO readings available for this session.',
                    13,
                    p.sub,
                  ),
                ),
              if (slots.isNotEmpty)
                for (int start = slots.first; start >= slots.last; start -= 15)
                  row(start),
              gap,
              text('Green ≥ +20%   •   Red ≤ −20%   •   — No data', 11, p.sub),
              SizedBox(
                height: 12 + MediaQuery.systemGestureInsetsOf(context).bottom,
              ),
            ],
          ),
        ),
      ],
    );
  }
}
