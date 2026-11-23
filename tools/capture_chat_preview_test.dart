// Run explicitly with: flutter test tools/capture_chat_preview_test.dart
// These are real Flutter component renders with sample text, not device captures.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:talk2u/l10n/generated/app_localizations.dart';
import 'package:talk2u/src/settings/ui_preferences.dart';
import 'package:talk2u/src/theme/app_theme.dart';
import 'package:talk2u/src/widgets/chat_empty_state.dart';
import 'package:talk2u/src/widgets/chat_input.dart';
import 'package:talk2u/src/widgets/message_bubble.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await (FontLoader(
      'MaterialIcons',
    )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
    await (FontLoader(
      'Google Sans',
    )..addFont(rootBundle.load('assets/fonts/GoogleSans-Variable.ttf'))).load();
    await (FontLoader('HarmonyOS Sans SC')
          ..addFont(
            rootBundle.load('assets/fonts/HarmonyOS_SansSC_Regular.ttf'),
          )
          ..addFont(
            rootBundle.load('assets/fonts/HarmonyOS_SansSC_Medium.ttf'),
          ))
        .load();
  });

  for (final brightness in Brightness.values) {
    testWidgets('capture ${brightness.name} chat components', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final key = GlobalKey();
      final theme = AppTheme.build(brightness, AppColorTheme.teal);
      final timestamp = DateTime(2026, 1, 1, 20, 26).millisecondsSinceEpoch;

      Future<void> capture({required bool empty}) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            locale: const Locale('zh'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(390, 844),
                disableAnimations: true,
              ),
              child: RepaintBoundary(
                key: key,
                child: Scaffold(
                  backgroundColor: theme.colorScheme.surface,
                  appBar: AppBar(
                    leading: IconButton(
                      onPressed: () {},
                      icon: const Icon(Icons.menu_rounded),
                    ),
                    title: const Text('Talk2U'),
                    actions: [
                      IconButton(
                        onPressed: () {},
                        icon: const Icon(Icons.tune_rounded),
                      ),
                    ],
                  ),
                  body: Column(
                    children: [
                      Expanded(
                        child: empty
                            ? ChatEmptyState(onChooseCharacter: () {})
                            : ListView(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 24,
                                ),
                                children: [
                                  MessageBubble(
                                    content: '今天有点累，陪我聊一会儿吧。',
                                    isUser: true,
                                    model: 'preview',
                                    timestamp: timestamp,
                                  ),
                                  const SizedBox(height: 16),
                                  MessageBubble(
                                    content:
                                        '当然，我在这里。\n\n先让自己慢下来，喝口水，放松一下肩膀。今天有没有一个瞬间，让你觉得特别辛苦？\n\n**不用急着回答，我们慢慢聊。**',
                                    isUser: false,
                                    model: 'preview',
                                    timestamp: timestamp,
                                    messageId: 'preview-reply',
                                    onRegenerate: () {},
                                  ),
                                ],
                              ),
                      ),
                      ChatInput(isStreaming: false, onSend: (_) {}),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final boundary =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        await tester.runAsync(() async {
          final image = await boundary.toImage(pixelRatio: 2);
          try {
            final bytes = await image.toByteData(
              format: ui.ImageByteFormat.png,
            );
            final directory = Directory('docs/previews');
            await directory.create(recursive: true);
            final suffix = empty ? 'empty' : 'conversation';
            await File(
              '${directory.path}/chat-${brightness.name}-$suffix.png',
            ).writeAsBytes(bytes!.buffer.asUint8List());
          } finally {
            image.dispose();
          }
        });
      }

      await capture(empty: false);
      await capture(empty: true);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
