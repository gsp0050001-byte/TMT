import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

// Leave a single vertical swipe to the enclosing list. Once a pinch or
// horizontal pan starts, keep the whole gesture with the chart.
class _ChartScale extends ScaleGestureRecognizer {
  Offset? origin;

  @override
  void handleEvent(PointerEvent event) {
    if (event is PointerDownEvent) {
      origin = pointerCount == 0 ? event.position : null;
    } else if (event is PointerMoveEvent && origin != null) {
      final delta = event.position - origin!;
      if (delta.distance > computeHitSlop(event.kind, gestureSettings)) {
        origin = null;
        if (delta.dy.abs() > delta.dx.abs()) {
          resolve(GestureDisposition.rejected);
          return;
        }
      }
    }
    super.handleEvent(event);
  }
}

Widget scrollablePlot({
  required GestureScaleStartCallback? onScaleStart,
  required GestureScaleUpdateCallback? onScaleUpdate,
  required Widget child,
}) => RawGestureDetector(
  gestures: {
    if (onScaleUpdate != null)
      _ChartScale: GestureRecognizerFactoryWithHandlers<_ChartScale>(
        _ChartScale.new,
        (r) => r
          ..onStart = onScaleStart
          ..onUpdate = onScaleUpdate,
      ),
  },
  child: RepaintBoundary(child: child),
);
