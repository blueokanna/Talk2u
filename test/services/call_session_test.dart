import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:talk2u/src/services/call_session.dart';
import 'package:talk2u/src/services/companion_behavior.dart';

class _FakeStreamingSpeech implements StreamingReplySpeech {
  _FakeStreamingSpeech(this.port);

  final _FakePort port;

  @override
  void append(String text) => port.streamed.add(text);

  @override
  Future<void> finish(String fullReply) async {
    port.streamFinishes++;
    port.finishedReply = fullReply;
    await port.playback?.future;
    port.speaking = false;
  }

  @override
  Future<void> cancel() async {
    port.streamCancels++;
    port.speaking = false;
  }
}

class _FakePort implements CallSpeechPort, StreamingCallSpeechPort {
  _FakePort({this.echoCancellationVerified = false});

  @override
  bool echoCancellationVerified;
  bool enableAecOnStart = false;
  Completer<void>? initialization;
  Completer<void>? captureStart;
  Completer<void>? captureOpened;
  Completer<void>? captureStop;
  int captureStarts = 0;
  int speakingStops = 0;

  final transcriptController = StreamController<String>.broadcast();
  final energyController = StreamController<double>.broadcast();
  final spoken = <String>[];
  final streamed = <String>[];
  int streamFinishes = 0;
  int streamCancels = 0;
  String? finishedReply;
  Completer<void>? playback;

  @override
  bool listening = false;

  @override
  bool speaking = false;

  @override
  bool generating = false;

  @override
  double playbackRms = 0;

  @override
  String get captureSource =>
      echoCancellationVerified ? 'VOICE_COMMUNICATION' : 'record';

  @override
  Stream<String> get transcripts => transcriptController.stream;

  @override
  Stream<double> get frameEnergies => energyController.stream;

  @override
  Future<void> initialize() async {
    await initialization?.future;
  }

  @override
  Future<void> startListening() async {
    captureStarts++;
    await captureStart?.future;
    if (enableAecOnStart) echoCancellationVerified = true;
    listening = true;
    captureOpened?.complete();
    captureOpened = null;
  }

  @override
  Future<void> stopListening() async {
    await captureStop?.future;
    listening = false;
  }

  @override
  Future<void> speak(String text) async {
    spoken.add(text);
    speaking = true;
    playbackRms = 1;
    playback = Completer<void>();
    await playback!.future;
    speaking = false;
    playbackRms = 0;
  }

  @override
  Future<void> speakToCompletion(String text) async {
    await speak(text);
    await playback!.future;
  }

  @override
  Future<void> stopSpeaking() async {
    speakingStops++;
    final active = playback;
    speaking = false;
    playbackRms = 0;
    if (active != null && !active.isCompleted) active.complete();
  }

  @override
  StreamingReplySpeech beginStreamingSpeech() {
    speaking = true;
    return _FakeStreamingSpeech(this);
  }

  Future<void> close() async {
    await transcriptController.close();
    await energyController.close();
  }
}

class _ContinuousPort extends _FakePort
    implements ContinuousCallCapture, PlaybackControlledCallSpeech {
  final errors = StreamController<Object>.broadcast();
  final synthesis = Completer<void>();
  final synthesisStarted = Completer<void>();

  @override
  bool pendingSpeech = false;

  @override
  Stream<Object> get captureErrors => errors.stream;

  @override
  Future<void> startContinuousListening() => startListening();

  @override
  Future<void> speakWhenReady(
    String text,
    Future<bool> Function() beforePlayback,
  ) async {
    synthesisStarted.complete();
    await synthesis.future;
    if (await beforePlayback()) await speakToCompletion(text);
  }

  @override
  Future<void> close() async {
    await errors.close();
    await super.close();
  }
}

void main() {
  late _FakePort port;
  late CallSession session;
  final sent = <String>[];
  var stopCalls = 0;

  setUp(() {
    sent.clear();
    stopCalls = 0;
  });

  CallSession build({
    required bool withAec,
    Future<void> Function(CompanionPerformance)? onPerformance,
  }) {
    port = _FakePort(echoCancellationVerified: withAec);
    session = CallSession(
      port: port,
      onSend: (text) async => sent.add(text),
      onPerformance: onPerformance,
      onStopGeneration: () async => stopCalls++,
      settleDelay: Duration.zero,
    );
    return session;
  }

  tearDown(() async {
    session.dispose();
    await port.close();
  });

  test(
    'call opener finishes before the microphone accepts an answer',
    () async {
      build(withAec: true);
      final start = session.start(openingLine: '哪首歌？');
      await Future<void>.delayed(Duration.zero);
      expect(port.spoken, ['哪首歌？']);
      expect(session.acousticBargeIn, isFalse);
      expect(session.phase, CallPhase.speaking);
      port.transcriptController.add('哪首歌');
      await Future<void>.delayed(Duration.zero);
      expect(sent, isEmpty);
      expect(port.captureStarts, 0);
      port.playback!.complete();
      await start;
      expect(port.listening, isTrue);
      port.transcriptController.add('That Girl');
      await Future<void>.delayed(Duration.zero);
      expect(sent, ['That Girl']);
      await session.stop();
    },
  );

  test('ending a call during its opening line never reopens capture', () async {
    build(withAec: false);
    final start = session.start(openingLine: 'How was rehearsal?');
    await Future<void>.delayed(Duration.zero);
    await session.stop();
    await start;
    expect(session.phase, CallPhase.idle);
    expect(port.captureStarts, 0);
  });

  test(
    'stream failure drains cancelled speech before accepting the next turn',
    () async {
      build(withAec: true);
      await session.start();
      await session.submitTyped('first');
      session.onResponseDelta('partial sentence');
      expect(port.listening, isFalse);
      session.onResponseFailed();
      port.transcriptController.add('speaker tail');
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(port.streamCancels, 1);
      expect(session.phase, CallPhase.listening);
      expect(port.listening, isTrue);
      port.transcriptController.add('second');
      await Future<void>.delayed(Duration.zero);
      expect(sent, ['first', 'second']);
    },
  );

  test(
    'voice and text carry the requested title through the same call turn',
    () async {
      final choices = <CompanionPerformance>[];
      build(
        withAec: true,
        onPerformance: (request) async {
          expect(port.listening, isFalse);
          choices.add(request);
        },
      );
      await session.start();
      port.transcriptController.add('Sing Happy Birthday');
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(session.canSpeakOpening, isFalse);
      port.transcriptController.add('我这里希望可以给我播放一首The weekend歌曲');
      await Future<void>.delayed(const Duration(milliseconds: 10));
      await session.submitTyped('唱《欢乐颂》');
      await session.submitTyped('换一首');
      await session.submitTyped('再唱一遍');
      expect(choices.map((request) => request.title), [
        'Happy Birthday',
        'The weekend歌曲',
        '欢乐颂',
        null,
        null,
      ]);
      expect(choices.skip(3), [
        CompanionPerformance.next,
        CompanionPerformance.replay,
      ]);
      expect(sent, isEmpty);
      expect(port.listening, isTrue);
    },
  );

  test(
    'a recognized song ignores its own sound even on an echo-cancelled microphone',
    () async {
      final playback = Completer<void>();
      final started = Completer<CompanionPerformance>();
      build(
        withAec: true,
        onPerformance: (performance) {
          started.complete(performance);
          return playback.future;
        },
      );
      await session.start();
      port.transcriptController.add('给我唱首歌');
      expect(await started.future, CompanionPerformance.song);
      expect(port.listening, isFalse);
      port.transcriptController.add('啦啦啦');
      for (var i = 0; i < 10; i++) {
        port.energyController.add(.8);
      }
      await Future<void>.delayed(const Duration(milliseconds: 450));
      expect(port.captureStarts, 1);
      expect(session.bargeInCount, 0);
      session.onResponseFailed();
      await session.onResponseReset();
      await session.onResponseCompleted('stale reply');
      expect(session.phase, CallPhase.speaking);
      playback.complete();
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(session.phase, CallPhase.listening);
      expect(port.listening, isTrue);
      expect(session.acousticBargeIn, isFalse);
      expect(sent, isEmpty);
    },
  );

  test('stop during initialization cannot resurrect the call', () async {
    build(withAec: false);
    port.initialization = Completer<void>();
    final starting = session.start();
    final stopping = session.stop();
    port.initialization!.complete();
    await Future.wait([starting, stopping]);
    expect(session.phase, CallPhase.idle);
    expect(port.captureStarts, 0);
    expect(port.listening, isFalse);
    expect(stopCalls, 1);
  });

  test(
    'interrupting a dance reopens capture and discards its late completion',
    () async {
      final dancing = Completer<void>();
      build(withAec: false, onPerformance: (_) => dancing.future);
      await session.start();
      final first = session.submitTyped('给我跳一支舞');
      await Future<void>.delayed(Duration.zero);
      expect(port.listening, isFalse);
      await session.submitTyped('我们聊聊吧');
      expect(sent, ['我们聊聊吧']);
      expect(session.phase, CallPhase.thinking);
      dancing.complete();
      await first;
      expect(session.phase, CallPhase.thinking);
      expect(port.listening, isFalse);
      await session.onResponseCompleted('');
      expect(port.listening, isTrue);
    },
  );

  test('concurrent starts open capture once', () async {
    build(withAec: false);
    port.initialization = Completer<void>();
    final first = session.start();
    final second = session.start();
    port.initialization!.complete();
    await Future.wait([first, second]);
    expect(port.captureStarts, 1);
  });

  test('stop while microphone opens closes late capture', () async {
    build(withAec: false);
    port.captureStart = Completer<void>();
    final starting = session.start();
    await Future<void>.delayed(Duration.zero);
    final stopping = session.stop();
    port.captureStart!.complete();
    await Future.wait([starting, stopping]);
    expect(session.phase, CallPhase.idle);
    expect(port.listening, isFalse);
  });

  test(
    'a typed song during microphone startup waits for capture to close',
    () async {
      final heard = Completer<bool>();
      final finished = Completer<void>();
      build(
        withAec: true,
        onPerformance: (_) {
          heard.complete(port.listening);
          return finished.future;
        },
      );
      port.captureStart = Completer<void>();
      final starting = session.start();
      await Future<void>.delayed(Duration.zero);
      final playing = session.submitTyped('播放 That Girl');
      await Future<void>.delayed(Duration.zero);
      expect(heard.isCompleted, isFalse);
      port.captureStart!.complete();
      await starting;
      expect(await heard.future, isFalse);
      finished.complete();
      await playing;
      expect(port.listening, isTrue);
    },
  );

  test('AEC granted at capture startup enables interruption', () async {
    build(withAec: false);
    port.enableAecOnStart = true;
    await session.start(voiceInterruptions: true);
    final speaking = session.onResponseCompleted('正在播放的一段内容');
    await Future<void>.delayed(Duration.zero);
    for (var i = 0; i < 20; i++) {
      port.energyController.add(0.45);
    }
    await Future<void>.delayed(Duration.zero);
    await speaking;
    expect(session.bargeInCount, 1);
    expect(port.speakingStops, 1);
  });

  test(
    'an observation yields to acoustic frames and keeps the transcript received while cancelling',
    () async {
      port = _FakePort(echoCancellationVerified: true);
      final cancelling = Completer<void>(), cancelled = Completer<void>();
      session = CallSession(
        port: port,
        onSend: (text) async => sent.add(text),
        onStopGeneration: () async {
          if (!cancelling.isCompleted) cancelling.complete();
          await cancelled.future;
        },
        settleDelay: Duration.zero,
      );
      await session.start(voiceInterruptions: true, observation: true);
      final speaking = session.speakObservation('在等排练开始呀。');
      await Future<void>.delayed(Duration.zero);
      expect(port.listening, isTrue);
      for (var i = 0; i < 12; i++) {
        port.energyController.add(.5);
      }
      await cancelling.future;
      expect(port.speaking, isFalse);
      port.transcriptController.add('我先说');
      await Future<void>.delayed(Duration.zero);
      cancelled.complete();
      await speaking;
      await Future<void>.delayed(Duration.zero);
      expect(sent, ['我先说']);
      await session.stop();
      port.transcriptController.add('迟到的转写');
      await session.speakObservation('迟到的回应');
      await Future<void>.delayed(Duration.zero);
      expect(sent, ['我先说']);
      expect(port.spoken, ['在等排练开始呀。']);
      expect(port.listening, isFalse);
    },
  );

  test(
    'observation without AEC keeps capture during local thinking and speaks no proactive audio',
    () async {
      build(withAec: false);
      await session.start(voiceInterruptions: true, observation: true);
      await session.speakObservation('hello');
      await session.submitTyped('first');
      expect(port.listening, isTrue);
      port.transcriptController.add('second');
      await Future<void>.delayed(Duration.zero);
      expect(sent, ['first', 'second']);
      expect(port.spoken, isEmpty);
      await session.stop();
    },
  );

  CallSession buildContinuous(_ContinuousPort capture) {
    port = capture;
    return session = CallSession(
      port: port,
      onSend: (text) async => sent.add(text),
      onStopGeneration: () async => stopCalls++,
      settleDelay: Duration.zero,
    );
  }

  test(
    'observation waits for a pending continuation and sends one turn',
    () async {
      final capture = _ContinuousPort();
      await buildContinuous(capture).start(observation: true);
      capture.pendingSpeech = true;
      capture.transcriptController.add('我想问');
      await Future<void>.delayed(const Duration(milliseconds: 350));
      expect(sent, isEmpty);
      expect(capture.listening, isTrue);
      capture.transcriptController.add('明天几点排练？');
      capture.pendingSpeech = false;
      await Future<void>.delayed(const Duration(milliseconds: 350));
      expect(sent, ['我想问 明天几点排练？']);
      expect(capture.captureStarts, 1);
      await session.stop();
    },
  );

  for (final interrupted in [false, true]) {
    test(
      'observation without AEC checks permission at playback (interrupted: $interrupted)',
      () async {
        final capture = _ContinuousPort();
        await buildContinuous(capture).start(observation: true);
        await session.submitTyped('明天几点排练？');
        final reply = session.onResponseCompleted('十点。');
        await capture.synthesisStarted.future;
        expect(capture.listening, isTrue);
        expect(session.phase, CallPhase.thinking);
        if (interrupted) await session.interrupt();
        capture.synthesis.complete();
        await Future<void>.delayed(Duration.zero);
        expect(capture.spoken, interrupted ? isEmpty : ['十点。']);
        expect(capture.listening, interrupted);
        capture.playback?.complete();
        await reply;
        expect(capture.listening, isTrue);
        await session.stop();
      },
    );
  }

  test(
    'observation retries a disconnected microphone and stops after repeated failures',
    () async {
      final capture = _ContinuousPort();
      await buildContinuous(capture).start(observation: true);
      for (var retry = 0; retry < 2; retry++) {
        final reopened = capture.captureOpened = Completer<void>();
        capture.listening = false;
        capture.errors.add(StateError('capture disconnected'));
        await reopened.future.timeout(const Duration(seconds: 4));
        expect(session.active, isTrue);
      }
      expect(capture.captureStarts, 3);
      capture.listening = false;
      capture.errors.add(StateError('capture disconnected'));
      await Future<void>.delayed(Duration.zero);
      expect(session.phase, CallPhase.halted);
      expect(session.lastError, contains('capture disconnected'));
      await session.stop();
    },
  );

  test('full duplex accepts another transcript after playback', () async {
    build(withAec: true);
    await session.start(voiceInterruptions: true);
    port.transcriptController.add('第一句话');
    await Future<void>.delayed(Duration.zero);
    final speaking = session.onResponseCompleted('这是第一轮回复');
    await Future<void>.delayed(Duration.zero);
    await port.stopSpeaking();
    await speaking;
    expect(session.isBusy, isFalse);
    port.transcriptController.add('第二句话');
    await Future<void>.delayed(Duration.zero);
    expect(sent, ['第一句话', '第二句话']);
  });

  test('timeout covers a send future that never completes', () async {
    port = _FakePort();
    final send = Completer<void>();
    session = CallSession(
      port: port,
      onSend: (_) => send.future,
      onStopGeneration: () async => stopCalls++,
      maximumTurnMilliseconds: 20,
    );
    await session.start();
    port.transcriptController.add('开始生成');
    await Future<void>.delayed(const Duration(milliseconds: 60));
    expect(stopCalls, 1);
    expect(session.phase, CallPhase.listening);
    send.complete();
  });

  test('capture reopens after VAD produces no transcript', () async {
    build(withAec: false);
    await session.start();
    port.listening = false;
    final reopened = port.captureOpened = Completer<void>();
    await reopened.future.timeout(const Duration(seconds: 4));
    expect(port.listening, isTrue);
    expect(port.captureStarts, 2);
    await session.stop();
  });

  test('late response after interrupt is ignored', () async {
    build(withAec: true);
    await session.start();
    await session.interrupt();
    await session.onResponseCompleted('过期回复');
    expect(port.spoken, isEmpty);
  });

  test('stop during half duplex mic teardown prevents playback', () async {
    build(withAec: false);
    await session.start();
    port.captureStop = Completer<void>();
    final reply = session.onResponseCompleted('已经取消的语音');
    final stopping = session.stop();
    port.captureStop!.complete();
    await Future.wait([reply, stopping]);
    expect(port.spoken, isEmpty);
    expect(session.phase, CallPhase.idle);
  });

  test('first generated sentence starts TTS before completion', () async {
    build(withAec: false);
    await session.start();
    port.transcriptController.add('说点什么');
    await Future<void>.delayed(Duration.zero);
    expect(session.phase, CallPhase.thinking);

    session.onResponseDelta('第一句已经完成。');
    await Future<void>.delayed(Duration.zero);
    expect(session.phase, CallPhase.speaking);
    expect(port.streamed, ['第一句已经完成。']);
    expect(port.listening, isFalse);
    expect(port.spoken, isEmpty);

    session.onResponseDelta('第二句还在生成。');
    await session.onResponseCompleted('第一句已经完成。第二句还在生成。');
    expect(port.finishedReply, '第一句已经完成。第二句还在生成。');
    expect(port.streamFinishes, 1);
    expect(session.phase, CallPhase.listening);
  });

  test('streaming speech is cancelled when the turn is interrupted', () async {
    build(withAec: false);
    await session.start();
    port.transcriptController.add('开始');
    await Future<void>.delayed(Duration.zero);
    session.onResponseDelta('一句话。');
    await session.interrupt();
    expect(port.streamCancels, 1);
    expect(session.phase, CallPhase.listening);
  });

  test('interrupt after the final delta stops the draining player', () async {
    build(withAec: false);
    await session.start();
    await session.submitTyped('开始');
    session.onResponseDelta('你好。');
    port.playback = Completer<void>();
    final draining = session.onResponseStreamDone('你好。');
    await session.interrupt().timeout(const Duration(seconds: 1));
    await draining;
    expect(port.playback!.isCompleted, isTrue);
    expect(port.listening, isTrue);
    expect(session.phase, CallPhase.listening);
  });

  test('half-duplex closes the microphone while speaking', () async {
    build(withAec: false);
    await session.start();
    expect(port.listening, isTrue);

    final speaking = session.onResponseCompleted('你好，我在这里。');
    await Future<void>.delayed(Duration.zero);
    expect(port.speaking, isTrue);
    expect(port.listening, isFalse);

    await port.stopSpeaking();
    await speaking;
    expect(session.phase, CallPhase.listening);
    expect(port.listening, isTrue);
  });

  test('full duplex keeps the microphone open during playback', () async {
    build(withAec: true);
    await session.start(voiceInterruptions: true);

    final speaking = session.onResponseCompleted('我刚刚说到一半。');
    await Future<void>.delayed(Duration.zero);

    expect(port.speaking, isTrue);
    expect(port.listening, isTrue);

    await port.stopSpeaking();
    await speaking;
  });

  test('sustained energy over playback interrupts the agent', () async {
    build(withAec: true);
    await session.start(voiceInterruptions: true);
    final speaking = session.onResponseCompleted('这一段很长，会被打断。');
    await Future<void>.delayed(Duration.zero);

    for (var frame = 0; frame < 20; frame++) {
      port.energyController.add(0.45);
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }
    await Future<void>.delayed(const Duration(milliseconds: 30));

    expect(port.speaking, isFalse);
    expect(session.bargeInCount, greaterThan(0));
    await speaking;
  });

  test(
    'speakerphone rejects loud leakage and an unrelated ASR hypothesis even with AEC',
    () async {
      build(withAec: true);
      await session.start();
      final speaking = session.onResponseCompleted('声音很大的播放内容。');
      await Future<void>.delayed(Duration.zero);

      for (var frame = 0; frame < 40; frame++) {
        port.energyController.add(0.30);
        await Future<void>.delayed(const Duration(milliseconds: 1));
      }

      port.transcriptController.add('completely different mistaken transcript');
      await Future<void>.delayed(const Duration(milliseconds: 410));
      expect(sent, isEmpty);
      expect(port.listening, isFalse);
      expect(port.speaking, isTrue);
      expect(session.bargeInCount, 0);
      await port.stopSpeaking();
      await speaking;
    },
  );

  test(
    'transcript while listening is dispatched and enters thinking',
    () async {
      build(withAec: false);
      await session.start();

      port.transcriptController.add('帮我看一下明天的天气');
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(sent, ['帮我看一下明天的天气']);
      expect(session.phase, CallPhase.thinking);
    },
  );

  test(
    'a lookup in a mixed transcript takes precedence over a song title',
    () async {
      port = _FakePort();
      session = CallSession(
        port: port,
        onSend: (text) async => sent.add(text),
        onPerformance: (_) async => fail('The lookup was treated as a song'),
        resolveTool: (_) async => fail('An explicit lookup needs no inference'),
        onStopGeneration: () async => stopCalls++,
      );
      await session.start();
      const transcript = 'Play Happy Birthday; search online for Cubism';
      port.transcriptController.add(transcript);
      await Future<void>.delayed(Duration.zero);
      expect(sent, [transcript]);
      expect(session.phase, CallPhase.thinking);
    },
  );

  test('the interrupting sentence becomes the next turn', () async {
    build(withAec: true);
    await session.start(voiceInterruptions: true);
    final speaking = session.onResponseCompleted('我正在说话。');
    await Future<void>.delayed(Duration.zero);

    port.transcriptController.add('unconfirmed playback hypothesis');
    await Future<void>.delayed(Duration.zero);
    expect(sent, isEmpty);
    expect(port.speaking, isTrue);
    for (var frame = 0; frame < 20; frame++) {
      port.energyController.add(.45);
    }
    await Future<void>.delayed(Duration.zero);
    port.transcriptController.add('等一下，先别说了');
    await Future<void>.delayed(const Duration(milliseconds: 40));

    expect(port.speaking, isFalse);
    expect(sent, ['等一下，先别说了']);
    expect(session.phase, CallPhase.thinking);
    await speaking;
  });

  test('stalled generation is interrupted by the turn timeout', () async {
    port = _FakePort();
    session = CallSession(
      port: port,
      onSend: (_) async {},
      onStopGeneration: () async => stopCalls++,
      settleDelay: Duration.zero,
      maximumTurnMilliseconds: 40,
    );
    await session.start();

    port.transcriptController.add('在吗');
    await Future<void>.delayed(const Duration(milliseconds: 120));

    expect(stopCalls, 1);
    expect(session.phase, CallPhase.listening);
  });
}
