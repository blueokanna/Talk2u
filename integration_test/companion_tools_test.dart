import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:talk2u/main.dart' as app;
import 'package:talk2u/l10n/generated/app_localizations.dart';
import 'package:talk2u/src/models/provider_profile.dart';
import 'package:talk2u/src/rust/api/chat_api.dart' as api;
import 'package:talk2u/src/rust/api/data_models.dart';
import 'package:talk2u/src/services/fer_plus_model.dart';
import 'package:talk2u/src/services/call_session.dart';
import 'package:talk2u/src/services/offline_speech_service.dart';
import 'package:talk2u/src/services/offline_llm_service.dart';
import 'package:talk2u/src/state/chat_state.dart';
import 'package:talk2u/src/widgets/camera_observation_banner.dart';
import 'package:talk2u/src/widgets/chat_execution_status.dart';
import 'package:talk2u/src/widgets/live2d_avatar.dart';

// Install under the isolated companioncheck application ID and stage the local
// GGUF there. The optional endpoint is an OpenAI-compatible QA model server.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('PLK110 executes companion tools from the chat input', (
    tester,
  ) async {
    await app.main();
    tester.testTextInput.register();
    addTearDown(tester.testTextInput.unregister);
    final support = await getApplicationSupportDirectory();
    expect(support.path, contains('.companioncheck/'));
    final avatar = find.byType(Live2dAvatar);
    Future<void> waitFor(
      bool Function() condition,
      String label, {
      int seconds = 95,
    }) async {
      final timer = Stopwatch()..start();
      while (!condition() && timer.elapsed.inSeconds < seconds) {
        await tester.pump(const Duration(milliseconds: 160));
      }
      expect(condition(), isTrue, reason: label);
    }

    await waitFor(() => avatar.evaluate().isNotEmpty, 'chat loaded');
    final context = tester.element(avatar);
    final strings = AppLocalizations.of(context);
    final chat = context.read<ChatState>();
    await chat.initialize();
    Future<void> send(String text) async {
      await tester.enterText(find.byType(TextField), text);
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tap(find.byTooltip(strings.send));
      await tester.pump(const Duration(milliseconds: 300));
    }

    Future<void> observe() async {
      await send('看看我的表情');
      await waitFor(
        () => find.text(strings.cameraObservationEnable).evaluate().isNotEmpty,
        'camera consent',
      );
      await tester.tap(find.text(strings.cameraObservationEnable));
    }

    final model = FerPlusModel.instance;
    await model.refresh();
    if (!model.ready) {
      await observe();
      await waitFor(
        () => find.text(strings.ferHint).evaluate().isNotEmpty,
        'missing model gate',
      );
      await model.download();
      expect(model.ready, isTrue, reason: 'FER+ download and checksum');
    }
    await observe();
    bool observing() => tester
        .widgetList<CameraObservationBanner>(
          find.byType(CameraObservationBanner),
        )
        .any((w) => w.state.isObserving);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.byTooltip(strings.companionChatOptions));
    await tester.pump(const Duration(milliseconds: 500));
    await waitFor(observing, 'FER+ running');
    debugPrint(
      'PLK110 camera + FER+ RSS ${ProcessInfo.currentRss ~/ 1048576} MiB',
    );
    await tester.tap(
      find.descendant(
        of: find.byType(CameraObservationBanner),
        matching: find.byTooltip(strings.cameraObservationStop),
      ),
    );
    await waitFor(() => !observing(), 'camera stopped');
    Navigator.of(tester.element(find.byType(CameraObservationBanner))).pop();
    await tester.pump(const Duration(milliseconds: 500));
    final id = tester
        .widget<AndroidViewSurface>(find.byType(AndroidViewSurface))
        .controller
        .viewId;
    final native = MethodChannel('talk2u/live2d_$id');
    await tester.pump(const Duration(seconds: 4));
    final diagnostics = jsonDecode(
      (await native.invokeMethod<String>('diagnostics'))!,
    );
    debugPrint(
      'PLK110 frame intervals ${diagnostics['frameIntervals']}, display ${View.of(tester.element(avatar)).display.refreshRate} Hz',
    );

    const endpoint = String.fromEnvironment('COMPANION_QA_ENDPOINT');
    if (endpoint.isNotEmpty) {
      final original = await api.getSettings();
      final remote = ProviderProfile(
        id: 'custom',
        name: 'QA',
        apiUrl: endpoint,
        chatModel: 'talk2u-local',
        protocol: 'openai',
        maxOutputTokens: 256,
      );
      await api.saveSettings(
        settings: AppSettings(
          defaultModel: remote.chatModel,
          chatModel: remote.chatModel,
          thinkingModel: '',
          enableThinkingByDefault: false,
          selectedProvider: remote.id,
          providersJson: ProviderProfile.encodeList([remote]),
        ),
      );
      addTearDown(() => api.saveSettings(settings: original));
      await chat.reloadProviderSettings();
    }
    await OfflineLlmService.instance.initialize();
    expect(OfflineLlmService.instance.modelReady, isTrue);
    final artist = find.textContaining('· 许巍');
    await tester.tap(find.byTooltip(strings.companionChatOptions));
    await tester.pump(const Duration(milliseconds: 500));
    final session = tester
        .widget<ChatExecutionStatus>(find.byType(ChatExecutionStatus))
        .session!;
    Navigator.of(tester.element(find.byType(ChatExecutionStatus))).pop();
    await tester.pump(const Duration(milliseconds: 500));
    final speech = OfflineSpeechService.instance;
    await speech.initialize();
    String? track() => artist.evaluate().isEmpty
        ? null
        : tester.widget<Text>(artist.first).data;
    for (final provider in [
      if (endpoint.isNotEmpty) 'custom',
      ProviderProfile.androidOfflineId,
    ]) {
      await chat.setSelectedProvider(provider);
      expect(chat.selectedProviderId, provider);
      for (final text in ['我想要听许巍的歌曲', '有点想念许巍了，帮我挑点他的音乐听听吧']) {
        await send(text);
        await waitFor(() => artist.evaluate().isNotEmpty, '$provider $text');
        debugPrint(
          'PLK110 $provider $text started ${tester.widget<Text>(artist.first).data}',
        );
        await send('停止播放');
        await waitFor(() => artist.evaluate().isEmpty, 'stop playback');
      }
      await session.start();
      try {
        await waitFor(() => speech.listening, '$provider call capture');
        await send('有点想念许巍了，帮我挑点他的音乐听听吧');
        await waitFor(() => track() != null, '$provider call playback');
        final first = track();
        expect(speech.listening, isFalse);
        await send('换一首');
        await waitFor(
          () => track() != null && track() != first,
          '$provider next',
        );
        final next = track();
        final title = next!.split('\n').first;
        int recordedStarts() => chat.messages
            .where((m) => m.role == MessageRole.assistant && m.content == title)
            .length;
        await waitFor(() => recordedStarts() > 0, '$provider track persisted');
        final beforeReplay = recordedStarts();
        await send('重播');
        await waitFor(
          () => track() == next && recordedStarts() > beforeReplay,
          '$provider replay started and saved',
        );
        await send('停止播放');
        await waitFor(
          () =>
              track() == null &&
              session.phase == CallPhase.listening &&
              speech.listening,
          '$provider capture restored',
        );
        debugPrint(
          'PLK110 $provider call played $first then $next, replayed and restored capture',
        );
      } finally {
        await session.stop();
      }
    }
  }, timeout: const Timeout(Duration(minutes: 12)));
}
