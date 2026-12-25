import 'dart:math';
import 'package:flutter/material.dart';
import 'design.dart';
import 'chart_gestures.dart';
import 'market.dart';

typedef Point = ({DateTime date, double v});

bool hasOhlc(List<Point> data) =>
    data.length >= 4 && data.first.date == data[3].date;
bool sparse(List<Point> data) =>
    data.length > 1 &&
    !hasOhlc(data) &&
    data.last.date.difference(data.first.date).inSeconds >=
        240 * (data.length - 1);

class Series extends StatelessWidget {
  final List<Point> data;
  final bool momentum, spark;
  final void Function(int, int, int)? open;
  final int initial;
  const Series(
    this.data, {
    super.key,
    this.momentum = false,
    this.spark = false,
    this.initial = 0,
    this.open,
  });
  @override
  Widget build(BuildContext context) =>
      _Graph(data, momentum, spark, initial, open);
}

class _Graph extends StatefulWidget {
  final List<Point> data;
  final bool momentum, spark;
  final int initial;
  final void Function(int, int, int)? open;
  const _Graph(this.data, this.momentum, this.spark, this.initial, this.open);
  @override
  State<_Graph> createState() => _GraphState();
}

class _GraphState extends State<_Graph> {
  late int mode = widget.initial;
  int average = 0, interval = 0;
  double zoom = 0, pan = 0, start = 1;
  Offset? focus;
  @override
  Widget build(BuildContext context) {
    final p = colors(context);
    final m = widget.momentum, s = widget.spark;
    if (widget.data.isEmpty)
      return Center(child: text('No observations yet', 12, p.sub));
    final grouped = !m && !s && (mode == 1 || hasOhlc(widget.data));
    final minutes = interval == 0 && grouped
        ? (sparse(widget.data) ? 15 : 1)
        : [0, 5, 15, 30][interval];
    final all = bars(widget.data, minutes);
    final usable = all.any((row) => row.length > 1);
    final drawCandles = mode == 1 && usable;
    final scale = zoom == 0
        ? (drawCandles ? max(1.0, all.length / 40) : 1.0)
        : zoom;
    final count = max(1, (all.length / scale).ceil());
    final end = all.length - pan.round().clamp(0, all.length - count);
    final rows = all.sublist(end - count, end);
    final vals = widget.data.map((v) => v.v);
    final unit = m ? '%' : '';
    final graph = LayoutBuilder(
      builder: (context, box) {
        final w = box.maxWidth;
        return GestureDetector(
          onTapUp: s ? null : (d) => setState(() => focus = d.localPosition),
          onDoubleTap: s
              ? null
              : () => setState(() {
                  zoom = 0;
                  pan = 0;
                  focus = null;
                }),
          onLongPressStart: s
              ? null
              : (d) => setState(() => focus = d.localPosition),
          onLongPressMoveUpdate: s
              ? null
              : (d) => setState(() => focus = d.localPosition),
          child: scrollablePlot(
            onScaleStart: s
                ? null
                : (d) {
                    start = scale;
                  },
            onScaleUpdate: s
                ? null
                : (d) => setState(() {
                    focus = null;
                    zoom = (start * d.scale).clamp(
                      1.0,
                      max(1.0, all.length / 4),
                    );
                    pan = (pan + d.focalPointDelta.dx * count / w).clamp(
                      0.0,
                      (all.length - count).toDouble(),
                    );
                  }),
            child: CustomPaint(
              size: Size(w, box.maxHeight),
              painter: Trace(rows, p, m, s, drawCandles, average, focus),
            ),
          ),
        );
      },
    );
    if (s) return graph;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        pair(
          text(m ? 'CIO momentum' : 'Spot chart', 15),
          IconButton(
            tooltip: m ? 'View CIO momentum chart' : 'View spot chart',
            onPressed: widget.open == null
                ? null
                : () => widget.open!(mode, average, max(1, minutes)),
            icon: const Icon(Icons.fullscreen, size: 21),
          ),
        ),
        pair(
          text('H  ${fmt(vals.reduce(max), 2)}$unit', 11, p.green),
          text('L  ${fmt(vals.reduce(min), 2)}$unit', 11, p.red),
        ),
        gap,
        if (!m && mode == 1 && !usable)
          text('Line only • waiting for more prices', 11, p.sub),
        SizedBox(height: 188, child: graph),
        small,
        Row(
          children: [
            Expanded(
              child: segments(
                [
                  grouped && !sparse(widget.data) ? '1m' : 'Ticks',
                  '5m',
                  '15m',
                  '30m',
                ],
                interval == 0 && minutes == 15 ? 2 : interval,
                (v) => setState(() {
                  interval = v;
                  if (v == 0 && sparse(widget.data)) mode = 0;
                  pan = 0;
                  zoom = 0;
                  focus = null;
                }),
              ),
            ),
            if (!m)
              IconButton(
                tooltip: 'Line / candles',
                icon: Icon(
                  mode == 0
                      ? Icons.candlestick_chart_outlined
                      : Icons.show_chart,
                ),
                onPressed: () => setState(() {
                  mode = 1 - mode;
                  if (mode == 1 && sparse(widget.data)) interval = 2;
                  focus = null;
                  zoom = 0;
                  pan = 0;
                }),
              ),
            TextButton(
              onPressed: () => setState(() => average = (average + 1) % 3),
              child: text(['MA', 'SMA 5', 'EMA 5'][average], 11),
            ),
          ],
        ),
      ],
    );
  }
}

// Times already represent the exchange clock (IST) for both feed and replay.
List<List<Point>> bars(List<Point> data, int minutes) {
  if (minutes == 0)
    return [
      for (final pt in data) [pt],
    ];
  final groups = <int, List<Point>>{};
  for (final pt in data) {
    if (!pt.v.isFinite) continue;
    final t = pt.date;
    final day = DateTime.utc(t.year, t.month, t.day).millisecondsSinceEpoch;
    final minute = t.hour * 60 + t.minute;
    final offset = minute == 930 && t.second == 0 ? 374 : minute - 555;
    final bucket = minutes == 1440 ? 0 : (offset / minutes).floor();
    (groups[day + bucket] ??= []).add(pt);
  }
  return groups.values.toList();
}

typedef ChartData = ({
  List<Point> data,
  String symbol,
  String expiry,
  String source,
  bool loading,
  String status,
});

class TradingChart extends StatefulWidget {
  final bool momentum;
  final int mode, average, minutes;
  final Listenable changes;
  final ChartData Function() read;
  final VoidCallback retry;
  const TradingChart({
    super.key,
    required this.momentum,
    required this.mode,
    required this.average,
    required this.minutes,
    required this.changes,
    required this.read,
    required this.retry,
  });
  @override
  State<TradingChart> createState() => _TradingChartState();
}

class _TradingChartState extends State<TradingChart> {
  late int minutes = widget.minutes;
  late bool candles = !widget.momentum && widget.mode == 1;
  bool expanded = false;
  double zoom = 0, base = 1, pan = 0;
  Offset? focus;
  void reset() {
    zoom = 0;
    pan = 0;
    focus = null;
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.changes,
    builder: (context, _) {
      final d = widget.read(), m = widget.momentum, p = colors(context);
      final series = d.data.where((e) => e.v.isFinite).toList();
      final all = bars(series, minutes);
      final drawCandles = candles && all.any((r) => r.length > 1);
      final title = m ? 'CIO Momentum' : 'Spot Price';
      final value = series.isEmpty
          ? '—'
          : m
          ? '${signed(series.last.v, 2)}%'
          : '₹${fmt(series.last.v, 2)}';
      final color = m && series.isNotEmpty
          ? (series.last.v < 0
                ? const Color(0xfff05a36)
                : series.last.v == 0
                ? p.sub
                : p.green)
          : p.ink;
      final scale = zoom == 0
          ? (drawCandles ? max(1.0, all.length / 40) : 1.0)
          : zoom;
      final count = max(1, (all.length / scale).ceil());
      final end =
          all.length - pan.round().clamp(0, max(0, all.length - count)).toInt();
      final visible = all.isEmpty
          ? <List<Point>>[]
          : all.sublist(end - count, end);
      return Scaffold(
        backgroundColor: p.card,
        body: SafeArea(
          child: Column(
            children: [
              Row(
                children: [
                  const BackButton(),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        fit(
                          text(
                            '${d.symbol}  ·  $title',
                            15,
                            p.ink,
                            FontWeight.w700,
                          ),
                        ),
                        fit(text('${d.source}  ·  ${d.expiry}', 11, p.sub)),
                      ],
                    ),
                  ),
                  text(value, 15, color, FontWeight.w700),
                  IconButton(
                    tooltip: expanded ? 'Show controls' : 'Expand chart',
                    icon: Icon(
                      expanded ? Icons.fullscreen_exit : Icons.fullscreen,
                    ),
                    onPressed: () => setState(() => expanded = !expanded),
                  ),
                ],
              ),
              if (visible.isEmpty)
                Expanded(
                  child: Center(
                    child: SingleChildScrollView(
                      child: Column(
                        children: [
                          if (d.loading)
                            const CircularProgressIndicator()
                          else
                            const Icon(Icons.cloud_off_outlined),
                          gap,
                          text(
                            d.loading
                                ? 'Loading $title…'
                                : '$title unavailable',
                            16,
                          ),
                          if (!d.loading) ...[
                            small,
                            text(d.status, 13, p.sub),
                            gap,
                            FilledButton(
                              onPressed: widget.retry,
                              child: const Text('Retry'),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                )
              else ...[
                if (!expanded)
                  SizedBox(
                    height: 43,
                    child: Row(
                      children: [
                        Expanded(
                          child: SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              children: [
                                for (final n in [1, 3, 5, 15, 30, 60, 1440])
                                  TextButton(
                                    style: TextButton.styleFrom(
                                      minimumSize: const Size(39, 36),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 7,
                                      ),
                                      foregroundColor: n == minutes
                                          ? p.green
                                          : p.sub,
                                      backgroundColor: n == minutes
                                          ? p.green.withAlpha(24)
                                          : null,
                                    ),
                                    onPressed: () => setState(() {
                                      minutes = n;
                                      reset();
                                    }),
                                    child: Text(
                                      n == 1440
                                          ? '1D'
                                          : n == 60
                                          ? '1H'
                                          : '${n}m',
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                        if (!m)
                          IconButton(
                            tooltip: candles ? 'Line' : 'Candlestick',
                            icon: Icon(
                              candles
                                  ? Icons.show_chart
                                  : Icons.candlestick_chart_outlined,
                            ),
                            onPressed: () => setState(() {
                              candles = !candles;
                              if (candles && sparse(series) && minutes <= 5)
                                minutes = 15;
                              reset();
                            }),
                          ),
                        IconButton(
                          tooltip: 'Reset view',
                          onPressed: () => setState(reset),
                          icon: const Icon(
                            Icons.center_focus_strong_outlined,
                            size: 20,
                          ),
                        ),
                      ],
                    ),
                  ),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, box) {
                      final w = max(1.0, box.maxWidth - 78);
                      final selected = focus == null
                          ? visible.length - 1
                          : (focus!.dx / w * visible.length).floor().clamp(
                              0,
                              visible.length - 1,
                            );
                      final r = visible[selected], vals = r.map((v) => v.v);
                      final session = series
                          .where(
                            (v) =>
                                DateUtils.isSameDay(v.date, series.last.date),
                          )
                          .map((v) => v.v);
                      String pct(double n) => '${signed(n, 2)}%';
                      return Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: Column(
                          children: [
                            if (box.maxHeight > 110)
                              SizedBox(
                                height: 26,
                                child: Center(
                                  child: fit(
                                    text(
                                      m
                                          ? 'Session H  ${pct(session.reduce(max))}     L  ${pct(session.reduce(min))}     ${time(r.last.date)}  ${pct(r.last.v)}'
                                          : r.length == 1
                                          ? 'Spot ${fmt(r.last.v, 2)} • single observation'
                                          : 'O ${fmt(r.first.v, 2)}   H ${fmt(vals.reduce(max), 2)}   L ${fmt(vals.reduce(min), 2)}   C ${fmt(r.last.v, 2)}',
                                      12,
                                      p.ink,
                                    ),
                                  ),
                                ),
                              ),
                            Expanded(
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTapUp: (e) =>
                                    setState(() => focus = e.localPosition),
                                onLongPressStart: (e) =>
                                    setState(() => focus = e.localPosition),
                                onLongPressMoveUpdate: (e) =>
                                    setState(() => focus = e.localPosition),
                                onScaleStart: (_) => base = scale,
                                onScaleUpdate: (e) => setState(() {
                                  focus = null;
                                  zoom = (base * e.scale).clamp(
                                    1.0,
                                    max(1.0, all.length / 2),
                                  );
                                  pan = (pan + e.focalPointDelta.dx * count / w)
                                      .clamp(
                                        0.0,
                                        max(
                                          0.0,
                                          all.length -
                                              (all.length / zoom)
                                                  .ceil()
                                                  .toDouble(),
                                        ),
                                      );
                                }),
                                child: SizedBox.expand(
                                  child: CustomPaint(
                                    key: const Key('fullscreen-trace'),
                                    painter: Trace(
                                      visible,
                                      p,
                                      m,
                                      false,
                                      drawCandles,
                                      widget.average,
                                      focus,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            if (!expanded && box.maxHeight > 165)
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 7,
                                ),
                                child: fit(
                                  text(
                                    m
                                        ? '−200% to +200%   •   Thresholds −20% / +20%   •   IST'
                                        : candles && !drawCandles
                                        ? 'Line only • insufficient prices for candles'
                                        : hasOhlc(series)
                                        ? 'Upstox OHLC   •   IST'
                                        : 'OHLC from observed prices   •   IST',
                                    11,
                                    p.sub,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ],
            ],
          ),
        ),
      );
    },
  );
}

class Trace extends CustomPainter {
  final List<List<Point>> rows;
  final InkSet p;
  final bool m, s, candles;
  final int avg;
  final Offset? focus;
  Trace(this.rows, this.p, this.m, this.s, this.candles, this.avg, this.focus);
  @override
  void paint(Canvas canvas, Size size) {
    if (rows.isEmpty || size.height < 48 && !s || size.width <= 62 && !s)
      return;
    final w = size.width - (s ? 0 : 62), h = size.height - (s ? 0 : 24);
    final values = rows.expand((r) => r).map((v) => v.v);
    final top = values.reduce(max), bottom = values.reduce(min);
    final pad = max(.05, (top - bottom) * .06);
    final hi = m ? 200.0 : top + pad, lo = m ? -200.0 : bottom - pad;
    const negative = Color(0xfff05a36);
    if (m && !s) {
      final border = (h - 8) * .45 + 4;
      canvas.drawRect(
        Rect.fromLTRB(0, 0, w, border),
        Paint()..color = p.green.withAlpha(19),
      );
      canvas.drawRect(
        Rect.fromLTRB(0, h - border, w, h),
        Paint()..color = negative.withAlpha(19),
      );
    }
    double x(int i) => (i + .5) * w / rows.length;
    double y(double v) => 4 + (hi - v) / max(.01, hi - lo) * (h - 8);
    final last = rows.last.last.v;
    final color = m
        ? (last < 0
              ? negative
              : last > 0
              ? p.green
              : p.sub)
        : last >= rows.first.first.v
        ? p.green
        : p.red;
    void line(Offset a, Offset b, Color c, [double width = 1]) =>
        canvas.drawLine(
          a,
          b,
          Paint()
            ..color = c
            ..strokeWidth = width,
        );
    void write(String label, double dx, double dy, Color c, [Color? bg]) {
      final tp = TextPainter(
        text: TextSpan(text: label, style: txt(10, c)),
        textDirection: TextDirection.ltr,
      )..layout();
      final off = Offset(
        dx.clamp(0.0, max(0.0, size.width - tp.width - 3)),
        dy.clamp(0.0, size.height - tp.height),
      );
      if (bg != null)
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            (off & tp.size).inflate(3),
            const Radius.circular(4),
          ),
          Paint()..color = bg,
        );
      tp.paint(canvas, off);
    }

    String val(double v) => '${v.toStringAsFixed(m ? 1 : 2)}${m ? '%' : ''}';
    if (!s) {
      for (int j = 0; j <= 4; j++) {
        final v = hi - (hi - lo) * j / 4;
        line(Offset(0, y(v)), Offset(w, y(v)), p.line);
        if ((y(v) - y(last)).abs() > 17) write(val(v), w + 6, y(v) - 6, p.sub);
        if (j <= min(4, rows.length - 1))
          write(
            time(
              rows[((rows.length - 1) * j / max(1, min(4, rows.length - 1)))
                      .round()]
                  .last
                  .date,
            ),
            x(
                  ((rows.length - 1) * j / max(1, min(4, rows.length - 1)))
                      .round(),
                ) -
                12,
            h + 7,
            p.sub,
          );
      }
      if (m)
        for (final v in [-20.0, 0.0, 20.0]) {
          if (v == 0) {
            line(Offset(0, y(0)), Offset(w, y(0)), p.sub);
            continue;
          }
          if (h > 285)
            write(
              v > 0 ? '+20%' : '−20%',
              2,
              y(v) - 7,
              v > 0 ? p.green : negative,
              p.card,
            );
          for (double a = 0; a < w; a += 7) {
            line(
              Offset(a, y(v)),
              Offset(a + 4, y(v)),
              p.mood(v).withAlpha(150),
            );
          }
        }
    }
    final path = Path(), ma = Path();
    var ema = rows.first.last.v;
    for (int i = 0; i < rows.length; i++) {
      final r = rows[i], close = r.last.v;
      if (candles) {
        final open = r.first.v;
        final c = open > close ? p.red : p.green;
        final prices = [open, ...r.map((v) => v.v)];
        line(
          Offset(x(i), y(prices.reduce(max))),
          Offset(x(i), y(prices.reduce(min))),
          c,
        );
        final bodyWidth = min(24.0, max(1.0, w / rows.length * .65));
        canvas.drawRect(
          Rect.fromCenter(
            center: Offset(x(i), (y(open) + y(close)) / 2),
            width: bodyWidth,
            height: max(1.5, (y(open) - y(close)).abs()),
          ),
          Paint()..color = r.length == 1 ? p.sub : c,
        );
      } else if (i == 0) {
        path.moveTo(x(i), y(close));
      } else {
        path.lineTo(x(i), y(close));
      }
      ema += (close - ema) / 3;
      final window = rows.sublist(max(0, i - 4), i + 1);
      final a = avg == 1
          ? window.fold<double>(0, (n, r) => n + r.last.v) / window.length
          : ema;
      if (i == 0) {
        ma.moveTo(x(i), y(a));
      } else {
        ma.lineTo(x(i), y(a));
      }
    }
    if (rows.length == 1)
      canvas.drawCircle(Offset(x(0), y(last)), 4, Paint()..color = color);
    if (m) {
      for (int i = 1; i < rows.length; i++) {
        final a = rows[i - 1].last.v, b = rows[i].last.v;
        final from = Offset(x(i - 1), y(a)), to = Offset(x(i), y(b));
        if (a * b < 0) {
          final mid = Offset.lerp(from, to, a / (a - b))!;
          line(from, mid, a < 0 ? negative : p.green, 2.3);
          line(mid, to, b < 0 ? negative : p.green, 2.3);
        } else {
          line(from, to, a + b < 0 ? negative : p.green, 2.3);
        }
      }
    } else if (!candles) {
      canvas.drawPath(
        path,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = 2,
      );
      path
        ..lineTo(x(rows.length - 1), h)
        ..lineTo(x(0), h)
        ..close();
      canvas.drawPath(
        path,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [color.withAlpha(48), color.withAlpha(0)],
          ).createShader(Offset.zero & size),
      );
    }
    if (avg > 0)
      canvas.drawPath(
        ma,
        Paint()
          ..color = p.blue
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      );
    if (s) return;
    write(val(last), w + 5, y(last) - 6, p.card, color);
    if (focus != null) {
      final i = (focus!.dx / w * rows.length).floor().clamp(0, rows.length - 1);
      final pt = rows[i].last;
      line(Offset(x(i), 0), Offset(x(i), h), p.sub);
      line(Offset(0, y(pt.v)), Offset(w, y(pt.v)), p.sub);
      canvas.drawCircle(Offset(x(i), y(pt.v)), 4, Paint()..color = color);
      write(
        '${two(pt.date.day)}/${two(pt.date.month)}  ${time(pt.date)}:${two(pt.date.second)}   ${val(pt.v)}',
        x(i) - 50,
        4,
        p.card,
        p.ink,
      );
    }
  }

  @override
  bool shouldRepaint(Trace old) {
    if (old.p.dark != p.dark ||
        old.m != m ||
        old.s != s ||
        old.candles != candles ||
        old.avg != avg ||
        old.focus != focus ||
        old.rows.length != rows.length)
      return true;
    for (var i = 0; i < rows.length; i++) {
      final a = rows[i], b = old.rows[i];
      if (a.length != b.length) return true;
      for (var j = 0; j < a.length; j++) {
        if (a[j] != b[j]) return true;
      }
    }
    return false;
  }
}
