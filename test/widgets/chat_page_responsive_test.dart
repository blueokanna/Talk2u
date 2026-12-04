import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:talk2u/l10n/generated/app_localizations.dart';
import 'package:talk2u/src/pages/chat_page.dart';
import 'package:talk2u/src/rust/api/data_models.dart';
import 'package:talk2u/src/state/chat_state.dart';
import 'package:talk2u/src/widgets/live2d_avatar.dart';
import 'package:talk2u/src/widgets/chat_input.dart';
import 'package:talk2u/src/widgets/chat_message_area.dart';
import 'package:talk2u/src/widgets/message_bubble.dart';

class _OpeningChat extends ChatState {
  final questions = <String>[];
  final sent = <String>[];

  @override
  Future<void> sendMessage(String content, {bool spoken = false}) async =>
      sent.add(content);

  @override
  Future<void> initialize() async {}

  @override
  Future<bool> askCompanionQuestion(String text) async {
    questions.add(text);
    return true;
  }
}

class _ExportChat extends _OpeningChat {
  String conversation = 'original';
  @override
  String get currentConversationId => conversation;

  static const _savedMessages = [
    Message(
      id: 'system',
      role: MessageRole.system,
      content: 'private system prompt',
      model: '',
      timestamp: 0,
      messageType: MessageType.say,
    ),
    Message(
      id: 'user',
      role: MessageRole.user,
      content: '你好',
      model: '',
      timestamp: 0,
      messageType: MessageType.say,
    ),
  ];

  @override
  final messages = const [
    ..._savedMessages,
    Message(
      id: 'local-stream-1',
      role: MessageRole.assistant,
      content: 'unsaved partial reply',
      model: '',
      timestamp: 0,
      messageType: MessageType.say,
    ),
  ];

  @override
  Future<List<Message>?> readSavedMessages(String conversationId) async =>
      _savedMessages;

  void switchConversation() {
    conversation = 'next';
    notifyListeners();
  }
}

class _ExportPicker extends FilePickerPlatform {
  final exports = <String>[];
  bool cancel = false;
  bool fail = false;

  @override
  Future<Uri?> saveFile({
    required String fileName,
    required Uint8List bytes,
    required String mimeType,
    String? dialogTitle,
    String? initialDirectory,
    Function(FilePickerStatus)? onFileSaving,
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async {
    expect(fileName, endsWith('.txt'));
    expect(mimeType, 'text/plain');
    if (cancel) return null;
    if (fail) throw StateError('Storage unavailable');
    exports.add(utf8.decode(bytes));
    return Uri.file(fileName);
  }
}

void main() {
  testWidgets(
    'conversation export requires approval of the same conversation',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      final chat = _ExportChat();
      final original = FilePickerPlatform.instance;
      final picker = FilePickerPlatform.instance = _ExportPicker();
      try {
        await tester.pumpWidget(
          ChangeNotifierProvider<ChatState>.value(
            value: chat,
            child: const MaterialApp(
              locale: Locale('en'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: ChatPage(),
            ),
          ),
        );
        Future<void> requestExport() async {
          await tester.enterText(
            find.byType(TextField),
            'Export this conversation',
          );
          await tester.pump();
          await tester.tap(find.byTooltip('Send'));
          await tester.pumpAndSettle();
          expect(find.byType(AlertDialog), findsOneWidget);
        }

        await requestExport();
        expect(picker.exports, isEmpty);
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(picker.exports, isEmpty);

        picker.cancel = true;
        await requestExport();
        await tester.tap(find.text('Choose location'));
        await tester.pumpAndSettle();
        expect(picker.exports, isEmpty);
        expect(find.text('Conversation exported.'), findsNothing);
        picker.cancel = false;

        picker.fail = true;
        await requestExport();
        await tester.tap(find.text('Choose location'));
        await tester.pumpAndSettle();
        expect(find.text("Couldn't save the conversation."), findsOneWidget);
        expect(picker.exports, isEmpty);
        picker.fail = false;

        await requestExport();
        chat.switchConversation();
        await tester.pump();
        await tester.tap(find.text('Choose location'));
        await tester.pumpAndSettle();
        expect(picker.exports, isEmpty);

        await requestExport();
        await tester.tap(find.text('Choose location'));
        await tester.pumpAndSettle();
        expect(picker.exports.single, contains('你好'));
        expect(picker.exports.single, isNot(contains('private system prompt')));
        expect(picker.exports.single, isNot(contains('unsaved partial reply')));
        expect(chat.sent, isEmpty);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        chat.dispose();
        FilePickerPlatform.instance = original;
        debugDefaultTargetPlatformOverride = null;
      }
    },
  );

  testWidgets(
    'streaming updates the visible reply independently of the avatar',
    (tester) async {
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
        expect(
          tester.widget<MessageBubble>(find.byType(MessageBubble)).content,
          'first second',
        );
        expect(tester.widget(find.byType(Live2dAvatar)), same(avatar));
        state.endStreaming();
        await tester.pump();
        expect(find.byType(MessageBubble), findsNothing);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        state.dispose();
        debugDefaultTargetPlatformOverride = null;
      }
    },
  );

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
    'PLK110 at 560 dpi': (size: const Size(363.43, 792), keyboard: 298),
    'tall portrait keyboard': (size: const Size(360, 720), keyboard: 350),
    'short landscape window': (size: const Size(720, 360), keyboard: 152),
  };

  for (final entry in devices.entries) {
    testWidgets('${entry.key} keeps chat responsive with the keyboard open', (
      tester,
    ) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      await tester.binding.setSurfaceSize(entry.value.size);
      final state = _OpeningChat();
      final keyboard = ValueNotifier(0.0);
      try {
        await tester.pumpWidget(
          ChangeNotifierProvider<ChatState>.value(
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
              home: ValueListenableBuilder<double>(
                valueListenable: keyboard,
                builder: (_, inset, child) => MediaQuery(
                  data: MediaQueryData(
                    size: entry.value.size,
                    devicePixelRatio: 1,
                    viewInsets: EdgeInsets.only(bottom: inset),
                    textScaler: const TextScaler.linear(1.1),
                  ),
                  child: child!,
                ),
                child: const ChatPage(),
              ),
            ),
          ),
        );
        await tester.pump();
        final avatar = find.byType(Live2dAvatar);
        expect(tester.widget<Live2dAvatar>(avatar).highRefreshRate, isFalse);
        Rect paintedAvatar() {
          final box = tester.renderObject<RenderBox>(avatar);
          return Rect.fromPoints(
            box.localToGlobal(Offset.zero),
            box.localToGlobal(box.size.bottomRight(Offset.zero)),
          );
        }

        Rect visibleAvatar() => paintedAvatar().intersect(
          tester.getRect(
            find.ancestor(of: avatar, matching: find.byType(ClipRect)).first,
          ),
        );

        final stage = paintedAvatar();
        expect(stage.width, closeTo(entry.value.size.width, .01));
        expect(
          stage.top,
          closeTo(tester.getRect(find.byType(AppBar)).bottom, .01),
        );
        expect(stage.bottom, closeTo(entry.value.size.height, .01));
        final surfaceSize = tester.getSize(avatar);
        final renderer = tester.state(avatar);
        final avatarSurface = tester.renderObject(
          find.descendant(of: avatar, matching: find.byType(ClipRect)).first,
        );
        bool hitsAvatar(Offset position) => tester
            .hitTestOnBinding(position)
            .path
            .any((entry) => identical(entry.target, avatarSurface));
        final width = entry.value.size.width;
        expect(hitsAvatar(visibleAvatar().center), isTrue);
        if (entry.value.size.height > width) {
          final toolbar = tester.getRect(find.byTooltip('查看对话'));
          expect(stage.center.dx, closeTo(width / 2, .1));
          expect(stage.width, greaterThan(width * .75));
          expect(visibleAvatar().bottom, lessThanOrEqualTo(toolbar.top));
          expect(
            toolbar.bottom,
            lessThanOrEqualTo(tester.getRect(find.byType(TextField)).top),
          );
        }
        // Reproduce the reported sequence: open the transcript first, then type.
        await tester.tap(find.byTooltip('查看对话'));
        await tester.pump();
        final history = find.byType(ChatMessageArea);
        expect(tester.getSize(history).width, closeTo(width, 1));
        final expandedHistoryHeight = tester.getSize(history).height;
        expect(
          visibleAvatar().bottom,
          lessThanOrEqualTo(tester.getRect(history).top),
        );
        expect(paintedAvatar(), stage);
        expect(
          hitsAvatar(Offset(stage.center.dx, visibleAvatar().bottom + 1)),
          isFalse,
        );
        await tester.enterText(find.byType(TextField), 'draft');
        final field = tester.widget<TextField>(find.byType(TextField));
        keyboard.value = entry.value.keyboard;
        await tester.pump();
        expect(paintedAvatar(), stage);
        final typingField = tester.widget<TextField>(find.byType(TextField));
        expect(typingField.controller, same(field.controller));
        expect(typingField.controller!.text, 'draft');
        expect(typingField.focusNode!.hasFocus, isTrue);
        expect(tester.getSize(find.byType(ChatInput)).width, width);
        expect(
          tester.getSize(find.byType(TextField)).width,
          greaterThan(width * .55),
        );
        expect(tester.getSize(history).width, closeTo(width, 1));
        expect(tester.getSize(history).height, greaterThan(30));
        if (entry.key == 'PLK110 at 560 dpi') {
          expect(
            tester.getSize(history).height,
            lessThan(expandedHistoryHeight),
          );
          expect(
            visibleAvatar().height,
            greaterThanOrEqualTo(stage.height * .36),
          );
          await tester.tap(find.byTooltip('Live2D 模型'));
          keyboard.value = 0;
          await tester.pumpAndSettle();
          await tester.tap(find.text('进入角色舞台'));
          await tester.pumpAndSettle();
          expect(find.byIcon(Icons.fullscreen_exit), findsOneWidget);
          expect(tester.widget<Live2dAvatar>(avatar).highRefreshRate, isTrue);
          await tester.tap(find.byIcon(Icons.fullscreen_exit));
          keyboard.value = entry.value.keyboard;
          await tester.pumpAndSettle();
        }
        await tester.enterText(
          find.byType(TextField),
          '第一行\n第二行\n第三行\n第四行\n第五行',
        );
        await tester.pump();

        expect(tester.getSize(avatar), surfaceSize);
        expect(tester.state(avatar), same(renderer));
        expect(typingField.controller!.text, contains('第五行'));
        final send = find.byTooltip('发送');
        expect(send.hitTestable(), findsOneWidget);
        final painted = paintedAvatar();
        expect(painted, stage);
        expect(painted.center.dx, closeTo(width / 2, .1));
        expect(
          painted.width / painted.height,
          closeTo(surfaceSize.aspectRatio, .001),
        );
        expect(painted.top, greaterThanOrEqualTo(-.01));
        expect(
          visibleAvatar().bottom,
          lessThanOrEqualTo(
            tester.getRect(find.byIcon(Icons.close).last).top + .01,
          ),
        );
        expect(
          tester.getRect(history).bottom,
          lessThanOrEqualTo(
            tester
                    .getRect(
                      find
                          .ancestor(
                            of: find.byType(ChatInput),
                            matching: find.byType(SingleChildScrollView),
                          )
                          .first,
                    )
                    .top +
                .01,
          ),
        );
        expect(
          tester.getRect(send).bottom,
          lessThanOrEqualTo(entry.value.size.height - entry.value.keyboard),
        );
        await tester.tap(find.byIcon(Icons.close).last);
        await tester.pump();
        expect(history, findsNothing);
        expect(typingField.focusNode!.hasFocus, isTrue);
        expect(tester.getSize(find.byType(ChatInput)).width, width);
        await tester.tap(find.byTooltip('查看对话'));
        await tester.pump();
        expect(history, findsOneWidget);
        expect(typingField.focusNode!.hasFocus, isTrue);
        if (entry.key == 'PLK110 at 560 dpi') {
          final message = typingField.controller!.text;
          await tester.tap(send);
          await tester.pumpAndSettle();
          expect(state.sent, [message]);
          expect(typingField.controller!.text, isEmpty);
        }
        keyboard.value = 0;
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(find.text('开始新的对话'), findsOneWidget);
        await tester.enterText(find.byType(TextField), '');
        await tester.pump();
        await tester.tap(find.byIcon(Icons.close).last);
        await tester.pump();
        expect(paintedAvatar(), stage);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        keyboard.dispose();
        state.dispose();
        debugDefaultTargetPlatformOverride = null;
        await tester.binding.setSurfaceSize(null);
      }
    });
  }
}
