import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:talk2u/l10n/generated/app_localizations.dart';
import 'package:talk2u/src/rust/api/data_models.dart';
import 'package:talk2u/src/state/chat_state.dart';
import 'package:talk2u/src/widgets/chat_message_area.dart';
import 'package:talk2u/src/widgets/chat_transcript_widgets.dart';
import 'package:talk2u/src/widgets/message_bubble.dart';

Widget _app(Widget child) => MaterialApp(
  locale: const Locale('zh'),
  localizationsDelegates: const [
    AppLocalizations.delegate,
    GlobalMaterialLocalizations.delegate,
    GlobalWidgetsLocalizations.delegate,
    GlobalCupertinoLocalizations.delegate,
  ],
  supportedLocales: AppLocalizations.supportedLocales,
  home: Scaffold(body: child),
);

void main() {
  testWidgets(
    'opening a long transcript shows the latest rows in chronological order',
    (tester) async {
      final controller = ScrollController();
      final state = ChatState(
        readConversation: (id) async => Conversation(
          id: id,
          title: 'history',
          model: 'test',
          createdAt: 0,
          updatedAt: 0,
          dialogueStyle: DialogueStyle.mixed,
          turnCount: 200,
          memorySummaries: const [],
          messages: List.generate(
            400,
            (i) => Message(
              id: 'm$i',
              role: MessageRole.assistant,
              content: 'reply $i',
              model: 'test',
              timestamp: i,
              messageType: MessageType.say,
            ),
          ),
        ),
      );
      try {
        await state.loadConversation('long');
        MessageBubble.resetMarkdownBuildCount();
        await tester.pumpWidget(
          _app(
            ChatMessageArea(
              chatState: state,
              scrollController: controller,
              onChooseCharacter: () {},
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 600));
        Finder row(String id) => find.byWidgetPredicate(
          (w) => w is MessageBubble && w.messageId == id,
        );
        expect(
          tester.getCenter(row('m398')).dy,
          lessThan(tester.getCenter(row('m399')).dy),
        );
        expect(row('m0'), findsNothing);
        expect(MessageBubble.markdownBuildCount, lessThan(50));
        final historyEntrances = find.byWidgetPredicate(
          (widget) => widget is AnimatedMessageItem && widget.animateOnMount,
        );
        expect(historyEntrances, findsNothing);
        controller.jumpTo(4000);
        await tester.pump();
        expect(row('m399'), findsNothing);
        expect(historyEntrances, findsNothing);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        controller.dispose();
        state.dispose();
      }
    },
  );

  testWidgets('unsaved recovery text can be copied without invalid mutations', (
    tester,
  ) async {
    final controller = ScrollController();
    final state = ChatState(readConversation: (_) async => null);
    final events = StreamController<ChatStreamEvent>();
    try {
      state.startStreaming();
      state.listenToChatStreamForTest(events.stream, 'recovery');
      events.add(const ChatStreamEvent.contentDelta('received text'));
      events.add(const ChatStreamEvent.done());
      unawaited(events.close());
      await tester.pump();
      await tester.pumpWidget(
        _app(
          ChatMessageArea(
            chatState: state,
            scrollController: controller,
            onChooseCharacter: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      final bubble = tester.widget<MessageBubble>(find.byType(MessageBubble));
      expect(bubble.content, 'received text');
      expect(bubble.onDelete, isNull);
      expect(bubble.onRegenerate, isNull);
      expect(
        find.widgetWithIcon(ActionChip, Icons.copy_rounded),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      controller.dispose();
      state.dispose();
    }
  });

  testWidgets('completed messages render as bubbles', (tester) async {
    final controller = ScrollController();
    final state = ChatState(
      readConversation: (id) async => Conversation(
        id: id,
        title: 'test',
        model: 'test',
        createdAt: 0,
        updatedAt: 0,
        dialogueStyle: DialogueStyle.mixed,
        turnCount: 1,
        memorySummaries: const [],
        messages: const [
          Message(
            id: 'm1',
            role: MessageRole.assistant,
            content: 'hello',
            model: 'test',
            timestamp: 0,
            messageType: MessageType.say,
          ),
        ],
      ),
    );
    try {
      await state.loadConversation('c1');
      await tester.pumpWidget(
        _app(
          ChatMessageArea(
            chatState: state,
            scrollController: controller,
            onChooseCharacter: () {},
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.byType(MessageBubble), findsOneWidget);
    } finally {
      controller.dispose();
      state.dispose();
    }
  });
}
