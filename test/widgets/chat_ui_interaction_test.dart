import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:talk2u/l10n/generated/app_localizations.dart';
import 'package:talk2u/src/widgets/chat_input.dart';
import 'package:talk2u/src/widgets/fluid_switcher.dart';
import 'package:talk2u/src/widgets/message_bubble.dart';

Widget _app(Widget child, {bool reduced = false, double scale = 1}) =>
    MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('en'),
      home: MediaQuery(
        data: MediaQueryData(
          disableAnimations: reduced,
          textScaler: TextScaler.linear(scale),
        ),
        child: Scaffold(body: Center(child: child)),
      ),
    );

void main() {
  testWidgets('reduced motion ends an in-flight swap without replay', (
    tester,
  ) async {
    Widget app(int key, {bool reduced = false}) => _app(
      FluidSwitcher(child: Text('item $key', key: ValueKey(key))),
      reduced: reduced,
    );
    await tester.pumpWidget(app(1));
    await tester.pumpWidget(app(2));
    await tester.pump(const Duration(milliseconds: 60));
    expect(find.text('item 1'), findsOneWidget);
    await tester.pumpWidget(app(2, reduced: true));
    expect(find.text('item 1'), findsNothing);
    await tester.pumpWidget(app(2));
    expect(find.text('item 1'), findsNothing);
    expect(
      find.descendant(
        of: find.byType(FluidSwitcher),
        matching: find.byType(Opacity),
      ),
      findsNothing,
    );
    await tester.pumpAndSettle();
  });

  testWidgets('small switchers travel relative to their own size', (
    tester,
  ) async {
    Widget app(int key) => _app(
      FluidSwitcher(child: SizedBox(key: ValueKey(key), width: 40, height: 40)),
    );
    await tester.pumpWidget(app(1));
    await tester.pumpWidget(app(2));
    final translations = tester.widgetList<FractionalTranslation>(
      find.descendant(
        of: find.byType(FluidSwitcher),
        matching: find.byType(FractionalTranslation),
      ),
    );
    expect(translations.length, 2);
    expect(translations.last.translation.dy, closeTo(-0.04, 0.001));
    await tester.pumpAndSettle();
  });

  testWidgets('unkeyed replacements do not mount outgoing content', (
    tester,
  ) async {
    await tester.pumpWidget(_app(const FluidSwitcher(child: Text('old'))));
    await tester.pumpWidget(_app(const FluidSwitcher(child: Icon(Icons.add))));
    expect(find.text('old'), findsNothing);
    expect(
      find.descendant(
        of: find.byType(FluidSwitcher),
        matching: find.byType(Opacity),
      ),
      findsNothing,
    );
  });

  testWidgets('outgoing content is hidden from accessibility during swaps', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      _app(const FluidSwitcher(child: Text('old', key: ValueKey(1)))),
    );
    await tester.pumpWidget(
      _app(const FluidSwitcher(child: Text('new', key: ValueKey(2)))),
    );
    await tester.pump(const Duration(milliseconds: 80));
    expect(find.text('old'), findsOneWidget);
    expect(find.bySemanticsLabel('old'), findsNothing);
    expect(find.bySemanticsLabel('new'), findsOneWidget);
    await tester.pumpAndSettle();
    semantics.dispose();
  });

  testWidgets(
    'composer sends once, keeps focus, and stops without losing draft',
    (tester) async {
      final sent = <String>[];
      var stops = 0;
      Widget app(bool streaming) => _app(
        ChatInput(
          isStreaming: streaming,
          onSend: sent.add,
          onStop: () => stops++,
        ),
      );
      await tester.pumpWidget(app(false));
      final send = find.widgetWithIcon(IconButton, Icons.arrow_upward_rounded);
      expect(tester.widget<IconButton>(send).onPressed, isNull);
      expect(tester.getSize(send).shortestSide, greaterThanOrEqualTo(48));
      await tester.enterText(find.byType(TextField), '  Hello  ');
      await tester.pump();
      await tester.tap(send);
      await tester.pump();
      expect(sent, ['Hello']);
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        isEmpty,
      );
      expect(
        tester.widget<TextField>(find.byType(TextField)).focusNode!.hasFocus,
        isTrue,
      );
      await tester.enterText(find.byType(TextField), 'next draft');
      await tester.pumpWidget(app(true));
      await tester.tap(find.widgetWithIcon(IconButton, Icons.stop_rounded));
      expect(stops, 1);
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'next draft',
      );
    },
  );

  testWidgets('streaming bubble is static under reduced motion', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        const MessageBubble(
          content: 'A reply',
          isUser: false,
          model: 'test',
          timestamp: 0,
          isStreaming: true,
        ),
        reduced: true,
      ),
    );
    expect(find.byType(CircularProgressIndicator), findsNothing);
    await tester.pumpAndSettle();
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets(
    'long pressing the text keeps both selection and message actions',
    (tester) async {
      var regenerated = false;
      await tester.pumpWidget(
        _app(
          MessageBubble(
            content: 'A selectable answer',
            isUser: false,
            model: 'test',
            timestamp: 0,
            onRegenerate: () => regenerated = true,
          ),
        ),
      );
      await tester.longPress(find.byType(EditableText));
      await tester.pumpAndSettle();
      final toolbar = find.byType(AdaptiveTextSelectionToolbar);
      expect(toolbar, findsOneWidget);
      expect(
        tester
            .widget<EditableText>(find.byType(EditableText))
            .controller
            .selection
            .isCollapsed,
        isFalse,
      );
      final context = tester.element(find.byType(MessageBubble));
      final action = find.descendant(
        of: toolbar,
        matching: find.text(AppLocalizations.of(context).regenerate),
      );
      await tester.tap(action);
      await tester.pumpAndSettle();
      expect(regenerated, isTrue);
    },
  );

  testWidgets('a secondary click opens the actions for that message', (
    tester,
  ) async {
    var regenerated = false;
    await tester.pumpWidget(
      _app(
        MessageBubble(
          content: 'An answer',
          isUser: false,
          model: 'test',
          timestamp: 0,
          messageId: 'reply',
          onRegenerate: () => regenerated = true,
        ),
      ),
    );
    final timestamp = find.textContaining(RegExp(r'^\d\d:\d\d$'));
    final position = tester.getCenter(timestamp);
    await tester.tapAt(
      position,
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await tester.pumpAndSettle();
    final action = find.widgetWithIcon(MenuItemButton, Icons.refresh_rounded);
    expect(action, findsOneWidget);
    await tester.tap(action);
    await tester.pumpAndSettle();
    expect(regenerated, isTrue);
    expect(action, findsNothing);
  });

  testWidgets(
    'message actions and editor fit a narrow screen with large text',
    (tester) async {
      tester.view.physicalSize = const Size(320, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        _app(
          SingleChildScrollView(
            child: MessageBubble(
              content: 'Hello',
              isUser: true,
              model: 'test',
              timestamp: 0,
              messageId: 'message',
              onEdit: (_) {},
              onDelete: () {},
              onRollback: () {},
            ),
          ),
          scale: 2,
        ),
      );
      expect(tester.takeException(), isNull);
      for (final element in find.byType(ActionChip).evaluate()) {
        expect(
          tester.getSize(find.byWidget(element.widget)).height,
          greaterThanOrEqualTo(48),
        );
      }
      await tester.tap(find.widgetWithText(ActionChip, 'Edit'));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
