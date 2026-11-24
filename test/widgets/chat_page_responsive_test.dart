import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:talk2u/l10n/generated/app_localizations.dart';
import 'package:talk2u/src/pages/chat_page.dart';
import 'package:talk2u/src/state/chat_state.dart';
import 'package:talk2u/src/widgets/live2d_avatar.dart';
import 'package:talk2u/src/widgets/message_bubble.dart';

class _OpeningChat extends ChatState {
  final questions = <String>[];

  @override
  Future<void> initialize() async {}

  @override
  Future<bool> askCompanionQuestion(String text) async {
    questions.add(text);
    return true;
  }
}

void main() {
  testWidgets('streaming updates the visible reply independently of the avatar', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    final state = _OpeningChat();
    try {
      await tester.pumpWidget(ChangeNotifierProvider<ChatState>.value(
        value: state,
        child: const MaterialApp(locale: Locale('en'), localizationsDelegates: AppLocalizations.localizationsDelegates, supportedLocales: AppLocalizations.supportedLocales, home: ChatPage()),
      ));
      await tester.pump();
      await tester.tap(find.byIcon(Icons.forum_outlined));
      await tester.pumpAndSettle();
      state.startStreaming();
      state.appendStreamingContent('first');
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump();
      final avatar = tester.widget(find.byType(Live2dAvatar));
      state.appendStreamingContent(' second');
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump();
      expect(tester.widget<MessageBubble>(find.byType(MessageBubble)).content, 'first second');
      expect(tester.widget(find.byType(Live2dAvatar)), same(avatar));
      state.endStreaming();
      await tester.pump();
      expect(find.byType(MessageBubble), findsNothing);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      state.dispose();
      debugDefaultTargetPlatformOverride = null;
    }
  });

  for (final typing in [false, true]) {
    testWidgets('first greeting respects an active composer (typing=$typing)', (
      tester,
    ) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      final state = _OpeningChat();
      try {
        await tester.pumpWidget(
          ChangeNotifierProvider<ChatState>.value(
            value: state,
            child: const MaterialApp(
              locale: Locale('en'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: ChatPage(),
            ),
          ),
        );
        await tester.pump();
        if (typing) {
          await tester.enterText(find.byType(TextField), 'My first message');
        }
        await tester.pump(const Duration(seconds: 9));
        await tester.pump();
        expect(state.questions, hasLength(typing ? 0 : 1));
        if (!typing) expect(find.text(state.questions.single), findsOneWidget);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        state.dispose();
        debugDefaultTargetPlatformOverride = null;
      }
    });
  }
  final devices = <String, ({Size size, double keyboard})>{
    'HUAWEI Mate 10 Pro': (size: const Size(360, 720), keyboard: 300),
    'OnePlus 15': (size: const Size(424, 924), keyboard: 360),
    'OnePlus 15T': (size: const Size(405, 880), keyboard: 340),
  };

  for (final entry in devices.entries) {
    testWidgets('${entry.key} keeps chat responsive with the keyboard open', (
      tester,
    ) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      await tester.binding.setSurfaceSize(entry.value.size);
      final state = ChatState();
      try {
        await tester.pumpWidget(
          ChangeNotifierProvider.value(
            value: state,
            child: MaterialApp(
              locale: const Locale('zh'),
              localizationsDelegates: const [
                AppLocalizations.delegate,
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              supportedLocales: AppLocalizations.supportedLocales,
              home: MediaQuery(
                data: MediaQueryData(
                  size: entry.value.size,
                  devicePixelRatio: 1,
                  viewInsets: EdgeInsets.only(bottom: entry.value.keyboard),
                  textScaler: const TextScaler.linear(1.1),
                ),
                child: const ChatPage(),
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.tap(find.byTooltip('查看对话'));
        await tester.pump();
        await tester.enterText(
          find.byType(TextField),
          '第一行\n第二行\n第三行\n第四行\n第五行',
        );
        await tester.pump();

        expect(tester.takeException(), isNull);
        expect(find.text('开始新的对话'), findsOneWidget);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        state.dispose();
        debugDefaultTargetPlatformOverride = null;
        await tester.binding.setSurfaceSize(null);
      }
    });
  }
}
