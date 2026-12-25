import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tmt_cio/main.dart';

void main() {
  testWidgets('capture', (t) async {
    t.view.physicalSize = const Size(393, 852);
    t.view.devicePixelRatio = 1;
    await t.runAsync(() async {
      for (final f in ['Roboto', 'Inter', 'MaterialIcons']) {
        final data = File(
          f == 'MaterialIcons'
              ? '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf'
              : 'assets/Inter.ttf',
        ).readAsBytesSync();
        await (FontLoader(
          f,
        )..addFont(Future.value(ByteData.sublistView(data)))).load();
      }
    });
    SharedPreferences.setMockInitialValues({'ready': true});
    final k = GlobalKey();
    await t.pumpWidget(
      RepaintBoundary(
        key: k,
        child: Cio(await SharedPreferences.getInstance()),
      ),
    );
    Future<void> snap(String s) async {
      await t.pumpAndSettle();
      await t.runAsync(() async {
        final image =
            await (k.currentContext!.findRenderObject()
                    as RenderRepaintBoundary)
                .toImage(pixelRatio: 2);
        File(
          '${Platform.environment['SHOT_DIR'] ?? 'build'}/$s.png',
        ).writeAsBytesSync(
          (await image.toByteData(
            format: ui.ImageByteFormat.png,
          ))!.buffer.asUint8List(),
        );
      });
    }

    await t.pumpAndSettle();
    await t.tap(find.text('Preview sample data'));
    await t.pumpAndSettle();
    await snap('Warmup');
    await t.pump(const Duration(milliseconds: 300));
    await snap('White');
    await t.tap(find.byTooltip('Dark theme'));
    await snap('Dark');
    await t.dragFrom(const Offset(8, 670), const Offset(0, -560));
    await t.pumpAndSettle();
    await snap('Charts');
    for (final m in [true, false]) {
      final button = find.byTooltip(
        m ? 'View CIO momentum chart' : 'View spot chart',
      );
      await t.scrollUntilVisible(
        button,
        220,
        scrollable: find.byType(Scrollable).first,
      );
      await t.pumpAndSettle();
      await t.tap(button);
      await t.pumpAndSettle();
      if (!m) {
        await t.tap(find.byTooltip('Candlestick'));
        await t.tap(find.text('15m'));
        await t.pumpAndSettle();
      }
      await t.tap(find.byKey(const Key('fullscreen-trace')));
      await snap(m ? 'Momentum' : 'Spot');
      await t.pageBack();
      await t.pumpAndSettle();
    }
    for (final label in ['Chain', 'Replay', 'Alerts', 'Settings']) {
      await t.tap(find.text(label).first);
      await snap(label);
      if (label == 'Chain') {
        await t.tap(find.byTooltip('White theme'));
        await snap('CIO-White');
        await t.tap(find.byTooltip('Dark theme'));
        await t.pumpAndSettle();
      }
    }
    await t.dragFrom(const Offset(30, 670), const Offset(0, -520));
    await t.pumpAndSettle();
    await t.tap(find.text('Restart introduction'));
    await snap('Welcome');
  });
}
