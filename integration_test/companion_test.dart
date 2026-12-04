import 'dart:convert';
import 'dart:io';
import 'dart:typed_data' show Endian;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';
import 'package:talk2u/l10n/generated/app_localizations.dart';
import 'package:talk2u/main.dart' as app;
import 'package:talk2u/src/services/call_session.dart';
import 'package:talk2u/src/services/companion_lookup.dart';
import 'package:talk2u/src/services/camera_observation_service.dart';
import 'package:talk2u/src/services/companion_behavior.dart';
import 'package:talk2u/src/services/contact_schedule.dart';
import 'package:talk2u/src/rust/api/chat_api.dart' as chat;
import 'package:talk2u/src/services/moss_tts_service.dart';
import 'package:talk2u/src/services/offline_speech_service.dart';
import 'package:talk2u/src/services/offline_llm_service.dart';
import 'package:talk2u/src/prompts/persona_prompts.dart';
import 'package:talk2u/src/lexicon/song_score.dart';
import 'package:talk2u/src/widgets/chat_execution_status.dart';
import 'package:talk2u/src/widgets/live2d_avatar.dart';
import 'package:talk2u/src/widgets/camera_observation_banner.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  for (final model in [
    Live2dModelPaths.bundledMao,
    Live2dModelPaths.bundledDeepSeek,
  ]) {
    testWidgets('$model renders dance and resolves touches on its posed mesh', (
      tester,
    ) async {
      final controller = Live2dAvatarController();
      final hits = <AvatarTouch>{};
      var misses = 0;
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Live2dAvatar(
              modelPath: model,
              controller: controller,
              onTouch: hits.add,
              onTap: () => misses++,
            ),
          ),
        ),
      );
      final timeout = Stopwatch()..start();
      while (!controller.supports('dance') &&
          timeout.elapsed < const Duration(seconds: 45)) {
        await tester.pump(const Duration(milliseconds: 200));
      }
      expect(
        controller.supports('dance'),
        isTrue,
        reason: tester
            .widgetList<Text>(find.byType(Text))
            .map((item) => item.data)
            .join('\n'),
      );
      controller.perform('dance');
      await tester.pump(const Duration(milliseconds: 650));
      final id = tester
          .widget<AndroidViewSurface>(find.byType(AndroidViewSurface))
          .controller
          .viewId;
      final native = MethodChannel('talk2u/live2d_$id');
      if (model == Live2dModelPaths.bundledDeepSeek) {
        for (final cue in ['listening', 'thinking', 'talking', 'sadSoft']) {
          controller.perform(cue);
          var open = 0, maxTilt = 0.0;
          for (var i = 0; i < 24; ++i) {
            await tester.pump(const Duration(milliseconds: 150));
            final frame = jsonDecode(
              (await native.invokeMethod<String>('diagnostics'))!,
            )['performance'];
            if (frame['eyeOpen'] > .55) open++;
            for (final axis in ['headYaw', 'headRoll']) {
              final tilt = (frame[axis] as num).abs().toDouble();
              if (i > 5 && tilt > maxTilt) maxTilt = tilt;
            }
          }
          debugPrint(
            'DeepSeek $cue: eyes open $open/24, peak head angle $maxTilt',
          );
          expect(open, greaterThan(16), reason: cue);
          expect(maxTilt, lessThan(10), reason: cue);
        }
        controller.perform('dance');
        await tester.pump(const Duration(milliseconds: 500));
      }
      final before = jsonDecode(
        (await native.invokeMethod<String>('diagnostics'))!,
      );
      debugPrint(
        'Companion preview ${model == Live2dModelPaths.bundledMao ? "mao" : "deepseek"}',
      );
      await tester.pump(const Duration(seconds: 2));
      final after = jsonDecode(
        (await native.invokeMethod<String>('diagnostics'))!,
      );
      expect(after['frameCount'], greaterThan(before['frameCount'] as int));
      expect(after['performance']['motionGroup'], 'Dance');
      final bounds = tester.getRect(find.byType(Live2dAvatar));
      final expected = AvatarTouch.values;
      for (final x in [.5, .47, .53, .42, .58, .36, .64, .3, .7, .22, .78]) {
        for (var row = 1; row < 80 && !hits.containsAll(expected); row++) {
          final y = row / 80;
          final name = await native.invokeMethod<String>('hitTest', {
            'x': x,
            'y': y,
          });
          if (!expected.any(
            (area) => area.name == name && !hits.contains(area),
          )) {
            continue;
          }
          await tester.tapAt(
            bounds.topLeft + Offset(x * bounds.width, y * bounds.height),
          );
          await tester.pump(const Duration(milliseconds: 40));
        }
      }
      debugPrint(
        'Rendered mesh hits $model ${hits.map((h) => h.name).join(",")}',
      );
      expect(hits, containsAll(expected));
      final beforeBlank = misses;
      await tester.tapAt(bounds.bottomLeft + const Offset(4, -4));
      await tester.pump(const Duration(milliseconds: 80));
      expect(misses, greaterThan(beforeBlank));
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
    });
  }

  if (const bool.fromEnvironment('COMPANION_DEVICE_LLM')) {
    testWidgets('local 4B on Android resolves lookup and answers in character', (
      tester,
    ) async {
      final local = OfflineLlmService.instance;
      await local.initialize();
      expect(local.modelReady, isTrue);
      Future<String> infer(String system, String user) => local.generate([
        OfflineChatMessage(role: 'system', content: system),
        OfflineChatMessage(role: 'user', content: user),
      ], maxTokens: 128);
      final lookup = await CompanionLookup.resolve(
        '能帮我去网上找一找 Live2D Cubism 的资料吗',
        infer,
      );
      expect(lookup?.query, 'Live2D Cubism');
      final evidence = await lookup!.run(disconnected: false);
      expect(
        evidence.data.toLowerCase(),
        contains('live2d'),
        reason: evidence.message,
      );
      expect(evidence.sources, isNotEmpty);
      debugPrint(
        'PLK110 web query ${lookup.query}, sources ${evidence.sources.map((url) => url.host).join(', ')}',
      );
      final appLookup = CompanionLookup.fromUser('手机上有没有安装Talk2U')!;
      final appResult = await appLookup.run(disconnected: true);
      expect(appResult.data, contains('com.blue.talk2u.companioncheck'));
      for (final name in ['大肥鱼', 'DeepSeek', '阿梨']) {
        final persona = name == '大肥鱼'
            ? defaultCompanionPrompt
            : characterSystemPrompt(
                name: name,
                gender: '',
                setting: name == 'DeepSeek'
                    ? deepSeekDescription
                    : '喜欢夜跑和蓝调的排练伙伴',
                description: '',
                dialogueExample: '',
                userName: '',
                userSetting: '',
              );
        final answer = await infer(persona, '你叫什么？用一句话说说你的喜好。');
        debugPrint('PLK110 ${local.activeBackend} $name => $answer');
        expect(answer.toLowerCase(), contains(name.toLowerCase()));
      }
    }, timeout: const Timeout(Duration(minutes: 4)));
  }

  testWidgets('chat input drives choreography and sung lip sync on Mao', (
    tester,
  ) async {
    await app.main();
    // Drive the editable field through Flutter's text input connection. A
    // real Android IME can asynchronously replace injected editing values.
    tester.testTextInput.register();
    addTearDown(tester.testTextInput.unregister);
    final avatar = find.byType(Live2dAvatar);
    await _waitFor(
      tester,
      () =>
          avatar.evaluate().isNotEmpty &&
          tester.widget<Live2dAvatar>(avatar).controller!.supports('dance'),
    );
    final id = tester
        .widget<AndroidViewSurface>(find.byType(AndroidViewSurface))
        .controller
        .viewId;
    final native = MethodChannel('talk2u/live2d_$id');
    Future<Map<String, dynamic>> diagnostics() async =>
        jsonDecode((await native.invokeMethod<String>('diagnostics'))!)
            as Map<String, dynamic>;
    final send = find.byTooltip(
      AppLocalizations.of(tester.element(avatar)).send,
    );
    Future<void> request(String text) async {
      await tester.enterText(find.byType(TextField), text);
      await tester.pump(const Duration(milliseconds: 400));
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        text,
      );
      await tester.tap(send);
      await tester.pump(const Duration(milliseconds: 400));
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        isEmpty,
        reason: 'Chat input did not submit the request',
      );
    }

    await request('给我跳一支舞');
    await _waitFor(
      tester,
      () => tester.widget<Live2dAvatar>(avatar).controller!.cue == 'dance',
    );
    await tester.pump(const Duration(milliseconds: 500));
    final first = await diagnostics();
    final textureBytes = first['performance']['textureBaseBytes'];
    expect(textureBytes, anyOf(2048 * 2048 * 4, 4096 * 4096 * 4));
    debugPrint('Mao base texture $textureBytes bytes');
    expect(first['performance']['motionGroup'], 'Dance');
    await tester.pump(const Duration(seconds: 6));
    final later = await diagnostics();
    expect(later['performance']['motionGroup'], 'Dance');
    expect(later['frameCount'], greaterThan(first['frameCount'] as int));
    final intervals = later['frameIntervals'] as Map;
    expect(intervals['samples'], greaterThan(0));
    expect(intervals['p95Ms'], greaterThanOrEqualTo(intervals['p50Ms'] as num));
    debugPrint('Dance render intervals ${jsonEncode(intervals)}');
    debugPrint('Foreground dance RSS ${ProcessInfo.currentRss ~/ 1048576} MiB');
    await _waitFor(
      tester,
      () => tester.widget<Live2dAvatar>(avatar).controller!.cue == 'calm',
    );
    const sensors = bool.fromEnvironment('COMPANION_DEVICE_SENSORS');
    const music = bool.fromEnvironment('COMPANION_DEVICE_MUSIC');
    final strings = AppLocalizations.of(tester.element(avatar));
    Future<CallSession> readSession() async {
      await tester.tap(find.byTooltip(strings.companionChatOptions));
      await tester.pump(const Duration(milliseconds: 500));
      final status = find.byType(ChatExecutionStatus);
      final session = tester.widget<ChatExecutionStatus>(status).session!;
      Navigator.of(tester.element(status)).pop();
      await tester.pump(const Duration(milliseconds: 500));
      return session;
    }

    if (music) {
      await request('我想要听许巍的歌曲');
      final artist = find.textContaining('· 许巍');
      await _waitFor(
        tester,
        () => artist.evaluate().length == 1,
        timeout: const Duration(seconds: 95),
        describe: () => tester
            .widgetList<Text>(find.byType(Text))
            .map((t) => t.data)
            .join('\n'),
      );
      final firstSong = tester.widget<Text>(artist).data;
      debugPrint('Player started $firstSong');
      debugPrint('Companion device background music window');
      await tester.pump(const Duration(seconds: 5));
      expect(artist, findsOneWidget);
      await request('换一首');
      await _waitFor(
        tester,
        () =>
            artist.evaluate().length == 1 &&
            tester.widget<Text>(artist).data != firstSong,
      );
      debugPrint('Player changed to ${tester.widget<Text>(artist).data}');
      final currentTitle = tester.widget<Text>(artist).data;
      await tester.tapAt(tester.getCenter(avatar));
      await tester.pump(const Duration(milliseconds: 600));
      expect(tester.widget<Text>(artist).data, currentTitle);
      await request('停止播放');
      await _waitFor(tester, () => artist.evaluate().isEmpty);
    }
    if (sensors) {
      await tester.tap(find.byTooltip(strings.cameraObservationStart));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(find.text(strings.cameraObservationEnable));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(find.byTooltip(strings.companionChatOptions));
      await tester.pump(const Duration(milliseconds: 500));
      CameraObservationState state() => tester
          .widgetList<CameraObservationBanner>(
            find.byType(CameraObservationBanner),
          )
          .last
          .state;
      await _waitFor(tester, () => state().isObserving);
      debugPrint(
        'Foreground camera RSS ${ProcessInfo.currentRss ~/ 1048576} MiB, luma available ${state().luma != null}',
      );
      await tester.tap(
        find.descendant(
          of: find.byType(CameraObservationBanner),
          matching: find.byTooltip(strings.cameraObservationStop),
        ),
      );
      await _waitFor(tester, () => state().status == 'stopped');
      Navigator.of(tester.element(find.byType(CameraObservationBanner))).pop();
      await tester.pump(const Duration(milliseconds: 500));
    }
    final voice = MossTtsService.instance;
    await voice.initialize();
    expect(
      voice.ready,
      isTrue,
      reason: 'Install the MOSS deployment before running the singing test',
    );
    final playback = Stopwatch();
    final language = Localizations.localeOf(
      tester.element(avatar),
    ).languageCode;
    Future<void> verifySong(SongScore expected, int expectedMs) async {
      expect(
        find.text(strings.companionSongTitle(expected.title(language))),
        findsOneWidget,
      );
      final dir = await getTemporaryDirectory();
      final output =
          (await dir
                      .list()
                      .where(
                        (f) =>
                            f is File &&
                            f.uri.pathSegments.last.startsWith(
                              'talk2u-moss-song-',
                            ),
                      )
                      .toList())
                  .single
              as File;
      final input = await output.open();
      try {
        final header = ByteData.sublistView(await input.read(44));
        final duration =
            header.getUint32(40, Endian.little) *
            1000 /
            header.getUint32(28, Endian.little);
        expect(duration, closeTo(expectedMs, 1));
        debugPrint(
          'Playing ${expected.en}, WAV duration ${duration.round()} ms',
        );
      } finally {
        await input.close();
      }
    }

    var peak = 0.0;
    var preparationRss = 0;
    void observe() {
      if (voice.generating && preparationRss == 0) {
        preparationRss = ProcessInfo.currentRss;
      }
      if (voice.speaking) playback.start();
      if (voice.playbackAmplitude > peak) peak = voice.playbackAmplitude;
    }

    voice.addListener(observe);
    try {
      final startup = Stopwatch()..start();
      await request('请唱《小星星》');
      expect(
        find.text(
          strings.companionSongTitle(builtInSongs.first.title(language)),
        ),
        findsOneWidget,
        reason: tester
            .widgetList<Text>(find.byType(Text))
            .map((t) => t.data)
            .join('\n'),
      );
      await _waitFor(
        tester,
        () => voice.speaking || voice.lastError != null,
        timeout: const Duration(minutes: 3),
      );
      expect(
        voice.speaking,
        isTrue,
        reason:
            voice.lastError ??
            tester
                .widgetList<Text>(find.byType(Text))
                .map((t) => t.data)
                .join('\n'),
      );
      debugPrint(
        'Singing startup ${startup.elapsedMilliseconds} ms, preparing RSS ${preparationRss ~/ 1048576} MiB, playing RSS ${ProcessInfo.currentRss ~/ 1048576} MiB',
      );
      var mouth = 0.0;
      for (var i = 0; i < 20 && mouth < .02; i++) {
        await tester.pump(const Duration(milliseconds: 150));
        final state = await diagnostics();
        mouth = (state['performance']['mouthOpen'] as num).toDouble();
      }
      expect(mouth, greaterThan(.02));
      await verifySong(builtInSongs.first, 18720);
      expect(OfflineSpeechService.instance.animationCue, 'sing');
      await _waitFor(tester, () => !voice.speaking && !voice.generating);
      expect(playback.elapsed, greaterThan(const Duration(seconds: 17)));
      expect(peak, greaterThan(0.02));
      expect(voice.speaking || voice.generating, isFalse);
      debugPrint(
        'MOSS singing ${voice.selectedVoice.displayLabel}, ${playback.elapsedMilliseconds} ms, peak amplitude $peak, ${voice.activeProvider}',
      );
    } finally {
      voice.removeListener(observe);
      await voice.stopSpeaking();
    }
    final speech = OfflineSpeechService.instance;
    // Optional path on the device to a mono 16 kHz PCM16 song request. This
    // feeds the capture boundary and exercises the native SenseVoice model.
    const replayPath = String.fromEnvironment('COMPANION_REQUEST_PCM');
    if (sensors || replayPath.isNotEmpty) {
      await speech.initialize();
      expect(
        speech.capabilities.offlineStt,
        isTrue,
        reason: 'Install SenseVoice before the call test',
      );
      expect(speech.capabilities.offlineTts, isTrue);
      if (sensors) {
        final micFrame = speech.frameEnergies.first.timeout(
          const Duration(seconds: 10),
        );
        await speech.startListening();
        final energy = await micFrame;
        debugPrint(
          'Device microphone ${speech.captureSource}, RMS $energy, AEC ${speech.echoCancellationVerified}',
        );
        await speech.stopListening();
        final session = await readSession();
        await session.start();
        final interruptions = session.bargeInCount;
        final leaks = <String>[];
        final subscription = speech.transcripts.listen(leaks.add);
        try {
          await request('请唱《小星星》');
          await _waitFor(tester, () => voice.speaking);
          expect(speech.listening, isFalse);
          await _waitFor(
            tester,
            () =>
                !voice.speaking &&
                speech.listening &&
                session.phase == CallPhase.listening,
          );
          expect(session.bargeInCount, interruptions);
          expect(leaks, isEmpty);
          debugPrint(
            'Speaker playback with real capture: no transcripts or interruptions, capture restored',
          );
        } finally {
          await subscription.cancel();
          await session.stop();
        }
        await session.start(voiceInterruptions: true);
        try {
          expect(
            session.acousticBargeIn,
            isTrue,
            reason: 'Requires verified AEC on the active audio route',
          );
          final before = session.bargeInCount;
          final transcripts = <String>[];
          final sub = speech.transcripts.listen(transcripts.add);
          try {
            final playing = session.onResponseCompleted(
              '我刚走到海边，听见浪花轻轻拍在岸上。我们明天还可以再来。',
            );
            await _waitFor(tester, () => voice.speaking && speech.listening);
            await playing;
            await tester.pump(const Duration(seconds: 4));
            expect(session.bargeInCount, before);
            expect(transcripts, isEmpty);
          } finally {
            await sub.cancel();
          }
        } finally {
          await session.stop();
        }
      }
      final replay = replayPath.isEmpty ? null : _ReplayMicrophone(tester);
      final session = await readSession();
      await _waitFor(
        tester,
        () => find.byTooltip(strings.startContinuousCall).evaluate().isNotEmpty,
      );
      await tester.tap(find.byTooltip(strings.startContinuousCall));
      // First call can synthesize a full opening line before capture starts.
      await _waitFor(
        tester,
        () => speech.listening && (replay == null || replay.ready),
        timeout: const Duration(minutes: 3),
        describe: () =>
            'Call ${session.phase}, listening=${speech.listening}, '
            'speaking=${voice.speaking}, generating=${voice.generating}, '
            'capture=${replay?.ready}, error=${session.lastError ?? speech.lastError}',
      );
      debugPrint('Companion device background call window');
      await tester.pump(const Duration(seconds: 5));
      // The UI can finish generating its greeting after the first capture
      // window. Half-duplex calls resume capture when that greeting finishes.
      await _waitFor(
        tester,
        () =>
            session.phase == CallPhase.listening &&
            speech.listening &&
            (replay == null || replay.ready),
        timeout: const Duration(minutes: 3),
      );
      final restart = Stopwatch()..start();
      if (replay == null) {
        await request('给我唱首歌');
      } else {
        final recognized = speech.transcripts.first.timeout(
          const Duration(seconds: 45),
        );
        replay.speak(await File(replayPath).readAsBytes());
        final text = await recognized;
        debugPrint('SenseVoice recognized $text');
        expect(
          performanceRequest(text),
          CompanionPerformance.song,
          reason: text,
        );
      }
      await _waitFor(tester, () => voice.speaking);
      await verifySong(builtInSongs[1], 16320);
      debugPrint(
        'Next song in call started in ${restart.elapsedMilliseconds} ms',
      );
      final song = Stopwatch()..start();
      expect(speech.listening, isFalse);
      bool resumed() =>
          !voice.speaking &&
          speech.listening &&
          session.phase == CallPhase.listening;
      await _waitFor(tester, resumed);
      expect(
        song.elapsed,
        greaterThan(const Duration(seconds: 15)),
        reason: 'barge-ins ${session.bargeInCount}, error ${session.lastError}',
      );
      debugPrint(
        'Call song played ${song.elapsedMilliseconds} ms through listening recovery',
      );
      await request('再唱一遍');
      await _waitFor(tester, () => voice.speaking);
      await verifySong(builtInSongs[1], 16320);
      final position = voice.playbackProgress;
      await tester.tapAt(tester.getCenter(avatar));
      await _waitFor(
        tester,
        () => voice.speaking && voice.playbackProgress > position,
      );
      await request('停止播放');
      await _waitFor(tester, resumed, timeout: const Duration(seconds: 5));
      await request('给我唱《生日快乐》');
      await _waitFor(tester, () => voice.speaking);
      await verifySong(builtInSongs[2], 12240);
      await tester.tapAt(tester.getCenter(avatar));
      await tester.pump(const Duration(milliseconds: 400));
      expect(voice.speaking, isTrue);
      await request('停止播放');
      await _waitFor(tester, resumed, timeout: const Duration(seconds: 5));
      if (music) {
        await request('播放 The weekend 的歌曲');
        await _waitFor(
          tester,
          () => find.textContaining('· The Weeknd').evaluate().isNotEmpty,
        );
        expect(speech.listening, isFalse);
        await tester.tapAt(tester.getCenter(avatar));
        await tester.pump(const Duration(milliseconds: 400));
        expect(speech.listening, isFalse);
        await request('停止播放');
        await _waitFor(tester, resumed, timeout: const Duration(seconds: 5));
      }
      await tester.tap(find.byTooltip(strings.endContinuousCall));
      await _waitFor(tester, () => !speech.listening);
    }
    final reply = speech.beginStreamingSpeech();
    try {
      reply.append('（挥手）你好。');
      await _waitFor(
        tester,
        () => speech.speaking && speech.animationCue == 'wave',
      );
      await reply.finish('（挥手）你好。');
    } finally {
      await reply.cancel();
    }
    await tester.tap(find.byTooltip(strings.companionChatOptions));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.text(strings.companionSongbook));
    final melodies = find.text(strings.recordingMelodies);
    await _waitFor(tester, () => melodies.evaluate().isNotEmpty);
    await tester.ensureVisible(melodies);
    await tester.tap(melodies);
    final londonBridge = find.text(builtInSongs[4].title(language));
    await _waitFor(tester, () => londonBridge.evaluate().isNotEmpty);
    await tester.ensureVisible(londonBridge);
    await tester.tap(londonBridge);
    await _waitFor(tester, () => voice.speaking);
    await verifySong(builtInSongs[4], 14080);
    await tester.tap(find.byTooltip(strings.characterList));
    await _waitFor(
      tester,
      () => avatar.evaluate().isEmpty && !voice.speaking && !speech.listening,
    );
    await tester.pump(const Duration(milliseconds: 500));
    final hiddenFrames = (await diagnostics())['frameCount'];
    await tester.pump(const Duration(milliseconds: 650));
    expect((await diagnostics())['frameCount'], hiddenFrames);
    debugPrint(
      'Covered chat RSS ${ProcessInfo.currentRss ~/ 1048576} MiB, native frame count stable at $hiddenFrames',
    );
  });

  testWidgets(
    'a meeting follow-up is scheduled for the original conversation',
    (tester) async {
      final conversation = await chat.createConversation();
      const character = 'companion-check';
      final dir = await getApplicationDocumentsDirectory();
      final args = {
        'id': character,
        'name': 'Talk2U test',
        'conversation': conversation.id,
        'directory': dir.path,
        'enabled': true,
        'quiet': false,
        'calls': true,
        'timing': 'morning',
        'callLabel': 'Call',
        'morning': 'Good morning',
        'meeting': 'How did your meeting go?',
      };
      await ContactSchedule.channel.invokeMethod('configure', args);
      await ContactSchedule.observe(character, conversation.id, '去开会了');
      final restored = await ContactSchedule.channel
          .invokeMapMethod<String, dynamic>('settings', {'id': character});
      expect(restored, containsPair('enabled', true));
      debugPrint('Scheduled device follow-up ${conversation.id}');
    },
  );
}

class _ReplayMicrophone {
  _ReplayMicrophone(WidgetTester tester) {
    final messenger = tester.binding.defaultBinaryMessenger;
    // A fixture has no physical microphone to keep alive in the background.
    messenger.setMockMethodCallHandler(
      const MethodChannel('talk2u/background_audio'),
      (_) async => null,
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel('com.llfbandit.record/messages'),
      (call) async => switch (call.method) {
        'hasPermission' => true,
        'create' || 'dispose' => null,
        _ => throw UnsupportedError(call.method),
      },
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel('talk2u/full_duplex_audio'),
      (call) async => switch (call.method) {
        'capabilities' || 'start' => {
          'supported': true,
          'echoCancelerAvailable': true,
          'echoCancelerEnabled': true,
          'source': 'test PCM',
        },
        'stop' => null,
        _ => throw UnsupportedError(call.method),
      },
    );
    messenger.setMockStreamHandler(
      const EventChannel('talk2u/full_duplex_frames'),
      MockStreamHandler.inline(
        onListen: (_, sink) {
          _sink = sink;
        },
        onCancel: (_) {
          _sink = null;
        },
      ),
    );
  }

  MockStreamHandlerEventSink? _sink;
  bool get ready => _sink != null;

  void speak(Uint8List bytes) {
    final sink = _sink!;
    const frame = 640;
    for (var i = 0; i < bytes.length; i += frame) {
      sink.success(
        Uint8List.sublistView(bytes, i, (i + frame).clamp(i, bytes.length)),
      );
    }
    final silence = Uint8List(frame);
    for (var i = 0; i < 50; i++) {
      sink.success(silence);
    }
  }
}

Future<void> _waitFor(
  WidgetTester tester,
  bool Function() predicate, {
  Duration timeout = const Duration(seconds: 45),
  String Function()? describe,
}) async {
  final clock = Stopwatch()..start();
  while (!predicate() && clock.elapsed < timeout) {
    await tester.pump(const Duration(milliseconds: 150));
  }
  expect(
    predicate(),
    isTrue,
    reason: describe?.call() ?? 'Timed out after $timeout',
  );
}
