import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:talk2u/l10n/generated/app_localizations.dart';
import 'package:talk2u/src/pages/chat_page.dart';
import 'package:talk2u/src/services/offline_speech_service.dart';
import 'package:talk2u/src/services/offline_llm_service.dart';
import 'package:talk2u/src/services/sherpa_speech_service.dart';
import 'package:talk2u/src/settings/ui_preferences.dart';
import 'package:talk2u/src/state/chat_state.dart';
import 'package:talk2u/src/widgets/message_bubble.dart';

class _Chat extends ChatState {
  @override
  Future<void> initialize() async {}
}

class _Preferences extends ChangeNotifier implements UiPreferences {
  @override
  String get defaultAvatar => '';
  @override
  bool get autoReadReplies => false;
  @override
  bool get voiceInterruptions => true;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  for (final listen in [false, true]) {
    testWidgets('camera consent and capture teardown (listen $listen)', (
      tester,
    ) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      final messenger = tester.binding.defaultBinaryMessenger;
      final channels = <MethodChannel>[];
      void mock(
        MethodChannel channel,
        Future<dynamic> Function(MethodCall) handler,
      ) {
        channels.add(channel);
        messenger.setMockMethodCallHandler(channel, handler);
      }

      final calls = <String>[];
      var grantMic = false;
      final startReply = Completer<Map<String, Object>>();
      var sequence = 0;
      var startSequence = 0;
      final appLookup = Completer<Map<String, Object>>();
      mock(const MethodChannel('talk2u/app_lookup'), (call) {
        expect(call.method, 'findLauncherApps');
        return appLookup.future;
      });
      mock(SystemChannels.platform_views, (call) async {
        if (call.method == 'create') {
          mock(
            MethodChannel('talk2u/live2d_${call.arguments['id']}'),
            (c) async =>
                c.method == 'getStatus' ? jsonEncode({'type': 'ready'}) : null,
          );
        }
        return null;
      });
      mock(
        const MethodChannel('talk2u/camera_observation/events'),
        (_) async => null,
      );
      mock(const MethodChannel('talk2u/camera_observation'), (call) async {
        calls.add(call.method);
        if (call.method == 'start') {
          startSequence = ++sequence;
          return startReply.future;
        }
        return {'status': 'stopped', 'sequence': ++sequence};
      });
      mock(const MethodChannel('talk2u/full_duplex_audio'), (call) async {
        calls.add('audio-${call.method}');
        return null;
      });
      mock(const MethodChannel('com.llfbandit.record/messages'), (call) async {
        final id = call.arguments['recorderId'];
        if (call.method == 'create') {
          mock(
            MethodChannel('com.llfbandit.record/events/$id'),
            (_) async => null,
          );
          mock(
            MethodChannel('com.llfbandit.record/eventsRecord/$id'),
            (_) async => null,
          );
        }
        if (call.method == 'hasPermission') {
          calls.add('permission');
          return grantMic;
        }
        if (call.method == 'startStream' || call.method == 'stop') {
          calls.add('mic-${call.method}');
        }
        return null;
      });
      final local = OfflineLlmService.instance;
      final sherpa = SherpaSpeechService.instance;
      final wasInitialized = local.initialized,
          hadModel = local.modelReady,
          hadAsr = sherpa.asrReady;
      local.initialized = local.modelReady = sherpa.asrReady = true;
      final chat = _Chat(), prefs = _Preferences();
      try {
        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<ChatState>.value(value: chat),
              ChangeNotifierProvider<UiPreferences>.value(value: prefs),
            ],
            child: const MaterialApp(
              locale: Locale('en'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: ChatPage(),
            ),
          ),
        );
        await tester.pump();
        await tester.tap(find.byTooltip('Start observation session'));
        await tester.pumpAndSettle();
        expect(find.text('Observe and listen'), findsOneWidget);
        expect(calls, isEmpty);
        await tester.tap(
          find.text(listen ? 'Observe and listen' : 'Observe only'),
        );
        await tester.pumpAndSettle();
        String screen() => tester
            .widgetList<Text>(find.byType(Text))
            .map((text) => text.data)
            .join(' | ');
        if (listen) {
          expect(calls, contains('permission'));
          expect(calls, isNot(contains('start')));
          expect(calls, isNot(contains('mic-startStream')));
          expect(find.byTooltip('Start observation session'), findsOneWidget);
          calls.clear();
          grantMic = true;
          await tester.tap(find.byTooltip('Start observation session'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Observe and listen'));
          await tester.pumpAndSettle();
        }
        expect(calls, [if (listen) 'permission', 'start'], reason: screen());
        if (!listen) {
          await tester.tap(find.byTooltip('Stop observation session').first);
          await tester.pumpAndSettle();
        }
        startReply.complete({
          'status': 'observing',
          'faceCount': 1,
          'sequence': startSequence,
        });
        await tester.pumpAndSettle();
        if (listen) {
          expect(calls, contains('mic-startStream'));
          expect(OfflineSpeechService.instance.listening, isTrue);
          expect(find.textContaining('Microphone enabled'), findsNothing);
          await tester.tap(find.byIcon(Icons.more_vert_rounded));
          await tester.pumpAndSettle();
          final status = find.textContaining('Microphone enabled');
          expect(status, findsOneWidget);
          await tester.ensureVisible(find.text('Installed apps'));
          await tester.tap(find.text('Installed apps'));
          await tester.pump(const Duration(milliseconds: 500));
          expect(find.text('Checking installed apps'), findsOneWidget);
          appLookup.complete({
            'apps': [
              {'name': 'WeChat', 'version': '8.0'},
            ],
            'matched': 1,
          });
          await tester.pumpAndSettle();
          expect(
            tester.widget<MessageBubble>(find.byType(MessageBubble)).content,
            contains('WeChat'),
          );
          expect(chat.messages, isEmpty);
          expect(OfflineSpeechService.instance.listening, isTrue);
          await tester.tap(
            find.byTooltip('Turn off microphone and keep observing'),
          );
          await tester.pumpAndSettle();
          expect(find.byType(MessageBubble), findsNothing);
          expect(
            calls,
            contains('mic-stop'),
            reason: '${screen()} capture=${sherpa.listening}',
          );
          expect(find.byTooltip('Stop observation session'), findsWidgets);
          expect(find.textContaining('Microphone enabled'), findsNothing);
          await tester.tap(find.byTooltip('Stop observation session').first);
          await tester.pumpAndSettle();
        } else {
          expect(calls, ['start', 'stop']);
        }
        expect(OfflineSpeechService.instance.listening, isFalse);
        expect(find.byTooltip('Start observation session'), findsOneWidget);
      } finally {
        await tester.pumpWidget(const SizedBox());
        await tester.pump();
        for (final channel in channels) {
          messenger.setMockMethodCallHandler(channel, null);
        }
        chat.dispose();
        prefs.dispose();
        local.initialized = wasInitialized;
        local.modelReady = hadModel;
        sherpa.asrReady = hadAsr;
        debugDefaultTargetPlatformOverride = null;
      }
    });
  }
}
