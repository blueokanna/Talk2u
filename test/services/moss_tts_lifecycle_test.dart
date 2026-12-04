import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:talk2u/src/services/moss_tts_service.dart';
import 'package:talk2u/src/lexicon/song_score.dart';
import 'package:talk2u/src/services/recording_library.dart';

class _Player extends Fake implements AudioPlayer {
  final completed = StreamController<void>.broadcast();
  final played = <String>[];
  final rates = <double>[];
  @override
  Future<void> setPlaybackRate(double value) async => rates.add(value);
  Completer<void>? playGate;
  Completer<Duration?>? positionGate;
  Duration? position;
  int positionReads = 0;
  int stops = 0;
  @override
  Stream<void> get onPlayerComplete => completed.stream;
  @override
  Stream<Duration> get onDurationChanged => const Stream.empty();
  @override
  Future<Duration?> getCurrentPosition() async {
    positionReads++;
    final gate = positionGate;
    return gate == null ? position : gate.future;
  }

  @override
  Future<void> play(
    Source source, {
    double? volume,
    double? balance,
    AudioContext? ctx,
    Duration? position,
    PlayerMode? mode,
  }) async {
    played.add((source as DeviceFileSource).path);
    await playGate?.future;
  }

  @override
  Future<void> stop() async {
    stops++;
  }

  @override
  Future<void> dispose() async {
    await completed.close();
  }
}

Future<void> _until(bool Function() predicate) async {
  for (var attempt = 0; attempt < 2000; attempt++) {
    if (predicate()) return;
    await Future<void>.delayed(const Duration(milliseconds: 1));
  }
  fail('Asynchronous condition did not settle');
}

Future<void> _writeWav(String path, {bool voiced = false}) async {
  final size = voiced ? 24000 : 960;
  final bytes = Uint8List(44 + size);
  final data = ByteData.sublistView(bytes);
  bytes.setRange(0, 4, 'RIFF'.codeUnits);
  data.setUint32(4, bytes.length - 8, Endian.little);
  bytes.setRange(8, 12, 'WAVE'.codeUnits);
  bytes.setRange(12, 16, 'fmt '.codeUnits);
  data.setUint32(16, 16, Endian.little);
  data.setUint16(20, 1, Endian.little);
  data.setUint16(22, 1, Endian.little);
  data.setUint32(24, 24000, Endian.little);
  data.setUint32(28, 48000, Endian.little);
  data.setUint16(32, 2, Endian.little);
  data.setUint16(34, 16, Endian.little);
  bytes.setRange(36, 40, 'data'.codeUnits);
  data.setUint32(40, size, Endian.little);
  if (voiced) {
    for (var i = 0; i < size ~/ 2; i++) {
      data.setInt16(
        44 + i * 2,
        (8000 * math.sin(2 * math.pi * i / 120)).round(),
        Endian.little,
      );
    }
  }
  await File(path).writeAsBytes(bytes);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('test/moss-lifecycle');
  late Directory directory;
  late _Player player;
  late MossTtsService service;
  late List<String> calls;
  Future<Object?> Function(MethodCall)? intercept;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('moss-lifecycle-');
    player = _Player();
    calls = [];
    intercept = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call.method);
          final replacement = intercept;
          if (replacement != null) {
            final result = await replacement(call);
            if (result != null) return result;
          }
          switch (call.method) {
            case 'probe':
              return true;
            case 'providers':
              return ['QNN_HTP'];
            case 'modelInfo':
              return {'bytes': 100};
            case 'initialize':
              return {'initialized': true};
            case 'synthesize':
              final path = (call.arguments as Map)['outputPath'] as String;
              await _writeWav(path, voiced: call.arguments['maxFrames'] == 18);
              return {'path': path, 'provider': 'QNN_HTP'};
            default:
              return null;
          }
        });
    service = MossTtsService.forTesting(
      player: player,
      channel: channel,
      directory: () async => directory,
    );
  });

  tearDown(() async {
    await service.stopSpeaking();
    service.dispose();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
    await directory.delete(recursive: true);
  });

  test('startup only probes and empty speech never loads a model', () async {
    await service.speak('   ');
    expect(calls, isEmpty);
    await service.initialize();
    expect(calls, isNot(contains('initialize')));
    expect(service.hardwareRuntimeAvailable, isTrue);
    expect(service.runtimeInitialized, isFalse);
  });

  test(
    'denying playback after synthesis removes the WAV without playing it',
    () async {
      final ready = Completer<void>();
      final permission = Completer<bool>();
      final speech = service.speakToCompletion(
        '可以听见吗？',
        beforePlayback: () {
          ready.complete();
          return permission.future;
        },
      );
      await ready.future;
      expect(calls, contains('synthesize'));
      expect(directory.listSync(), hasLength(1));
      expect(player.played, isEmpty);

      permission.complete(false);
      await speech;
      await _until(() => directory.listSync().isEmpty);
      expect(player.played, isEmpty);
      expect(service.generating, isFalse);
      expect(service.speaking, isFalse);
    },
  );

  test(
    'an imported recording uses its envelope, survives interruption and propagates decoder errors',
    () async {
      const recordings = MethodChannel('talk2u/recordings');
      final file = File('${directory.path}/my-audio');
      await _writeWav(file.path, voiced: true);
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        recordings,
        (call) async => {
          'path': file.path,
          'envelope': Uint8List.fromList(List.filled(60, 128)),
        },
      );
      addTearDown(() => messenger.setMockMethodCallHandler(recordings, null));
      const track = RecordedTrack('test', 'My song', 'My artist');
      player.position = const Duration(milliseconds: 80);
      for (final broken in [false, true]) {
        final playing = Completer<void>();
        final completion = service.singToCompletion(
          track,
          onStarted: playing.complete,
        );
        final done = expectLater(
          completion,
          broken ? throwsStateError : completes,
        );
        await playing.future;
        await _until(() => service.playbackAmplitude > 0);
        expect(service.playbackAmplitude, closeTo(128 / 255, .001));
        if (broken) {
          player.completed.addError(StateError('codec error'));
        } else {
          await service.stopSpeaking();
        }
        await done;
        expect(service.speaking, isFalse);
        expect(await file.exists(), isTrue);
      }
      expect(
        calls.where((s) => s == 'synthesize' || s == 'initialize'),
        isEmpty,
      );
    },
  );

  test(
    'lip sync follows advancing player positions and closes on a stall',
    () async {
      intercept = (call) async {
        if (call.method != 'synthesize') return null;
        final path = (call.arguments as Map)['outputPath'] as String;
        await _writeWav(path, voiced: true);
        final envelope = Float32List(25);
        envelope.fillRange(9, 22, 0.1);
        return {'path': path, 'provider': 'QNN_HTP', 'rmsEnvelope': envelope};
      };
      player.position = Duration.zero;
      final speech = service.speakToCompletion('试试对口型');
      await _until(() => player.positionReads >= 2);
      expect(service.playbackAmplitude, 0);
      expect(service.playbackProgress, 0);

      player.position = const Duration(milliseconds: 200);
      await _until(() => service.playbackAmplitude > 0);
      expect(service.playbackRms, closeTo(0.1, .001));
      final progress = service.playbackProgress;
      await _until(() => service.playbackAmplitude == 0);
      expect(service.playbackRms, 0);
      expect(service.playbackProgress, greaterThanOrEqualTo(progress));

      player.completed.add(null);
      await speech;
      final reads = player.positionReads;
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(player.positionReads, reads);
    },
  );

  test(
    'a position read from interrupted audio cannot hold the next mouth clock',
    () async {
      intercept = (call) async {
        if (call.method != 'synthesize') return null;
        final path = (call.arguments as Map)['outputPath'] as String;
        await _writeWav(path, voiced: true);
        return {
          'path': path,
          'provider': 'QNN_HTP',
          'rmsEnvelope': Float32List.fromList(List.filled(25, 0.1)),
        };
      };
      final oldPosition = player.positionGate = Completer<Duration?>();
      final first = service.speakToCompletion('第一段语音。');
      await _until(() => player.positionReads == 1);
      await service.stopSpeaking();
      await first;

      player.positionGate = null;
      player.position = const Duration(milliseconds: 200);
      final second = service.speakToCompletion('第二段语音。');
      await _until(() => service.playbackAmplitude > 0);
      final progress = service.playbackProgress;
      oldPosition.complete(const Duration(milliseconds: 500));
      await Future<void>.delayed(Duration.zero);
      expect(service.playbackProgress, closeTo(progress, 0.1));
      player.completed.add(null);
      await second;
      expect(service.playbackAmplitude, 0);
    },
  );

  test(
    'singing reuses the voice across scores and only replays matching audio',
    () async {
      Future<String> sing(SongScore score) async {
        final playing = Completer<void>();
        final completion = service.singToCompletion(
          score,
          onStarted: playing.complete,
        );
        await Future.any([playing.future, completion]);
        expect(playing.isCompleted, isTrue);
        final path = player.played.last;
        player.completed.add(null);
        await completion;
        return path;
      }

      final first = await sing(builtInSongs.first);
      final second = await sing(builtInSongs[1]);
      expect(await File(first).exists(), isFalse);
      expect(second, isNot(first));
      expect(await File(second).length(), 44 + 16320 * 48);
      expect(await sing(builtInSongs[1]), second);
      expect(calls.where((c) => c == 'synthesize'), hasLength(1));
      await service.trimAudioCache();
      expect(await File(second).exists(), isFalse);
      await sing(builtInSongs[1]);
      expect(calls.where((c) => c == 'synthesize'), hasLength(2));
      await service.selectVoice(
        MossTtsService.voices
            .firstWhere((v) => v.id != service.selectedVoice.id)
            .id,
      );
      await sing(builtInSongs[1]);
      expect(calls.where((c) => c == 'synthesize'), hasLength(3));
    },
  );

  test('cancel during model initialization cannot start synthesis', () async {
    final loading = Completer<Object?>();
    intercept = (call) async =>
        call.method == 'initialize' ? loading.future : null;
    final speech = service.speak('一段会在加载期间取消的语音');
    await _until(() => calls.contains('initialize'));
    await service.stopSpeaking();
    loading.complete({'initialized': true});
    await speech;
    expect(calls, isNot(contains('synthesize')));
    expect(player.played, isEmpty);
  });

  test(
    'concurrent speech shares native load and only latest synthesizes',
    () async {
      final loading = Completer<Object?>();
      intercept = (call) async =>
          call.method == 'initialize' ? loading.future : null;
      final first = service.speak('第一段');
      await _until(() => calls.contains('initialize'));
      final second = service.speak('第二段');
      await Future<void>.delayed(const Duration(milliseconds: 10));
      loading.complete({'initialized': true});
      await Future.wait([first, second]);
      expect(calls.where((value) => value == 'initialize'), hasLength(1));
      expect(calls.where((value) => value == 'synthesize'), hasLength(1));
      expect(player.played, hasLength(1));
    },
  );

  test(
    'cancel resolves utterance completion without waiting for native run',
    () async {
      final synthesis = Completer<Object?>();
      intercept = (call) async =>
          call.method == 'synthesize' ? synthesis.future : null;
      final speech = service.speakToCompletion('等待推理');
      await _until(() => calls.contains('synthesize'));
      await service.stopSpeaking();
      await speech;
      synthesis.completeError(PlatformException(code: 'moss_cancelled'));
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(service.speaking, isFalse);
      expect(service.generating, isFalse);
    },
  );

  test('old synthesis cleanup cannot remove current playback file', () async {
    final oldSynthesis = Completer<Object?>();
    String? oldPath;
    intercept = (call) async {
      if (call.method == 'synthesize' && oldPath == null) {
        oldPath = (call.arguments as Map)['outputPath'] as String;
        return oldSynthesis.future;
      }
      return null;
    };
    final first = service.speak('旧语音');
    await _until(() => oldPath != null);
    await service.speak('新语音');
    await first;
    final currentPath = player.played.single;
    await _writeWav(oldPath!);
    oldSynthesis.complete({'path': oldPath, 'provider': 'QNN_HTP'});
    await _until(() => !File(oldPath!).existsSync());
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(File(currentPath).existsSync(), isTrue);
    expect(service.speaking, isTrue);
  });

  test('stop waits for pending play then leaves no active speech', () async {
    player.playGate = Completer<void>();
    final speech = service.speakToCompletion('播放器还在打开文件');
    await _until(() => player.played.isNotEmpty);
    final stopping = service.stopSpeaking();
    player.playGate!.complete();
    await Future.wait([speech, stopping]);
    expect(service.speaking, isFalse);
    expect(service.playbackAmplitude, 0);
    expect(player.stops, 1); // Only the in-flight play needs a platform stop.
  });

  test('completion waits for this utterance playback event', () async {
    var done = false;
    final speech = service.speakToCompletion('完整播放').then((_) => done = true);
    await _until(() => service.speaking);
    expect(done, isFalse);
    player.completed.add(null);
    await speech;
    expect(done, isTrue);
  });

  test('speech can start on the first comma before a sentence ends', () async {
    final text = StreamController<String>();
    final speech = service.speakStream(text.stream, toCompletion: true);
    text.add('我在听，');
    await _until(() => player.played.isNotEmpty);
    await text.close();
    player.completed.add(null);
    await speech;
  });

  test('streaming starts the first sentence before the text closes', () async {
    final text = StreamController<String>();
    final speech = service.speakStream(text.stream, toCompletion: true);
    text.add('第一句已经完成。');
    await _until(() => player.played.isNotEmpty);
    expect(calls.where((value) => value == 'synthesize'), hasLength(1));
    expect(player.rates, [MossTtsService.speechPlaybackRate]);

    // The second sentence is still incomplete: it must not be synthesised yet.
    text.add('第二句还没有');
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(calls.where((value) => value == 'synthesize'), hasLength(1));

    text.add('结束。');
    await _until(
      () => calls.where((value) => value == 'synthesize').length == 2,
    );
    player.completed.add(null);
    await _until(() => player.played.length == 2);
    player.completed.add(null);
    await text.close();
    await speech;
    expect(service.speaking, isFalse);
    expect(service.generating, isFalse);
  });

  test('native importStarted moves the card out of the picker stage', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    await messenger.handlePlatformMessage(
      channel.name,
      channel.codec.encodeMethodCall(const MethodCall('importStarted')),
      (_) {},
    );
    expect(service.operation, MossOperation.importing);
    expect(service.lastError, isNull);
    expect(service.lastErrorCode, isNull);
  });
}
