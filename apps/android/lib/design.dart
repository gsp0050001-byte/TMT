import 'package:flutter/material.dart';
import 'market.dart';

const gap = SizedBox(height: 12),
    space = SizedBox(width: 8),
    small = SizedBox(height: 6);
const amber = Color(0xffaf5009);

class InkSet extends ThemeExtension<InkSet> {
  final bool dark;
  const InkSet(this.dark);
  Color get bg => Color(dark ? 0xff0b111b : 0xfff5f7fa);
  Color get card => Color(dark ? 0xff141e2c : 0xffffffff);
  Color get ink => Color(dark ? 0xfff8fafc : 0xff172033);
  Color get sub => Color(dark ? 0xff94a3b8 : 0xff64748b);
  Color get line => Color(dark ? 0xff263343 : 0xffe2e8f0);
  Color get green => Color(dark ? 0xff22c55e : 0xff15803d);
  Color get red => Color(dark ? 0xfff05235 : 0xffdc4935);
  Color get blue => Color(dark ? 0xff60a5fa : 0xff2563eb);
  Color get neutral => Color(dark ? 0xffffffff : 0xff475569);
  Color mood(num n) => n >= 20
      ? green
      : n <= -20
      ? red
      : neutral;
  @override
  InkSet copyWith({bool? dark}) => InkSet(dark ?? this.dark);
  @override
  InkSet lerp(InkSet? other, double t) => t < .5 ? this : other ?? this;
}

InkSet colors(BuildContext context) => Theme.of(context).extension<InkSet>()!;
ThemeData style(bool dark) {
  final p = InkSet(dark);
  final scheme = ColorScheme(
    brightness: dark ? Brightness.dark : Brightness.light,
    primary: p.green,
    onPrimary: dark ? p.bg : p.card,
    secondary: p.blue,
    onSecondary: p.card,
    error: p.red,
    onError: Colors.white,
    surface: p.card,
    onSurface: p.ink,
    onSurfaceVariant: p.sub,
    outline: p.sub,
    outlineVariant: p.line,
    surfaceContainerHighest: p.bg,
    surfaceContainer: p.bg,
    primaryContainer: p.green.withAlpha(25),
    onPrimaryContainer: p.green,
    surfaceTint: Colors.transparent,
  );
  final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(12));
  return ThemeData(
    useMaterial3: true,
    fontFamily: 'Inter',
    colorScheme: scheme,
    extensions: [p],
    scaffoldBackgroundColor: p.bg,
    dividerColor: p.line,
    appBarTheme: AppBarTheme(
      backgroundColor: p.card,
      foregroundColor: p.ink,
      surfaceTintColor: Colors.transparent,
      titleTextStyle: txt(17, p.ink),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: p.card,
      showDragHandle: true,
    ),
    dividerTheme: DividerThemeData(color: p.line, thickness: 1, space: 20),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: p.ink,
      contentTextStyle: txt(13, p.card),
      behavior: SnackBarBehavior.floating,
    ),
    listTileTheme: ListTileThemeData(
      iconColor: p.sub,
      contentPadding: EdgeInsets.zero,
      minTileHeight: 48,
      titleTextStyle: txt(14, p.ink),
      subtitleTextStyle: txt(12, p.sub, FontWeight.w500),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(72, 46),
        shape: shape,
        textStyle: txt(14),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: p.bg,
      isDense: true,
      contentPadding: const EdgeInsets.all(14),
      enabledBorder: OutlineInputBorder(
        borderSide: BorderSide(color: p.line),
        borderRadius: BorderRadius.circular(12),
      ),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
    ),
  );
}

TextStyle txt(double size, [Color? c, FontWeight weight = FontWeight.w600]) =>
    TextStyle(
      fontSize: size,
      fontWeight: weight,
      fontFamily: 'Inter',
      color: c,
      letterSpacing: size >= 18 ? -.7 : -.15,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
Widget text(
  String s, [
  double size = 13,
  Color? c,
  FontWeight w = FontWeight.w600,
]) => Text(s, style: txt(size, c, w));
Widget fit(Widget w) =>
    FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: w);
Widget pair(Widget a, Widget b) => Row(
  children: [
    Expanded(child: fit(a)),
    space,
    b,
  ],
);
Widget tag(String s, Color c) => DecoratedBox(
  decoration: BoxDecoration(
    color: c.withAlpha(23),
    borderRadius: BorderRadius.circular(7),
  ),
  child: Padding(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
    child: text(s, 11, c, FontWeight.w700),
  ),
);
Widget panel(List<Widget> children, {double pad = 14}) => Builder(
  builder: (context) {
    final p = colors(context);
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: EdgeInsets.all(pad),
      decoration: BoxDecoration(
        border: Border.all(color: p.line),
        color: p.card,
        borderRadius: BorderRadius.circular(16),
        boxShadow: const [
          BoxShadow(
            color: Color(0x050e2633),
            offset: Offset(0, 3),
            blurRadius: 8,
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
  },
);
Widget segments(
  List<String> labels,
  int active,
  ValueChanged<int> set, {
  bool underline = false,
}) => Builder(
  builder: (context) {
    final p = colors(context);
    return Container(
      decoration: BoxDecoration(
        color: underline ? null : p.line.withAlpha(140),
        borderRadius: BorderRadius.circular(12),
      ),
      padding: EdgeInsets.all(underline ? 0 : 4),
      child: Row(
        children: [
          for (final (i, s) in labels.indexed)
            Expanded(
              flex: s.length > 8
                  ? 14
                  : s == 'ALL'
                  ? 6
                  : 10,
              child: Semantics(
                button: true,
                selected: i == active,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => set(i),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    height: underline ? 44 : 36,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: !underline && i == active ? p.card : null,
                      borderRadius: underline ? null : BorderRadius.circular(9),
                      border: underline
                          ? Border(
                              bottom: BorderSide(
                                color: i == active ? p.green : p.line,
                                width: i == active ? 2 : 1,
                              ),
                            )
                          : null,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: fit(
                        text(
                          s,
                          12,
                          i == active ? p.green : p.sub,
                          FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  },
);
Widget logo([double size = 36]) =>
    Image.asset('assets/brand.png', width: size, height: size);
Widget brand(InkSet p) => Row(
  mainAxisSize: MainAxisSize.min,
  children: [
    logo(),
    space,
    Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            text('TMT ', 18, p.ink, FontWeight.w800),
            text('CIO', 18, p.green, FontWeight.w800),
          ],
        ),
        text('Market Intelligence', 10, p.sub),
      ],
    ),
  ],
);
Widget ring(Frame f, double size) => Builder(
  builder: (context) {
    final p = colors(context);
    final c = p.mood(f.score);
    return SizedBox.square(
      dimension: size,
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: f.score),
        duration: const Duration(milliseconds: 480),
        curve: Curves.easeOutCubic,
        builder: (_, v, _) => Stack(
          alignment: Alignment.center,
          children: [
            Positioned.fill(
              child: Padding(
                padding: const EdgeInsets.all(6),
                child: CircularProgressIndicator(
                  strokeWidth: size * .067,
                  strokeCap: StrokeCap.round,
                  value: v.abs() / 200,
                  color: c,
                  backgroundColor: c.withAlpha(32),
                ),
              ),
            ),
            Padding(
              padding: EdgeInsets.all(size * .12),
              child: fit(
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    text('CIO', 12, p.sub),
                    text('${signed(v, 2)}%', size * .166, c, FontWeight.w800),
                    if (size > 100) text(sentiment(f.score), 12, c),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  },
);

class Skeleton extends StatelessWidget {
  const Skeleton({super.key});
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: .35, end: 1),
    duration: const Duration(milliseconds: 750),
    builder: (_, a, _) => Opacity(
      opacity: a,
      child: panel([
        for (final width in [.6, 1.0, .8])
          Container(
            height: 20,
            margin: const EdgeInsets.all(8),
            alignment: Alignment.centerLeft,
            child: FractionallySizedBox(
              widthFactor: width,
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(6),
                  color: colors(context).line,
                ),
              ),
            ),
          ),
      ]),
    ),
  );
}
