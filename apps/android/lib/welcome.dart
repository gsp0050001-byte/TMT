import 'dart:math';
import 'package:flutter/material.dart';
import 'design.dart';
import 'services.dart';

class Welcome extends StatefulWidget {
  final int theme;
  final ValueChanged<int> setTheme;
  final ValueChanged<bool> finish, push;
  const Welcome(this.theme, this.setTheme, this.finish, this.push, {super.key});
  @override
  State<Welcome> createState() => _WelcomeState();
}

class _WelcomeState extends State<Welcome> {
  int step = 0;
  @override
  Widget build(BuildContext context) {
    final p = colors(context);
    const titles = [
      'Welcome to TMT CIO',
      'Understand CIO market sentiment',
      'Explore the option chain',
      'Discover trading charts',
      'Replay a market session',
      'Personalize your theme',
      'Market alerts',
      'Your workspace is ready',
    ];
    const body = [
      'Market Intelligence for NIFTY, BANKNIFTY and SENSEX. Explore sample sessions before connecting Upstox.',
      'Compare put and call OI changes across 11 strikes. At +20% or higher sentiment is positive. At −20% or lower it is negative.',
      'Swipe to compare Greeks and volume. Tap a strike to see both sides together.',
      'Pinch to zoom, drag to pan and tap to inspect a price. Switch between lines and candles.',
      'Move through a sample session with synchronized spot prices, OI and momentum.',
      'Choose a palette for every screen. System follows your device.',
      'Enable Firebase market updates, or set local conditions in Alerts.',
      'Sign in to sync your profile or continue as a guest.',
    ];
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        children: [
          pair(
            brand(p),
            TextButton(
              onPressed: () => widget.finish(false),
              child: const Text('Skip'),
            ),
          ),
          Expanded(
            child: Center(
              child: SingleChildScrollView(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 300),
                  child: Column(
                    key: ValueKey(step),
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      TweenAnimationBuilder<double>(
                        tween: Tween(begin: 0, end: 1),
                        duration: const Duration(milliseconds: 700),
                        builder: (_, v, _) => CustomPaint(
                          size: Size(
                            double.infinity,
                            min(MediaQuery.sizeOf(context).height * .33, 300),
                          ),
                          painter: Art(step, v, p),
                        ),
                      ),
                      gap,
                      text('0${step + 1}  /  08', 12, p.green),
                      gap,
                      text(titles[step], 25, p.ink, FontWeight.bold),
                      gap,
                      text(body[step], 15, p.sub, FontWeight.w500),
                      gap,
                      if (step == 5)
                        Row(
                          children: [
                            for (final (i, label) in [
                              'System',
                              'White',
                              'Dark',
                            ].indexed)
                              Expanded(
                                child: InkWell(
                                  onTap: () => widget.setTheme(i),
                                  child: Container(
                                    margin: const EdgeInsets.all(3),
                                    padding: const EdgeInsets.all(12),
                                    decoration: BoxDecoration(
                                      color: i == 2
                                          ? const InkSet(true).card
                                          : i == 1
                                          ? Colors.white
                                          : p.bg,
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(
                                        color: i == widget.theme
                                            ? p.green
                                            : p.line,
                                        width: 2,
                                      ),
                                    ),
                                    child: Column(
                                      children: [
                                        Icon(
                                          [
                                            Icons.brightness_auto,
                                            Icons.sunny,
                                            Icons.nightlight,
                                          ][i],
                                          color: p.green,
                                        ),
                                        small,
                                        fit(
                                          text(
                                            label,
                                            12,
                                            i == 2
                                                ? Colors.white
                                                : i == 1
                                                ? Colors.black
                                                : p.ink,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      if (step == 6)
                        OutlinedButton(
                          onPressed: pushConfigured
                              ? () => widget.push(true)
                              : null,
                          child: Text(
                            pushConfigured
                                ? 'Allow market notifications'
                                : 'Firebase not configured',
                          ),
                        ),
                      if (step == 7)
                        TextButton(
                          onPressed: () => widget.finish(true),
                          child: const Text('Login or sign up'),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Row(
            children: [
              for (int i = 0; i < 8; i++)
                AnimatedContainer(
                  duration: const Duration(milliseconds: 250),
                  height: 5,
                  width: step == i ? 28 : 10,
                  margin: const EdgeInsets.only(right: 4),
                  decoration: BoxDecoration(
                    color: i <= step ? p.green : p.line,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
            ],
          ),
          gap,
          Row(
            children: [
              if (step > 0)
                TextButton(
                  onPressed: () => setState(() => step--),
                  child: const Text('Back'),
                ),
              Expanded(
                child: FilledButton(
                  onPressed: () =>
                      step == 7 ? widget.finish(false) : setState(() => step++),
                  child: Text(step == 7 ? 'Get Started' : 'Next'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class Art extends CustomPainter {
  final int step;
  final double progress;
  final InkSet p;
  Art(this.step, this.progress, this.p);
  @override
  void paint(Canvas c, Size size) {
    c.translate(size.width / 2, size.height / 2);
    final scale = min(size.width / 320, size.height / 232);
    c.scale(scale);
    void box(
      double x,
      double y,
      double w,
      double h,
      Color color, [
      double r = 8,
    ]) => c.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(x, y, w, h), Radius.circular(r)),
      Paint()..color = color,
    );
    for (int i = 0; i < 4; i++) {
      c.drawCircle(
        Offset.zero,
        50 + i * 22,
        Paint()
          ..color = p.green.withAlpha(16)
          ..style = PaintingStyle.stroke,
      );
    }
    box(-126, -78, 252, 166, p.green.withAlpha(26), 20);
    box(-126, -84, 252, 164, p.card, 20);
    for (int i = 0; i < 6; i++) {
      box(-108, -62 + i * 24, 216, 1, p.line);
    }
    if (step == 1 || step == 4) {
      for (final a in [false, true]) {
        c.drawArc(
          const Rect.fromLTWH(-56, -56, 112, 112),
          -pi / 2,
          a ? progress * 4.5 : 2 * pi,
          false,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 12
            ..strokeCap = StrokeCap.round
            ..color = (a ? p.green : p.line),
        );
      }
    } else if (step == 2 || step == 5) {
      for (int i = 0; i < 5; i++) {
        final y = -62.0 + i * 26;
        box(-20, y, 40, 18, p.line);
        box(
          -28 - (40 + i * 9) * progress,
          y,
          (40 + i * 9) * progress,
          18,
          p.red.withAlpha(150),
        );
        box(28, y, (80 - i * 10) * progress, 18, p.green);
      }
    } else {
      for (int i = 0; i < 13; i++) {
        final x = -104.0 + i * 17,
            y = progress * (36 - i * 6 + sin(i * 1.6) * 18);
        final color = i % 3 == 1 ? p.red : p.green;
        box(x, y - 21, 2, 42, color);
        box(x - 4, y - 12, 10, 24, color, 2);
      }
    }
    final icon = [
      Icons.trending_up,
      Icons.insights,
      Icons.layers_outlined,
      Icons.candlestick_chart,
      Icons.replay,
      Icons.contrast,
      Icons.notifications_active_outlined,
      Icons.person_outline,
    ][step];
    final center = step == 4 || step == 1 ? Offset.zero : const Offset(103, 60);
    c.drawCircle(center, 29, Paint()..color = p.green);
    final tp = TextPainter(
      text: TextSpan(
        text: String.fromCharCode(icon.codePoint),
        style: TextStyle(
          fontFamily: icon.fontFamily,
          fontSize: 32,
          color: p.card,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(c, center - const Offset(16, 16));
  }

  @override
  bool shouldRepaint(Art oldDelegate) => true;
}
