import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:archive/archive_io.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:talk2u/src/l10n/app_strings.dart';
import 'package:talk2u/src/services/pcm_capture.dart';

@immutable
class SenseVoiceRecognition {
  final String text;
  final String language;
  final String emotion;
  final String event;

  const SenseVoiceRecognition({
    required this.text,
    required this.language,
    required this.emotion,
    required this.event,
  });

  factory SenseVoiceRecognition.fromMap(Map<dynamic, dynamic> value) =>
      SenseVoiceRecognition(
        text: value['text'] is String ? (value['text'] as String).trim() : '',
        language: value['language']?.toString() ?? '',
        emotion: value['emotion']?.toString() ?? '',
        event: value['event']?.toString() ?? '',
      );
}

class _SpeechAsset {
  final String fileName;
  final String url;
  final int size;
  final String sha256;

  const _SpeechAsset({
    required this.fileName,
    required this.url,
    required this.size,
    required this.sha256,
  });

  List<String> get downloadUrls => [
    url,
    'https://ghfast.top/$url',
    'https://gh-proxy.com/$url',
  ];
}

class _SenseVoicePackage {
  final String soc;
  final String directoryName;
  final _SpeechAsset asset;

  const _SenseVoicePackage({
    required this.soc,
    required this.directoryName,
    required this.asset,
  });
}

class SherpaSpeechService extends ChangeNotifier {
  SherpaSpeechService._();

  static final instance = SherpaSpeechService._();
  static const activeProvider = 'QNN_HTP (SM8750/SM8850 v81)';
  static const engineName = 'sherpa-onnx';
  static const engineLicense = 'Apache-2.0';
  static const asrModelName = 'SenseVoice 2024-07-17 INT8 (SM8750/SM8850 QNN)';
  static const _sampleRate = 16000;

  /// Ceiling for one utterance. The QNN window is 10 s and Kotlin transcribes
  /// longer audio window by window, so this only bounds memory.
  static const _maxAudioSeconds = 60;
  static const _maxPcmBytes = _sampleRate * _maxAudioSeconds * 2;
  static const _manifestName = 'talk2u-sensevoice-manifest.json';
  static const _runtimeChannel = MethodChannel('talk2u/sensevoice_qnn');
  static const _senseVoicePackages = <String, _SenseVoicePackage>{
    'SM8750': _SenseVoicePackage(
      soc: 'SM8750',
      directoryName:
          'sherpa-onnx-qnn-SM8750-binary-10-seconds-sense-voice-zh-en-ja-ko-yue-2024-07-17-int8',
      asset: _SpeechAsset(
        fileName:
            'sherpa-onnx-qnn-SM8750-binary-10-seconds-sense-voice-zh-en-ja-ko-yue-2024-07-17-int8.tar.bz2',
        url:
            'https://github.com/k2-fsa/sherpa-onnx/releases/download/asr-models-qnn-binary/'
            'sherpa-onnx-qnn-SM8750-binary-10-seconds-sense-voice-zh-en-ja-ko-yue-2024-07-17-int8.tar.bz2',
        size: 161983327,
        sha256:
            '1e9cbe0498c335b00c9c0f63dc683be7ed2b6cf0c5673df1f5c7715d6909936e',
      ),
    ),
    'SM8850': _SenseVoicePackage(
      soc: 'SM8850',
      directoryName:
          'sherpa-onnx-qnn-SM8850-binary-10-seconds-sense-voice-zh-en-ja-ko-yue-2024-07-17-int8',
      asset: _SpeechAsset(
        fileName:
            'sherpa-onnx-qnn-SM8850-binary-10-seconds-sense-voice-zh-en-ja-ko-yue-2024-07-17-int8.tar.bz2',
        url:
            'https://github.com/k2-fsa/sherpa-onnx/releases/download/asr-models-qnn-binary/'
            'sherpa-onnx-qnn-SM8850-binary-10-seconds-sense-voice-zh-en-ja-ko-yue-2024-07-17-int8.tar.bz2',
        size: 162023574,
        sha256:
            'ecbc1ffba39f8e23582b79a199d12e8455425a22ef7b6b18c535ce25fcff2d64',
      ),
    ),
  };

  final AudioRecorder _permissionRecorder = AudioRecorder();
  Future<bool> requestMicrophonePermission() =>
      _permissionRecorder.hasPermission();
  final StreamController<String> _recognitionController =
      StreamController<String>.broadcast();
  final StreamController<SenseVoiceRecognition> _recognitionDetailsController =
      StreamController<SenseVoiceRecognition>.broadcast();
  final StreamController<double> _energyController =
      StreamController<double>.broadcast();
  PcmCapture? _capture;
  StreamSubscription<Uint8List>? _recordingSubscription;
  Timer? _recordingTimeout;
  Future<void>? _initialization;
  Future<void>? _startOperation;
  Future<String?>? _stopOperation;
  BytesBuilder? _recordedAudio;
  HttpClientRequest? _downloadRequest;
  bool _runtimeLoaded = false;
  String? _deviceSoc;
  bool _cancelRequested = false;
  bool _speechDetected = false;
  bool _vadStopping = false;
  int _voicedMilliseconds = 0;
  int _silenceMilliseconds = 0;
  double _noiseFloor = 0.004;

  bool initialized = false;
  bool asrReady = false;
  bool downloading = false;
  bool extracting = false;
  bool listening = false;
  bool recognizing = false;

  /// True unless a recognition attempt failed. The QNN link is checked at build
  /// time and at load time; this flag only tracks whether the last attempt worked.
  bool hardwareAccelerationVerified = false;
  int downloadedBytes = 0;
  int totalDownloadBytes = 0;

  /// True while an ASR archive is being transferred; ZIP import is separate.
  bool asrDownloading = false;
  String? lastError;

  /// Stable failure code; settings maps it to localized text via ARB.
  String? lastErrorCode;
  SenseVoiceRecognition? lastRecognition;

  void _setLastError(String? code, String? message) {
    lastErrorCode = code;
    lastError = message;
  }

  /// How many ten-second QNN windows the last utterance needed, and how long it
  /// was. Both come from the native side, so a truncated request is visible
  /// instead of being guessed at.
  int lastWindowCount = 0;
  double lastAudioSeconds = 0;

  bool get supported => !kIsWeb && Platform.isAndroid;
  double get downloadProgress => totalDownloadBytes <= 0
      ? 0
      : (downloadedBytes / totalDownloadBytes).clamp(0, 1);
  Stream<String> get recognitionResults => _recognitionController.stream;
  Stream<SenseVoiceRecognition> get recognitionDetails =>
      _recognitionDetailsController.stream;

  /// Per-frame RMS of the active capture, published while listening so the turn
  /// taking gate can reason about echo without owning the microphone.
  Stream<double> get frameEnergies => _energyController.stream;

  AudioCaptureCapabilities captureCapabilities =
      const AudioCaptureCapabilities();

  bool get echoCancellationVerified =>
      captureCapabilities.hardwareEchoCancellation;

  String get captureSource => captureCapabilities.source;

  Future<Directory> _rootDirectory() async {
    final support = await getApplicationSupportDirectory();
    final root = Directory(
      '${support.path}${Platform.pathSeparator}sherpa-speech',
    );
    if (!await root.exists()) await root.create(recursive: true);
    return root;
  }

  _SenseVoicePackage get _asrPackage {
    final value = _senseVoicePackages[_deviceSoc];
    if (value == null) {
      throw UnsupportedError(
        'SenseVoice QNN requires SM8750 or SM8850 HTP v81; '
        'detected ${_deviceSoc ?? 'unknown SoC'}',
      );
    }
    return value;
  }

  Future<Directory> _asrDirectory() async => Directory(
    '${(await _rootDirectory()).path}${Platform.pathSeparator}'
    '${_asrPackage.directoryName}',
  );

  Future<void> initialize() {
    if (initialized || !supported) {
      initialized = true;
      return Future.value();
    }
    return _initialization ??= _initialize().whenComplete(
      () => _initialization = null,
    );
  }

  Future<void> _initialize() async {
    try {
      final capabilities = await _runtimeChannel
          .invokeMapMethod<Object?, Object?>('capabilities');
      _deviceSoc = capabilities?['soc']?.toString().trim().toUpperCase();
      _asrPackage;
      asrReady = await _validateAsr();
      await _deleteRemovedTtsAssets();
      lastError = null;
      lastErrorCode = null;
    } catch (error) {
      _setLastError(
        'sensevoice_capabilities_failed',
        AppStrings.current.senseVoiceCheckFailed('$error'),
      );
    } finally {
      initialized = true;
      notifyListeners();
    }
  }

  Future<bool> _validateAsr() async {
    final package = _asrPackage;
    final directory = await _asrDirectory();
    final model = File('${directory.path}${Platform.pathSeparator}model.bin');
    final tokens = File('${directory.path}${Platform.pathSeparator}tokens.txt');
    final manifest = File(
      '${directory.path}${Platform.pathSeparator}$_manifestName',
    );
    if (!await model.exists() ||
        !await tokens.exists() ||
        !await manifest.exists()) {
      return false;
    }
    final value = jsonDecode(await manifest.readAsString());
    if (value is! Map<String, dynamic>) return false;
    final modelDigest = value['modelSha256'];
    final tokensDigest = value['tokensSha256'];
    if (value['schemaVersion'] != 1 ||
        value['packageId'] != package.directoryName ||
        value['archiveSha256'] != package.asset.sha256 ||
        value['targetSoc'] != package.soc ||
        value['htpArchitecture'] != 'v81' ||
        value['modelBytes'] != await model.length() ||
        value['tokensBytes'] != await tokens.length() ||
        modelDigest is! String ||
        tokensDigest is! String ||
        !RegExp(r'^[0-9a-f]{64}$').hasMatch(modelDigest) ||
        !RegExp(r'^[0-9a-f]{64}$').hasMatch(tokensDigest)) {
      return false;
    }
    // Hashing the entire recognizer on the UI isolate competes with avatar
    // animation and audio callbacks. Only transfer the paths and digests.
    return _verifyDigests(model.path, tokens.path, modelDigest, tokensDigest);
  }

  static Future<bool> _verifyDigests(
    String model,
    String tokens,
    String modelDigest,
    String tokensDigest,
  ) => Isolate.run(() async {
    final actual = await sha256.bind(File(model).openRead()).first;
    if (actual.toString() != modelDigest) return false;
    return (await sha256.bind(File(tokens).openRead()).first).toString() ==
        tokensDigest;
  });

  Future<void> _deleteRemovedTtsAssets() async {
    final root = await _rootDirectory();
    final targets = <FileSystemEntity>[
      Directory(
        '${root.path}${Platform.pathSeparator}kokoro-int8-multi-lang-v1_1',
      ),
      File(
        '${root.path}${Platform.pathSeparator}kokoro-int8-multi-lang-v1_1.tar.bz2',
      ),
      File(
        '${root.path}${Platform.pathSeparator}kokoro-int8-multi-lang-v1_1.tar.bz2.part',
      ),
      File('${root.path}${Platform.pathSeparator}tts-preferences.json'),
      Directory('${root.path}${Platform.pathSeparator}matcha-icefall-zh-en'),
      File('${root.path}${Platform.pathSeparator}vocos-16khz-univ.onnx'),
    ];
    for (final target in targets) {
      if (await target.exists()) await target.delete(recursive: true);
    }
  }

  Future<void> downloadAsr() async {
    if (!supported) {
      throw UnsupportedError(AppStrings.current.senseVoiceUnsupported);
    }
    if (downloading || extracting) return;
    final package = _asrPackage;
    await _downloadAndInstallArchive(
      package.asset,
      expectedDirectoryName: package.directoryName,
    );
    if (_cancelRequested) return;
    asrReady = await _validateAsr();
    if (!asrReady) {
      throw FormatException(AppStrings.current.senseVoiceModelIncomplete);
    }
    notifyListeners();
  }

  /// Import SenseVoice model from a local ZIP file
  /// (e.g., sherpa-onnx-qnn-SM8850.zip placed on the device).
  Future<void> importAsrFromZip() async {
    if (!supported) {
      throw UnsupportedError(AppStrings.current.senseVoiceUnsupported);
    }
    if (downloading || extracting) return;
    downloading = true;
    lastError = null;
    lastErrorCode = null;
    notifyListeners();
    try {
      final result = await _runtimeChannel.invokeMethod<bool>('importZip');
      if (result != true) {
        throw FormatException(AppStrings.current.senseVoiceImportIncomplete);
      }
      await initialize();
      asrReady = await _validateAsr();
      if (!asrReady) {
        throw FormatException(AppStrings.current.senseVoiceModelIncomplete);
      }
    } on PlatformException catch (error) {
      if (error.code != 'sherpa_import_cancelled') {
        lastError = error.message ?? error.code;
        lastErrorCode = error.code;
        rethrow;
      }
    } finally {
      downloading = false;
      notifyListeners();
    }
  }

  Future<File> _downloadAsset(_SpeechAsset asset) async {
    final root = await _rootDirectory();
    final destination = File(
      '${root.path}${Platform.pathSeparator}${asset.fileName}',
    );
    final partial = File('${destination.path}.part');
    downloading = true;
    asrDownloading = true;
    _cancelRequested = false;
    downloadedBytes = 0;
    totalDownloadBytes = asset.size;
    lastError = null;
    lastErrorCode = null;
    notifyListeners();
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 20);
    IOSink? sink;
    try {
      Object? lastFailure;
      for (
        var sourceIndex = 0;
        sourceIndex < asset.downloadUrls.length;
        sourceIndex++
      ) {
        try {
          var existingBytes = await partial.exists()
              ? await partial.length()
              : 0;
          if (existingBytes > asset.size) {
            await partial.delete();
            existingBytes = 0;
          }
          if (existingBytes == asset.size) {
            final digest = await sha256.bind(partial.openRead()).first;
            if (digest.toString() == asset.sha256) {
              if (await destination.exists()) await destination.delete();
              return await partial.rename(destination.path);
            }
            await partial.delete();
            existingBytes = 0;
          }
          downloadedBytes = existingBytes;
          notifyListeners();
          final request = await client
              .getUrl(Uri.parse(asset.downloadUrls[sourceIndex]))
              .timeout(const Duration(seconds: 20));
          _downloadRequest = request;
          request.headers.set(HttpHeaders.userAgentHeader, 'Talk2U/1.0');
          if (existingBytes > 0) {
            request.headers.set(
              HttpHeaders.rangeHeader,
              'bytes=$existingBytes-',
            );
          }
          final response = await request.close().timeout(
            const Duration(seconds: 30),
          );
          var append = false;
          if (existingBytes > 0 &&
              response.statusCode == HttpStatus.partialContent) {
            final contentRange = response.headers.value(
              HttpHeaders.contentRangeHeader,
            );
            if (contentRange == null ||
                !contentRange.startsWith('bytes $existingBytes-')) {
              await response.drain<void>();
              throw HttpException(AppStrings.current.voiceDownloadRangeInvalid);
            }
            append = true;
          } else if (response.statusCode == HttpStatus.ok) {
            if (existingBytes > 0 && await partial.exists()) {
              await partial.delete();
            }
            downloadedBytes = 0;
          } else {
            await response.drain<void>();
            throw HttpException(
              AppStrings.current.voiceDownloadHttp(response.statusCode),
            );
          }
          sink = partial.openWrite(
            mode: append ? FileMode.append : FileMode.write,
          );
          var lastNotification = DateTime.now();
          await for (final chunk in response.timeout(
            const Duration(seconds: 30),
          )) {
            sink.add(chunk);
            downloadedBytes += chunk.length;
            final now = DateTime.now();
            if (now.difference(lastNotification).inMilliseconds >= 200) {
              lastNotification = now;
              notifyListeners();
            }
          }
          await sink.flush();
          await sink.close();
          sink = null;
          if (await partial.length() != asset.size) {
            throw HttpException(AppStrings.current.voiceDownloadTruncated);
          }
          final digest = await sha256.bind(partial.openRead()).first;
          if (digest.toString() != asset.sha256) {
            await partial.delete();
            throw FormatException(
              AppStrings.current.voiceDownloadChecksumFailed,
            );
          }
          if (await destination.exists()) await destination.delete();
          return await partial.rename(destination.path);
        } catch (error) {
          lastFailure = error;
          await sink?.close();
          sink = null;
          _downloadRequest = null;
          if (await partial.exists() && await partial.length() > asset.size) {
            await partial.delete();
          }
          if (_cancelRequested) {
            if (await partial.exists()) await partial.delete();
            throw const _SpeechDownloadCancelled();
          }
        }
      }
      if (lastFailure != null) {
        Error.throwWithStackTrace(lastFailure, StackTrace.current);
      }
      throw HttpException(AppStrings.current.voiceDownloadSourcesUnavailable);
    } catch (error) {
      if (_cancelRequested) {
        lastError = null;
        lastErrorCode = null;
      } else {
        _setLastError('sensevoice_download_failed', error.toString());
      }
      if (_cancelRequested && await partial.exists()) await partial.delete();
      if (!_cancelRequested) rethrow;
      throw const _SpeechDownloadCancelled();
    } finally {
      await sink?.close();
      _downloadRequest = null;
      client.close(force: true);
      downloading = false;
      asrDownloading = false;
      notifyListeners();
    }
  }

  Future<void> _downloadAndInstallArchive(
    _SpeechAsset asset, {
    required String expectedDirectoryName,
  }) async {
    try {
      final archive = await _downloadAsset(asset);
      final root = await _rootDirectory();
      final staging = Directory(
        '${root.path}${Platform.pathSeparator}.$expectedDirectoryName-installing',
      );
      if (await staging.exists()) await staging.delete(recursive: true);
      await staging.create(recursive: true);
      extracting = true;
      notifyListeners();
      try {
        await Isolate.run(() => extractFileToDisk(archive.path, staging.path));
        final extracted = Directory(
          '${staging.path}${Platform.pathSeparator}$expectedDirectoryName',
        );
        if (!await extracted.exists()) {
          throw FormatException(AppStrings.current.voiceArchiveDirInvalid);
        }
        final model = File(
          '${extracted.path}${Platform.pathSeparator}model.bin',
        );
        final tokens = File(
          '${extracted.path}${Platform.pathSeparator}tokens.txt',
        );
        if (!await model.exists() || !await tokens.exists()) {
          throw FormatException(AppStrings.current.senseVoiceContextIncomplete);
        }
        final modelDigest = await sha256.bind(model.openRead()).first;
        final tokensDigest = await sha256.bind(tokens.openRead()).first;
        final package = _asrPackage;
        await File(
          '${extracted.path}${Platform.pathSeparator}$_manifestName',
        ).writeAsString(
          const JsonEncoder.withIndent('  ').convert({
            'schemaVersion': 1,
            'packageId': package.directoryName,
            'archiveSha256': package.asset.sha256,
            'targetSoc': package.soc,
            'htpArchitecture': 'v81',
            'maxAudioSeconds': 10,
            'modelBytes': await model.length(),
            'tokensBytes': await tokens.length(),
            'modelSha256': modelDigest.toString(),
            'tokensSha256': tokensDigest.toString(),
          }),
          flush: true,
        );
        final destination = Directory(
          '${root.path}${Platform.pathSeparator}$expectedDirectoryName',
        );
        if (await destination.exists()) {
          await destination.delete(recursive: true);
        }
        await extracted.rename(destination.path);
      } finally {
        extracting = false;
        if (await staging.exists()) await staging.delete(recursive: true);
        if (await archive.exists()) await archive.delete();
        notifyListeners();
      }
    } on _SpeechDownloadCancelled {
      return;
    }
  }

  void cancelDownload() {
    _cancelRequested = true;
    _downloadRequest?.abort(
      HttpException(AppStrings.current.voiceDownloadCancelled),
    );
  }

  Future<void> deleteAsr() async {
    if (listening || recognizing) {
      throw StateError(AppStrings.current.speechStopFirst);
    }
    await _releaseRuntime();
    final directory = await _asrDirectory();
    if (await directory.exists()) await directory.delete(recursive: true);
    asrReady = false;
    notifyListeners();
  }

  Future<void> startListening() {
    final activeStart = _startOperation;
    if (activeStart != null) return activeStart;
    if (listening || recognizing || _stopOperation != null) {
      return Future.value();
    }
    listening = true;
    lastError = null;
    lastErrorCode = null;
    notifyListeners();
    final operation = _startListeningOnce();
    _startOperation = operation;
    return operation.whenComplete(() {
      if (identical(_startOperation, operation)) _startOperation = null;
    });
  }

  Future<void> _startListeningOnce() async {
    try {
      await initialize();
      if (!asrReady) {
        throw StateError(AppStrings.current.senseVoiceNotInstalled);
      }
      if (!await _permissionRecorder.hasPermission()) {
        throw StateError(AppStrings.current.micPermissionDenied);
      }
      _recordedAudio = BytesBuilder(copy: false);
      _speechDetected = false;
      _vadStopping = false;
      _voicedMilliseconds = 0;
      _silenceMilliseconds = 0;
      _noiseFloor = 0.003;
      final capture = await _openCapture();
      _capture = capture;
      _recordingSubscription = capture.frames.listen(
        (chunk) {
          final recorded = _recordedAudio;
          if (recorded == null || _vadStopping) return;
          final remaining = _maxPcmBytes - recorded.length;
          if (remaining <= 0) {
            _vadStopping = true;
            _stopListeningInBackground();
            return;
          }
          final acceptedLength = math.min(chunk.length, remaining) & ~1;
          if (acceptedLength > 0) {
            final accepted = acceptedLength == chunk.length
                ? chunk
                : Uint8List.sublistView(chunk, 0, acceptedLength);
            recorded.add(accepted);
            _updateVoiceActivity(accepted);
          }
          if (recorded.length >= _maxPcmBytes && !_vadStopping) {
            _vadStopping = true;
            _stopListeningInBackground();
          }
        },
        onError: (Object error) {
          lastError = error.toString();
          lastErrorCode = 'sensevoice_recognition_failed';
          if (listening) {
            unawaited(stopListening().catchError((_) => null));
          } else {
            notifyListeners();
          }
        },
        cancelOnError: true,
      );
      if (listening) {
        _recordingTimeout = Timer(
          const Duration(seconds: _maxAudioSeconds),
          _stopListeningInBackground,
        );
      }
    } catch (error) {
      listening = false;
      _vadStopping = false;
      _recordedAudio = null;
      await _capture?.stop();
      _capture = null;
      _setLastError('sensevoice_recognition_failed', error.toString());
      notifyListeners();
      rethrow;
    }
  }

  /// Prefers the echo-cancelled capture path and falls back to a plain
  /// microphone when the platform refuses to attach a canceller. The reported
  /// capabilities are what the call layer uses to decide whether it may keep
  /// listening during playback.
  Future<PcmCapture> _openCapture() async {
    if (supported) {
      final probe = await FullDuplexPcmCapture.probe();
      if (probe.echoCancellerAvailable) {
        final capture = FullDuplexPcmCapture();
        final capabilities = await capture.start();
        if (capabilities.available) {
          captureCapabilities = capabilities;
          return capture;
        }
        await capture.dispose();
      }
    }
    final capture = RecorderPcmCapture();
    captureCapabilities = await capture.start();
    return capture;
  }

  static double frameRms(Uint8List chunk) {
    final sampleCount = chunk.length ~/ 2;
    if (sampleCount == 0) return 0;
    final data = ByteData.sublistView(chunk, 0, sampleCount * 2);
    var energy = 0.0;
    for (var index = 0; index < sampleCount; index++) {
      final sample = data.getInt16(index * 2, Endian.little) / 32768.0;
      energy += sample * sample;
    }
    return math.sqrt(energy / sampleCount);
  }

  void _updateVoiceActivity(Uint8List chunk) {
    final sampleCount = chunk.length ~/ 2;
    if (sampleCount == 0 || _vadStopping) return;
    final rms = frameRms(chunk);
    if (_energyController.hasListener) _energyController.add(rms);
    final duration = (sampleCount * 1000 / _sampleRate)
        .round()
        .clamp(1, 1000)
        .toInt();
    // The capture source is VOICE_COMMUNICATION and this device reports
    // `AutomaticGainControl.enabled = false`, so speech arrives quieter than a
    // plain MIC source would deliver it. A fixed 0.012 floor sat above normal
    // speech here, which meant the VAD never armed and a call could not start by
    // voice at all. The floor stays above room tone but no longer above speech.
    final threshold = math.max(0.006, _noiseFloor * 2.8);
    if (!_speechDetected && rms < threshold) {
      _noiseFloor = (_noiseFloor * 0.96 + rms * 0.04)
          .clamp(0.001, 0.02)
          .toDouble();
    }
    if (rms >= threshold) {
      _voicedMilliseconds += duration;
      _silenceMilliseconds = 0;
      if (_voicedMilliseconds >= 120) _speechDetected = true;
      return;
    }
    if (!_speechDetected) {
      _voicedMilliseconds = 0;
      return;
    }
    _silenceMilliseconds += duration;
    if (_silenceMilliseconds >= 850) {
      _vadStopping = true;
      _stopListeningInBackground();
    }
  }

  void _stopListeningInBackground() {
    unawaited(
      stopListening().catchError((Object error) {
        _setLastError('sensevoice_recording_failed', error.toString());
        notifyListeners();
        return null;
      }),
    );
  }

  Future<String?> stopListening() {
    final activeStop = _stopOperation;
    if (activeStop != null) return activeStop;
    if (!listening) return Future.value(null);
    listening = false;
    _vadStopping = true;
    _recordingTimeout?.cancel();
    _recordingTimeout = null;
    notifyListeners();
    final operation = _stopListeningOnce(_startOperation);
    _stopOperation = operation;
    return operation.whenComplete(() {
      if (identical(_stopOperation, operation)) _stopOperation = null;
    });
  }

  Future<String?> _stopListeningOnce(Future<void>? pendingStart) async {
    if (pendingStart != null) {
      try {
        await pendingStart;
      } catch (_) {
        return null;
      }
    }
    Object? recorderError;
    try {
      await _capture?.stop();
    } catch (error) {
      recorderError = error;
    } finally {
      final capture = _capture;
      _capture = null;
      unawaited(capture?.dispose() ?? Future<void>.value());
      await _recordingSubscription?.cancel();
      _recordingSubscription = null;
      _vadStopping = false;
    }
    final recordedBytes = _recordedAudio?.takeBytes() ?? Uint8List(0);
    _recordedAudio = null;
    if (recorderError != null) {
      _setLastError('sensevoice_recording_failed', recorderError.toString());
      notifyListeners();
      throw StateError(AppStrings.current.micStopFailed('$recorderError'));
    }
    if (recordedBytes.isEmpty || !_speechDetected) {
      notifyListeners();
      return null;
    }
    // The capture path already stops at `_maxPcmBytes`; cutting again here
    // silently discarded the end of a long sentence.
    final bytes = recordedBytes;
    recognizing = true;
    notifyListeners();
    try {
      final directory = await _asrDirectory();
      if (!_runtimeLoaded) {
        await _runtimeChannel.invokeMethod<void>('load', {
          'modelRoot': directory.path,
        });
        _runtimeLoaded = true;
      }
      final value = await _runtimeChannel.invokeMapMethod<dynamic, dynamic>(
        'recognize',
        {'modelRoot': directory.path, 'pcm16le': bytes},
      );
      if (value == null) {
        throw StateError(AppStrings.current.senseVoiceNoResult);
      }
      final recognition = SenseVoiceRecognition.fromMap(value);
      // The QNN build is verified at build time (the AAR check in
      // app/build.gradle.kts refuses a JNI without the QNN interface) and the
      // runtime refuses to load unless QNN HTP v81 is ready. What is left to
      // report is what the recognizer actually did with this audio.
      lastWindowCount = (value['windows'] as num?)?.toInt() ?? 0;
      hardwareAccelerationVerified = lastWindowCount > 0;
      lastAudioSeconds = (value['audioSeconds'] as num?)?.toDouble() ?? 0;
      lastRecognition = recognition;
      _recognitionDetailsController.add(recognition);
      if (!hardwareAccelerationVerified ||
          lastAudioSeconds <= 0 ||
          recognition.text.isEmpty) {
        return null;
      }
      _recognitionController.add(recognition.text);
      return recognition.text;
    } catch (error) {
      hardwareAccelerationVerified = false;
      _setLastError('sensevoice_recognition_failed', error.toString());
      rethrow;
    } finally {
      // The recognizer stays loaded: releasing it here made every turn pay for a
      // full model + QNN context reload, which is what broke consecutive turns.
      recognizing = false;
      notifyListeners();
    }
  }

  Future<void> _releaseRuntime() async {
    if (!_runtimeLoaded) return;
    _runtimeLoaded = false;
    try {
      await _runtimeChannel.invokeMethod<void>('release');
    } catch (_) {}
  }

  @override
  void dispose() {
    _recordingTimeout?.cancel();
    unawaited(_capture?.dispose() ?? Future<void>.value());
    _capture = null;
    _recordingSubscription?.cancel();
    unawaited(_releaseRuntime());
    _recognitionController.close();
    _recognitionDetailsController.close();
    _energyController.close();
    _permissionRecorder.dispose();
    super.dispose();
  }
}

class _SpeechDownloadCancelled implements Exception {
  const _SpeechDownloadCancelled();
}
