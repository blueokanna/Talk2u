import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:talk2u/src/rendering/aurora_engine.dart';
import 'package:talk2u/src/rendering/motion_policy.dart';
import 'package:talk2u/src/widgets/aurora_backdrop.dart';

Widget _app({
  required ValueChanged<AuroraClock> capture,
  Widget child = const SizedBox(),
  bool reducedMotion = false,
}) => MediaQuery(
  data: MediaQueryData(
    size: const Size(400, 300),
    disableAnimations: reducedMotion,
  ),
  child: Directionality(
    textDirection: TextDirection.ltr,
    child: Theme(
      data: ThemeData(),
      child: AppMotionScope(
        child: AuroraEngine(
          child: Builder(
            builder: (context) {
              capture(AuroraEngine.of(context));
              return child;
            },
          ),
        ),
      ),
    ),
  ),
);

const _backdrop = AuroraBackdrop(child: SizedBox.expand());

Widget _visibility({required bool visible, Widget child = _backdrop}) =>
    TickerMode(
      enabled: visible,
      child: Offstage(offstage: !visible, child: child),
    );

class _ImmediateRoute extends MaterialPageRoute<void> {
  _ImmediateRoute(Widget child) : super(builder: (_) => child);

  @override
  Duration get transitionDuration => Duration.zero;

  @override
  Duration get reverseTransitionDuration => Duration.zero;
}

void main() {
  testWidgets('reading the clock without a consumer schedules no frames', (
    tester,
  ) async {
    late AuroraClock clock;
    await tester.pumpWidget(_app(capture: (value) => clock = value));
    expect(clock.running, isFalse);
    expect(tester.binding.transientCallbackCount, 0);
    expect(tester.binding.hasScheduledFrame, isFalse);

    await tester.pump(const Duration(seconds: 30));
    expect(clock.seconds, 0);
    expect(tester.binding.transientCallbackCount, 0);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('first and last listeners own the ticker and preserve phase', (
    tester,
  ) async {
    late AuroraClock clock;
    await tester.pumpWidget(_app(capture: (value) => clock = value));
    var notifications = 0;
    void listener() => notifications++;
    void otherListener() {}

    clock.addListener(listener);
    clock.addListener(listener);
    clock.addListener(otherListener);
    expect(clock.running, isTrue);
    expect(tester.binding.transientCallbackCount, 1);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(notifications, greaterThan(0));
    final phase = clock.seconds;

    clock.removeListener(listener);
    clock.removeListener(otherListener);
    expect(clock.running, isTrue); // One duplicate registration remains.
    clock.removeListener(listener);
    clock.removeListener(otherListener); // Removing an absent listener is safe.
    expect(clock.running, isFalse);
    expect(tester.binding.transientCallbackCount, 0);
    final stoppedNotifications = notifications;
    await tester.pump(const Duration(seconds: 45));
    expect(clock.seconds, phase);
    expect(notifications, stoppedNotifications);
    expect(tester.binding.hasScheduledFrame, isFalse);

    clock.addListener(listener);
    await tester.pump();
    expect(clock.seconds, phase);
    await tester.pump(const Duration(milliseconds: 50));
    expect(clock.seconds, closeTo(phase + 0.05, 0.000001));
    clock.removeListener(listener);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a listener removing itself on a tick stops further callbacks', (
    tester,
  ) async {
    late AuroraClock clock;
    await tester.pumpWidget(_app(capture: (value) => clock = value));
    var notifications = 0;
    void listener() {
      notifications++;
      clock.removeListener(listener);
    }

    clock.addListener(listener);
    await tester.pump();
    expect(notifications, 1);
    expect(clock.running, isFalse);
    expect(tester.binding.transientCallbackCount, 0);
    await tester.pump(const Duration(seconds: 1));
    expect(notifications, 1);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('visible backdrops share one ticker and detach independently', (
    tester,
  ) async {
    late AuroraClock clock;
    Widget app(bool first, bool second) => _app(
      capture: (value) => clock = value,
      child: Stack(
        children: [
          _visibility(visible: first),
          _visibility(visible: second),
        ],
      ),
    );

    await tester.pumpWidget(app(true, true));
    expect(clock.running, isTrue);
    expect(tester.binding.transientCallbackCount, 1);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pumpWidget(app(false, true));
    expect(clock.running, isTrue);
    expect(tester.binding.transientCallbackCount, 1);
    await tester.pumpWidget(app(false, false));
    final phase = clock.seconds;
    expect(clock.running, isFalse);
    expect(tester.binding.transientCallbackCount, 0);
    await tester.pump(const Duration(seconds: 2));
    expect(clock.seconds, phase);
    expect(tester.binding.hasScheduledFrame, isFalse);
    await tester.pumpWidget(app(true, false));
    expect(clock.running, isTrue);
    expect(clock.seconds, phase);
    await tester.pump(const Duration(milliseconds: 50));
    expect(clock.seconds, closeTo(phase + 0.05, 0.000001));
    await tester.pumpWidget(const SizedBox());
    expect(tester.binding.transientCallbackCount, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('covered maintained routes stop and resume on navigation', (
    tester,
  ) async {
    late AuroraClock clock;
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigator,
        builder: (context, child) => AppMotionScope(
          child: AuroraEngine(
            child: Builder(
              builder: (context) {
                clock = AuroraEngine.of(context);
                return child!;
              },
            ),
          ),
        ),
        home: const Scaffold(body: Text('chat')),
      ),
    );
    expect(clock.running, isFalse);
    navigator.currentState!.push(_ImmediateRoute(_backdrop));
    await tester.pump();
    await tester.pump();
    expect(clock.running, isTrue);
    await tester.pump(const Duration(milliseconds: 50));

    final backdropRoute = ModalRoute.of(
      tester.element(find.byType(AuroraBackdrop)),
    )!;
    navigator.currentState!.push(
      RawDialogRoute<void>(
        pageBuilder: (_, animation, secondaryAnimation) => const SizedBox(),
        transitionDuration: Duration.zero,
        barrierDismissible: false,
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(backdropRoute.isCurrent, isFalse);
    expect(find.byType(AuroraBackdrop), findsOneWidget);
    expect(clock.running, isTrue); // Still visible through the overlay.
    navigator.currentState!.pop();
    await tester.pump();
    await tester.pump();

    navigator.currentState!.push(
      _ImmediateRoute(const Scaffold(body: Text('covered'))),
    );
    await tester.pump();
    await tester.pump();
    expect(find.byType(AuroraBackdrop, skipOffstage: false), findsOneWidget);
    expect(find.byType(AuroraBackdrop), findsNothing);
    expect(clock.running, isFalse);
    await tester.pumpAndSettle();
    expect(tester.binding.transientCallbackCount, 0);

    navigator.currentState!.pop();
    await tester.pump();
    await tester.pump();
    expect(clock.running, isTrue);
    navigator.currentState!.pop();
    await tester.pumpAndSettle();
    expect(find.byType(AuroraBackdrop, skipOffstage: false), findsNothing);
    expect(clock.running, isFalse);
    expect(tester.binding.transientCallbackCount, 0);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'background freezes phase and resume excludes elapsed wall time',
    (tester) async {
      late AuroraClock clock;
      await tester.pumpWidget(
        _app(capture: (value) => clock = value, child: _backdrop),
      );
      await tester.pump(const Duration(milliseconds: 50));
      final phase = clock.seconds;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.scheduleForcedFrame();
      await tester.pump();
      expect(clock.running, isFalse);
      expect(clock.seconds, phase);
      expect(tester.binding.transientCallbackCount, 0);
      await tester.pump(const Duration(minutes: 1));
      expect(clock.seconds, phase);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(clock.running, isTrue);
      expect(clock.seconds, phase);
      await tester.pump(const Duration(milliseconds: 50));
      expect(clock.seconds, closeTo(phase + 0.05, 0.000001));
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('reduced motion parks once and removes repaint subscriptions', (
    tester,
  ) async {
    late AuroraClock clock;
    Widget app(bool reduced) => _app(
      capture: (value) => clock = value,
      reducedMotion: reduced,
      child: _backdrop,
    );
    await tester.pumpWidget(app(false));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pumpWidget(app(true));
    expect(clock.running, isFalse);
    expect(clock.turns, closeTo(0.3, 0.000001));
    expect(tester.binding.transientCallbackCount, 0);
    final paint = tester.widget<CustomPaint>(
      find.descendant(
        of: find.byType(AuroraBackdrop),
        matching: find.byType(CustomPaint),
      ),
    );
    expect(paint.willChange, isFalse);
    var notifications = 0;
    void observer() => notifications++;
    clock.addListener(observer);
    clock.park();
    clock.park();
    expect(notifications, 0);
    expect(clock.running, isFalse);
    clock.removeListener(observer);
    await tester.pumpWidget(app(false));
    expect(clock.running, isTrue);
    expect(clock.turns, closeTo(0.3, 0.000001));
    await tester.pump(const Duration(milliseconds: 50));
    expect(clock.seconds, closeTo(28 * 0.3 + 0.05, 0.000001));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'a local reduced-motion consumer does not keep the engine alive',
    (tester) async {
      late AuroraClock clock;
      await tester.pumpWidget(
        _app(
          capture: (value) => clock = value,
          child: const MediaQuery(
            data: MediaQueryData(disableAnimations: true, size: Size(400, 300)),
            child: _backdrop,
          ),
        ),
      );
      expect(clock.running, isFalse);
      expect(tester.binding.transientCallbackCount, 0);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('hiding before debounce avoids raster work and idle frames', (
    tester,
  ) async {
    late AuroraClock clock;
    Widget app(bool visible) => _app(
      capture: (value) => clock = value,
      child: _visibility(visible: visible),
    );
    await tester.pumpWidget(app(true));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pumpWidget(app(false));
    var pictures = 0;
    final previous = ui.Picture.onCreate;
    ui.Picture.onCreate = (picture) {
      previous?.call(picture);
      pictures++;
    };
    addTearDown(() => ui.Picture.onCreate = previous);
    await tester.pump(const Duration(seconds: 1));
    expect(pictures, 0);
    expect(clock.running, isFalse);
    expect(tester.binding.hasScheduledFrame, isFalse);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'hidden backdrops retire textures and raster again when visible',
    (tester) async {
      late AuroraClock clock;
      Widget app(bool visible) => _app(
        capture: (value) => clock = value,
        child: _visibility(visible: visible),
      );
      var created = Completer<ui.Image>();
      final previous = ui.Image.onCreate;
      ui.Image.onCreate = (image) {
        previous?.call(image);
        if (!created.isCompleted) created.complete(image);
      };
      addTearDown(() => ui.Image.onCreate = previous);

      Future<ui.Image> raster() async {
        await tester.pump(AuroraBackdrop.rasterDebounce);
        final image = await tester.runAsync(
          () => created.future.timeout(const Duration(seconds: 5)),
        );
        await tester.pump();
        return image!;
      }

      await tester.pumpWidget(app(true));
      final first = await raster();
      expect(first.debugDisposed, isFalse);
      await tester.pumpWidget(app(false));
      expect(first.debugDisposed, isTrue);
      expect(clock.running, isFalse);
      created = Completer<ui.Image>();
      await tester.pumpWidget(app(true));
      final second = await raster();
      expect(identical(first, second), isFalse);
      expect(second.debugDisposed, isFalse);
      await tester.pumpWidget(const SizedBox());
      expect(second.debugDisposed, isTrue);
      expect(tester.binding.transientCallbackCount, 0);
      expect(tester.takeException(), isNull);
    },
  );

  for (final remove in [false, true]) {
    testWidgets('a raster result is disposed when its backdrop is '
        '${remove ? 'unmounted' : 'hidden but retained'}', (tester) async {
      Widget app(bool visible) => _app(
        capture: (_) {},
        child: _visibility(visible: visible),
      );
      final created = Completer<ui.Image>();
      final previous = ui.Image.onCreate;
      ui.Image.onCreate = (image) {
        previous?.call(image);
        if (!created.isCompleted) created.complete(image);
      };
      addTearDown(() => ui.Image.onCreate = previous);
      await tester.pumpWidget(app(true));
      await tester.pump(AuroraBackdrop.rasterDebounce);
      await tester.pumpWidget(remove ? const SizedBox() : app(false));
      final image = await tester.runAsync(
        () => created.future.timeout(const Duration(seconds: 5)),
      );
      await tester.pump();
      expect(image!.debugDisposed, isTrue);
      expect(tester.binding.transientCallbackCount, 0);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }
}
