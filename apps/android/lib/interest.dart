import 'dart:math';
import 'package:flutter/material.dart';
import 'market.dart';
import 'design.dart';
import 'chart_gestures.dart';

class PremiumCard extends StatelessWidget {
  final String name;
  final Frame? frame;
  final bool compact;
  const PremiumCard(this.name, this.frame, {super.key, this.compact = false});

  @override
  Widget build(BuildContext context) {
    final p = colors(context), f = frame;
    final d = f?.decay;
    final tone = d == null || d == 0
        ? p.neutral
        : d > 0
        ? p.green
        : p.red;
    if (compact) {
      Widget line(String value, double size, Color color) =>
          Center(child: fit(text(value, size, color)));
      String amount(double? v) =>
          v == null ? 'Data Unavailable' : '₹${fmt(v, 2)}';
      return panel([
        line(name, 13, p.ink),
        small,
        line(f == null ? 'ATM —' : 'ATM  ${fmt(f.atm)}', 12, p.blue),
        gap,
        line('Current premium', 11, p.sub),
        line(amount(f?.currentPremium), 15, p.ink),
        small,
        line('Opening premium', 11, p.sub),
        line(amount(f?.openPremium), 15, p.ink),
        Divider(color: p.line, height: 18),
        line('Decay since open', 12, p.sub),
        small,
        line(d == null ? 'Data Unavailable' : '${signed(d, 2)} pts', 16, tone),
        line(d == null ? '—' : '${signed(f!.decayPercent!, 2)}%', 14, tone),
      ], pad: 10);
    }
    Widget price(String title, double? value) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          fit(text(title, 11, p.sub)),
          small,
          fit(
            text(
              value == null ? 'Data Unavailable' : '₹${fmt(value, 2)}',
              value == null ? 12 : 18,
              value == null ? p.sub : p.ink,
            ),
          ),
        ],
      ),
    );
    return panel([
      pair(
        text('$name • Straddle', 14),
        tag(f == null ? 'ATM' : 'ATM  ${fmt(f.atm)}', p.blue),
      ),
      gap,
      Row(
        children: [
          price('Current premium', f?.currentPremium),
          space,
          price('Opening premium', f?.openPremium),
        ],
      ),
      Divider(color: p.line, height: 22),
      fit(text('Decay since open', 11, p.sub)),
      small,
      fit(
        text(
          d == null
              ? 'Data Unavailable'
              : '${signed(d, 2)} pts   (${signed(f!.decayPercent!, 2)}%)',
          14,
          tone,
          FontWeight.w700,
        ),
      ),
    ]);
  }
}

String oiUnits(num n) {
  if (n == 0) return '0';
  final cr = n.abs() >= 10000000;
  final v = n / (cr ? 10000000 : 100000);
  return '${fmt(v, v.abs() < .01 ? 5 : 2)}${cr ? "Cr" : "L"}';
}

class InterestChart extends StatefulWidget {
  final Frame frame;
  final String name;
  final VoidCallback? expand;
  final double height;
  const InterestChart(
    this.frame,
    this.name, {
    super.key,
    this.expand,
    this.height = 210,
  });
  @override
  State<InterestChart> createState() => _InterestChartState();
}

class _InterestChartState extends State<InterestChart> {
  double zoom = 1, pan = 0, initial = 1, anchor = 0;
  int? strike;
  @override
  Widget build(BuildContext context) {
    final f = widget.frame, p = colors(context);
    final rows = f.near;
    final selected = rows.where((r) => r.price == strike).firstOrNull;
    final t = f.stamp;
    Widget legend(String label, Color color) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(width: 8, height: 8, color: color),
        const SizedBox(width: 4),
        text(label, 11, p.sub),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        pair(
          text('${widget.name} • OI change', 14),
          widget.expand == null
              ? IconButton(
                  tooltip: 'Reset OI view',
                  onPressed: () => setState(() {
                    zoom = 1;
                    pan = 0;
                    strike = null;
                  }),
                  icon: const Icon(Icons.refresh),
                )
              : IconButton(
                  tooltip: 'View OI change chart',
                  onPressed: widget.expand,
                  icon: const Icon(Icons.fullscreen),
                ),
        ),
        Wrap(
          spacing: 12,
          runSpacing: 6,
          children: [
            legend('Put', p.green),
            legend('Call', p.red),
            legend('ATM', p.blue),
            legend('Spot ${fmt(f.spot, 2)}', Colors.orange),
          ],
        ),
        small,
        text(
          '${two(t.day)}/${two(t.month)}  ${time(t)}:${two(t.second)} IST  •  vs previous close',
          11,
          p.sub,
        ),
        small,
        SizedBox(
          height: widget.height,
          child: LayoutBuilder(
            builder: (context, box) {
              final width = max(1.0, box.maxWidth - _Bars.axis);
              final step = width / 11 * zoom;
              final offset = pan * width;
              void inspect(Offset pos) {
                final i = ((pos.dx - _Bars.axis + offset) / step).floor();
                setState(
                  () => strike = i >= 0 && i < 11 ? rows[i].price : null,
                );
              }

              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapUp: (e) => inspect(e.localPosition),
                onLongPressStart: (e) => inspect(e.localPosition),
                onLongPressMoveUpdate: (e) => inspect(e.localPosition),
                onDoubleTap: () => setState(() {
                  zoom = 1;
                  pan = 0;
                  strike = null;
                }),
                child: scrollablePlot(
                  onScaleStart: (e) {
                    initial = zoom;
                    anchor =
                        (pan + (e.localFocalPoint.dx - _Bars.axis) / width) /
                        zoom;
                  },
                  onScaleUpdate: (e) => setState(() {
                    zoom = (initial * e.scale).clamp(1.0, 5.0);
                    pan =
                        (anchor * zoom -
                                (e.localFocalPoint.dx - _Bars.axis) / width)
                            .clamp(0.0, zoom - 1);
                    strike = null;
                  }),
                  child: CustomPaint(
                    size: Size.infinite,
                    painter: _Bars(f, p, step, offset, strike),
                  ),
                ),
              );
            },
          ),
        ),
        if (selected != null)
          Container(
            padding: const EdgeInsets.all(8),
            color: p.blue.withAlpha(15),
            child: Wrap(
              spacing: 12,
              runSpacing: 4,
              children: [
                text(fmt(selected.price), 12, p.ink),
                text('Put ${signed(selected.put.change)}', 12, p.green),
                text('Call ${signed(selected.call.change)}', 12, p.red),
              ],
            ),
          )
        else
          text('Tap for values  •  Pinch to zoom  •  Drag to pan', 10, p.sub),
      ],
    );
  }
}

class _Bars extends CustomPainter {
  static const axis = 61.0;
  final Frame f;
  final InkSet p;
  final double step, offset;
  final int? selection;
  _Bars(this.f, this.p, this.step, this.offset, this.selection);
  @override
  void paint(Canvas c, Size size) {
    final rows = f.near;
    final values = [
      0,
      for (final r in rows) ...[r.call.change, r.put.change],
    ];
    final hi = values.reduce(max).toDouble(),
        lo = values.reduce(min).toDouble();
    final range = max(1.0, hi - lo);
    final upper = hi + range * .1, lower = lo - range * .1;
    final h = size.height - 42;
    double y(num v) => 8 + (upper - v) / (upper - lower) * h;
    double x(int i) => axis + step * (i + .5) - offset;
    void label(String s, double dx, double dy, Color color, double width) {
      final tp = TextPainter(
        text: TextSpan(text: s, style: txt(10, color)),
        textDirection: TextDirection.ltr,
      )..layout();
      c.save();
      c.translate(dx, dy);
      final k = min(1.0, width / tp.width);
      c.scale(k, k);
      tp.paint(c, Offset(-tp.width / 2, -tp.height / 2));
      c.restore();
    }

    void line(
      double x1,
      double y1,
      double x2,
      double y2,
      Color color,
      double w,
    ) => c.drawLine(
      Offset(x1, y1),
      Offset(x2, y2),
      Paint()
        ..color = color
        ..strokeWidth = w,
    );
    for (final n in {hi, hi / 2, lo, lo / 2, 0.0}) {
      if (n != 0 &&
          ((y(n) - y(0)).abs() < 15 ||
              ((n == hi / 2 || n == lo / 2) && (y(n) - y(n * 2)).abs() < 15)))
        continue;
      line(axis, y(n), size.width, y(n), p.line, 1);
      label(oiUnits(n), axis / 2, y(n), p.sub, axis - 5);
    }
    c.save();
    c.clipRect(Rect.fromLTRB(axis, 0, size.width, size.height));
    final stride = (36 / step).ceil().clamp(1, 5);
    for (final (i, r) in rows.indexed) {
      final dx = x(i);
      if (r.price == selection || i == 5)
        c.drawRect(
          Rect.fromLTWH(dx - step / 2, 0, step, h + 16),
          Paint()..color = p.blue.withAlpha(r.price == selection ? 42 : 18),
        );
      if (i == 5) line(dx, 0, dx, h + 14, p.blue, 1.6);
      for (final (value, sign, color) in [
        (r.put.change, -1, p.green),
        (r.call.change, 1, p.red),
      ]) {
        final mid = dx + sign * step * .19;
        c.drawRect(
          Rect.fromLTRB(
            mid - step * .15,
            min(y(0), y(value)),
            mid + step * .15,
            max(y(0), y(value)),
          ),
          Paint()..color = color,
        );
      }
      if ((i - 5) % stride == 0)
        label(
          '${r.price}',
          dx,
          h + 27,
          i == 5 ? p.blue : p.sub,
          step * stride - 2,
        );
    }
    line(axis, y(0), size.width, y(0), p.sub, 1.1);
    final j = rows[5].price > f.spot ? 4 : 5;
    final spot =
        x(j) +
        step * (f.spot - rows[j].price) / (rows[j + 1].price - rows[j].price);
    for (double k = 0; k < h + 13; k += 7) {
      line(spot, k, spot, k + 4, Colors.orange, 2);
    }
    c.restore();
  }

  @override
  bool shouldRepaint(_Bars old) =>
      old.f != f ||
      old.p != p ||
      old.step != step ||
      old.offset != offset ||
      old.selection != selection;
}
