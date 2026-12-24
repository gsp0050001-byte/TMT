import 'dart:math';
import 'package:flutter/material.dart';
import 'design.dart';
import 'market.dart';

typedef Point = ({DateTime date, double v});

class Series extends StatelessWidget {
  final List<Point> data;
  final bool momentum, spark;
  final int initial;
  const Series(
    this.data, {
    super.key,
    this.momentum = false,
    this.spark = false,
    this.initial = 0,
  });
  @override
  Widget build(BuildContext context) => _Graph(data, momentum, spark, initial);
}

class _Graph extends StatefulWidget {
  final List<Point> data;
  final bool momentum, spark;
  final int initial;
  const _Graph(this.data, this.momentum, this.spark, this.initial);
  @override
  State<_Graph> createState() => _GraphState();
}

class _GraphState extends State<_Graph> {
  late int mode = widget.initial;
  int average = 0, interval = 0;
  double zoom = 1, pan = 0, start = 1;
  Offset? focus;
  @override
  Widget build(BuildContext context) {
    final p = colors(context);
    final m = widget.momentum, s = widget.spark;
    if (widget.data.length < 2)
      return Center(child: text('Waiting for more observations', 12, p.sub));
    final minutes = [0, 5, 15, 30][interval];
    final groups = <int, List<Point>>{};
    for (final pt in widget.data) {
      final k = minutes == 0
          ? pt.date.millisecondsSinceEpoch
          : pt.date.millisecondsSinceEpoch ~/ (60000 * minutes);
      (groups[k] ??= []).add(pt);
    }
    final all = groups.values.toList();
    final count = max(1, (all.length / zoom).ceil());
    final end = all.length - pan.round().clamp(0, all.length - count);
    final rows = all.sublist(end - count, end);
    final vals = widget.data.map((v) => v.v);
    final unit = m ? '%' : '';
    final graph = LayoutBuilder(
      builder: (context, box) {
        final w = box.maxWidth;
        return GestureDetector(
          onTapDown: s ? null : (d) => setState(() => focus = d.localPosition),
          onDoubleTap: s
              ? null
              : () => setState(() {
                  zoom = 1;
                  pan = 0;
                  focus = null;
                }),
          onLongPressMoveUpdate: s
              ? null
              : (d) => setState(() => focus = d.localPosition),
          onScaleStart: s
              ? null
              : (d) {
                  start = zoom;
                },
          onScaleUpdate: s
              ? null
              : (d) => setState(() {
                  focus = null;
                  zoom = (start * d.scale).clamp(1.0, max(1.0, all.length / 4));
                  pan = (pan + d.focalPointDelta.dx * count / w).clamp(
                    0.0,
                    (all.length - count).toDouble(),
                  );
                }),
          child: CustomPaint(
            size: Size(w, box.maxHeight),
            painter: Trace(rows, p, m, s, mode == 1, average, focus),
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
            tooltip: 'Fullscreen',
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => Scaffold(
                  appBar: AppBar(
                    title: text(m ? 'CIO momentum' : 'Spot chart', 16),
                  ),
                  body: SafeArea(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: SingleChildScrollView(
                        child: _GraphFull(widget, mode, average, interval),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            icon: const Icon(Icons.fullscreen, size: 21),
          ),
        ),
        pair(
          text('H  ${fmt(vals.reduce(max), 2)}$unit', 11, p.green),
          text('L  ${fmt(vals.reduce(min), 2)}$unit', 11, p.red),
        ),
        gap,
        SizedBox(height: 188, child: graph),
        small,
        Row(
          children: [
            Expanded(
              child: segments(
                ['Ticks', '5m', '15m', '30m'],
                interval,
                (v) => setState(() {
                  interval = v;
                  pan = 0;
                  zoom = 1;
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
                onPressed: () => setState(() => mode = 1 - mode),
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

class _GraphFull extends StatelessWidget {
  final _Graph input;
  final int mode, avg, interval;
  const _GraphFull(this.input, this.mode, this.avg, this.interval);
  @override
  Widget build(BuildContext context) => SizedBox(
    height: max(230.0, MediaQuery.sizeOf(context).height - 144),
    child: InteractiveViewer(
      maxScale: 6,
      child: CustomPaint(
        painter: Trace(
          group(),
          colors(context),
          input.momentum,
          false,
          mode == 1,
          avg,
          null,
        ),
      ),
    ),
  );
  List<List<Point>> group() {
    final d = <int, List<Point>>{};
    for (final p in input.data) {
      (d[p.date.millisecondsSinceEpoch ~/
                  [1, 300000, 900000, 1800000][interval]] ??=
              [])
          .add(p);
    }
    return d.values.toList();
  }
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
    final w = size.width - (s ? 0 : 62), h = size.height - (s ? 0 : 24);
    final values = rows.expand((r) => r).map((v) => v.v);
    final hi = max(values.reduce(max), m ? 25.0 : double.negativeInfinity),
        lo = min(values.reduce(min), m ? -25.0 : double.infinity);
    double x(int i) => (i + .5) * w / rows.length;
    double y(double v) => 4 + (hi - v) / max(.01, hi - lo) * (h - 8);
    final last = rows.last.last.v;
    final color = m
        ? p.mood(last)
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
        if (j < rows.length)
          write(
            time(rows[((rows.length - 1) * j / 4).round()].last.date),
            w * j / 4 - 12,
            h + 7,
            p.sub,
          );
      }
      if (m)
        for (final v in [-20.0, 0.0, 20.0]) {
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
        final open = i == 0 ? r.first.v : rows[i - 1].last.v;
        final c = open > close ? p.red : p.green;
        final prices = [open, ...r.map((v) => v.v)];
        line(
          Offset(x(i), y(prices.reduce(max))),
          Offset(x(i), y(prices.reduce(min))),
          c,
        );
        line(
          Offset(x(i), y(open)),
          Offset(x(i), y(close) + .5),
          c,
          max(1, w / rows.length * .62),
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
    if (!candles) {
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
      write('${time(pt.date)}   ${val(pt.v)}', x(i) - 50, 4, p.card, p.ink);
    }
  }

  @override
  bool shouldRepaint(Trace oldDelegate) => true;
}
