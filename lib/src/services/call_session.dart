import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:talk2u/src/services/companion_agent.dart';
import 'package:talk2u/src/services/turn_taking.dart';
import 'package:talk2u/src/services/companion_behavior.dart';

enum CallPhase { idle, listening, thinking, speaking, halted }

abstract interface class CallSpeechPort {
  bool get listening;
  bool get speaking;
  bool get generating;
  double get playbackRms;
  bool get echoCancellationVerified;
  String get captureSource;
  Stream<String> get transcripts;
  Stream<double> get frameEnergies;
  Future<void> initialize();
  Future<void> startListening();
  Future<void> stopListening();
  Future<void> speak(String text);

  /// Resolves only after the utterance has finished playing.
  Future<void> speakToCompletion(String text);
  Future<void> stopSpeaking();
}

/// One live TTS sink for an assistant reply that is still being generated.
///
/// The call state machine feeds raw model deltas through [append] and closes
/// the reply with [finish]. [finish] resolves after the final audio chunk has
/// played, so the microphone is only reopened when the voice is actually done.
abstract interface class StreamingReplySpeech {
  void append(String text);
  Future<void> finish(String fullReply);
  Future<void> cancel();
}

/// Optional capability implemented by [CallSpeechPort] implementations that
/// can synthesise while the model is still generating.
abstract interface class StreamingCallSpeechPort {
  StreamingReplySpeech beginStreamingSpeech();
}

abstract interface class DiscardableCallCapture {
  Future<void> discardCapture();
}

abstract interface class ContinuousCallCapture {
  bool get pendingSpeech;
  Stream<Object> get captureErrors;
  Future<void> startContinuousListening();
}

abstract interface class PlaybackControlledCallSpeech {
  Future<void> speakWhenReady(
    String text,
    Future<bool> Function() beforePlayback,
  );
}

/// Owns the listen → generate → speak cycle. Acoustic interruption is enabled
/// only after the running capture source confirms its hardware echo canceller.
class CallSession extends ChangeNotifier {
  CallSession({
    required CallSpeechPort port,
    required Future<void> Function(String text) onSend,
    required Future<void> Function() onStopGeneration,
    this.onTypedSend,
    this.onPerformance,
    this.resolveTool,
    ReferenceAnchoredEchoGate? gate,
    this.settleDelay = const Duration(milliseconds: 320),
    this.maximumTurnMilliseconds = 120000,
  }) : _port = port,
       _onSend = onSend,
       _onStopGeneration = onStopGeneration,
       _gate = gate ?? ReferenceAnchoredEchoGate();

  final CallSpeechPort _port;
  final Future<void> Function(String text) _onSend;
  final Future<void> Function(String text)? onTypedSend;
  final Future<void> Function() _onStopGeneration;
  final Future<void> Function(CompanionPerformance)? onPerformance;
  String? _performanceRequestText;
  String? get performanceRequestText => _performanceRequestText;
  final Future<CompanionPerformance?> Function(String)? resolveTool;
  final ReferenceAnchoredEchoGate _gate;
  final Duration settleDelay;
  final int maximumTurnMilliseconds;

  CallPhase _phase = CallPhase.idle;
  StreamSubscription<String>? _transcriptSubscription;
  StreamSubscription<double>? _energySubscription;
  StreamSubscription<Object>? _captureErrorSubscription;
  Timer? _turnTimeout;
  Timer? _captureWatchdog;
  Timer? _observationEndpoint;
  final _observationSegments = <String>[];
  int _captureRetryAt = 0, _captureFailureCount = 0, _lastCaptureFailureAt = 0;
  Future<void>? _startOperation;
  Future<void>? _stopOperation;
  Future<void>? _interruptOperation;
  Future<void>? _openingCapture;
  bool _microphonePaused = false;
  bool _holdCaptureForPlayback = false;
  bool _waitingForFirstUtterance = false;
  bool _voiceInterruptions = false;
  bool _observation = false;
  ContinuousCallCapture? get _continuousCapture {
    final Object port = _port;
    return _observation && port is ContinuousCallCapture ? port : null;
  }

  bool get _interruptibleThinking => _observation || acousticBargeIn;
  bool get observationInputPending =>
      _observationSegments.isNotEmpty ||
      _continuousCapture?.pendingSpeech == true;
  bool get _canHearInterruption =>
      _phase == CallPhase.thinking ? _interruptibleThinking : acousticBargeIn;
  int? _acousticInterrupt;
  String? _pendingTranscript;
  bool _acceptResponses = false;
  bool _disposed = false;
  int _generation = 0;
  bool _busy = false;
  String? _lastError;
  int _bargeInCount = 0;
  DateTime? _dispatchGraceUntil;
  StreamingReplySpeech? _streamingSpeech;
  Future<void>? _streamingCompletion;
  int _voiceActivity = 0;
  final _clock = Stopwatch()..start();
  int _lastVoiceAt = -2000;
  int get voiceActivity => _voiceActivity;
  bool get canOfferObservation =>
      _phase == CallPhase.listening &&
      !_busy &&
      !_microphonePaused &&
      _port.listening &&
      !observationInputPending &&
      _clock.elapsedMilliseconds - _lastVoiceAt > 1500;
  bool get canVoiceObservation =>
      _openingCapture == null && _port.listening && acousticBargeIn;

  Future<void> speakObservation(String line) async {
    if (!canOfferObservation || !canVoiceObservation) return;
    _acceptResponses = true;
    _dispatchGraceUntil = null;
    await onResponseCompleted(line);
  }

  CallPhase get phase => _phase;
  bool get active => _phase != CallPhase.idle && _phase != CallPhase.halted;
  bool get runningOrStarting =>
      active || _startOperation != null || _stopOperation != null;
  bool get isBusy => _busy;
  bool get canSpeakOpening =>
      _waitingForFirstUtterance &&
      _phase == CallPhase.listening &&
      !_microphonePaused;

  Future<void> speakOpening(String line) async {
    if (!canSpeakOpening) return;
    _waitingForFirstUtterance = false;
    _holdCaptureForPlayback = true;
    await onResponseCompleted(line);
  }

  String? get lastError => _lastError;
  int get bargeInCount => _bargeInCount;
  // An opening line precedes this call's echo check. A song can also be
  // transcribed as speech even with AEC. Both remain interruptible by touch.
  bool get acousticBargeIn =>
      _voiceInterruptions &&
      !_holdCaptureForPlayback &&
      _port.echoCancellationVerified;
  String get captureSource => _port.captureSource;
  bool _current(int generation) => !_disposed && generation == _generation;

  Future<void> start({
    String? openingLine,
    bool voiceInterruptions = false,
    bool observation = false,
  }) async {
    if (_disposed) return;
    final stopping = _stopOperation;
    if (stopping != null) await stopping;
    if (_disposed) return;
    final starting = _startOperation;
    if (starting != null) return starting;
    if (active) return;
    _voiceInterruptions = voiceInterruptions;
    _observation = observation;
    final operation = _start(openingLine);
    _startOperation = operation;
    try {
      await operation;
    } finally {
      if (identical(_startOperation, operation)) _startOperation = null;
    }
  }

  Future<void> _start(String? openingLine) async {
    final generation = ++_generation;
    _lastError = null;
    _microphonePaused = false;
    _acceptResponses = true;
    _waitingForFirstUtterance = openingLine == null;
    _dispatchGraceUntil = null;
    _captureRetryAt = _captureFailureCount = _lastCaptureFailureAt = 0;
    try {
      await _port.initialize();
      if (!_current(generation)) return;
      _gate.reset();
      _transcriptSubscription ??= _port.transcripts.listen(_handleTranscript);
      // Capabilities become authoritative only after capture has opened.
      _energySubscription ??= _port.frameEnergies.listen(_handleFrameEnergy);
      _captureErrorSubscription ??= _continuousCapture?.captureErrors.listen(
        _handleCaptureError,
      );
      _setPhase(CallPhase.listening);
      _captureWatchdog?.cancel();
      // VAD can finish with silence or rejected echo, producing no transcript.
      // Reopen capture after recognition settles, including between replies.
      _captureWatchdog = Timer.periodic(const Duration(milliseconds: 400), (_) {
        if (_microphonePaused || _interruptOperation != null || !active) return;
        if (_phase != CallPhase.listening && !_canHearInterruption) return;
        unawaited(_ensureCapture(_generation));
      });
      if (openingLine == null) {
        await _ensureCapture(generation);
      } else {
        _holdCaptureForPlayback = true;
        await onResponseCompleted(openingLine);
      }
    } catch (error) {
      if (_current(generation)) _fail(error);
    }
  }

  Future<void> stop() {
    final stopping = _stopOperation;
    if (stopping != null) return stopping;
    final operation = _stop();
    _stopOperation = operation;
    return operation.whenComplete(() {
      if (identical(_stopOperation, operation)) _stopOperation = null;
    });
  }

  Future<void> _stop() async {
    _generation++;
    _acousticInterrupt = null;
    _pendingTranscript = null;
    _holdCaptureForPlayback = false;
    _acceptResponses = false;
    _turnTimeout?.cancel();
    _captureWatchdog?.cancel();
    _clearObservationEndpoint();
    _busy = false;
    _setPhase(CallPhase.idle);
    final Object capture = _port;
    final discard = capture is DiscardableCallCapture
        ? capture.discardCapture().catchError((Object _) {})
        : null;
    await _transcriptSubscription?.cancel();
    await _energySubscription?.cancel();
    await _captureErrorSubscription?.cancel();
    _transcriptSubscription = null;
    _energySubscription = null;
    _captureErrorSubscription = null;
    _gate.reset();
    await _cancelStreamingSpeech();
    await Future.wait([
      _port.stopSpeaking().catchError((Object _) {}),
      _onStopGeneration().catchError((Object _) {}),
    ]);
    await _startOperation;
    try {
      if (discard == null) {
        await _port.stopListening();
      } else {
        await discard;
      }
    } on Object catch (_) {}
  }

  Future<void> toggleMicrophone() async {
    if (!active) {
      await start();
      return;
    }
    if (_port.listening && !_port.speaking) {
      _microphonePaused = true;
      await _port.stopListening();
      return;
    }
    await interrupt();
  }

  Future<void> interrupt() {
    if (!active || _disposed) return Future.value();
    final pending = _interruptOperation;
    if (pending != null) return pending;
    final operation = _interrupt();
    _interruptOperation = operation;
    return operation.whenComplete(() {
      if (identical(_interruptOperation, operation)) _interruptOperation = null;
    });
  }

  Future<void> _interrupt() async {
    _waitingForFirstUtterance = false;
    final generation = ++_generation;
    final drain = _phase == CallPhase.speaking && !acousticBargeIn;
    _acceptResponses = false;
    _turnTimeout?.cancel();
    _gate.reset();
    _dispatchGraceUntil = null;
    _clearObservationEndpoint();
    _microphonePaused = false;
    await _cancelStreamingSpeech();
    try {
      await _port.stopSpeaking();
    } on Object catch (error) {
      if (_current(generation)) _lastError = error.toString();
    }
    if (!_current(generation)) return;
    try {
      await _onStopGeneration();
    } on Object catch (error) {
      if (_current(generation)) _lastError = error.toString();
    }
    if (drain) await Future<void>.delayed(settleDelay);
    if (_current(generation)) await _listen();
  }

  /// Feeds one generated delta into the live TTS sink.
  ///
  /// The first delta starts the synthesis stream immediately; the audio for the
  /// first complete sentence therefore overlaps with the remaining generation.
  /// Ports without [StreamingCallSpeechPort] keep the old behaviour: the whole
  /// reply is spoken once [onResponseCompleted] arrives.
  void onResponseDelta(String delta) {
    if (!active ||
        _disposed ||
        !_acceptResponses ||
        _interruptOperation != null ||
        delta.isEmpty) {
      return;
    }
    if (_phase != CallPhase.thinking && _phase != CallPhase.speaking) return;
    final Object port = _port;
    if (port is! StreamingCallSpeechPort) return;
    var speech = _streamingSpeech;
    if (speech == null) {
      final created = port.beginStreamingSpeech();
      speech = created;
      _streamingSpeech = created;
      _setPhase(CallPhase.speaking);
      if (!acousticBargeIn && _port.listening) {
        unawaited(_port.stopListening());
      }
    }
    speech.append(delta);
  }

  /// Discards speech from a provider attempt that is being retried.
  Future<void> onResponseReset() async {
    if (!active || _disposed || !_acceptResponses) return;
    final generation = _generation;
    final speech = _streamingSpeech;
    _streamingSpeech = null;
    final pending = _streamingCompletion;
    _streamingCompletion = null;
    if (speech != null) {
      try {
        await speech.cancel();
      } on Object catch (error) {
        if (!_disposed) _lastError = error.toString();
      }
    }
    if (pending != null) {
      try {
        await _port.stopSpeaking();
        await pending;
      } on Object catch (_) {
        // The reset already replaced this attempt.
      }
    }
    if (_current(generation) &&
        _acceptResponses &&
        _phase == CallPhase.speaking) {
      _setPhase(CallPhase.thinking);
    }
  }

  /// Closes the TTS sink as soon as the provider reports end-of-stream.
  ///
  /// This is intentionally separate from [onResponseCompleted]: persistence
  /// and conversation reload can take a few hundred milliseconds, but the last
  /// sentence must not wait for them.
  Future<void> onResponseStreamDone(String fullReply) async {
    if (!active || _disposed) return;
    final speech = _streamingSpeech;
    if (speech == null) return;
    _streamingSpeech = null;
    if (fullReply.trim().isEmpty) {
      await speech.cancel();
      return;
    }
    final completion = speech.finish(fullReply);
    _streamingCompletion = completion;
    try {
      await completion;
    } on Object catch (error) {
      if (!_disposed) _lastError = error.toString();
    }
  }

  Future<void> onResponseCompleted(String reply) async {
    if (!active || !_acceptResponses || _interruptOperation != null) return;
    final generation = _generation;
    final streaming = _streamingSpeech;
    _streamingSpeech = null;
    final alreadyFinishing = _streamingCompletion;
    _streamingCompletion = null;
    _acceptResponses = false;
    _turnTimeout?.cancel();

    if (streaming != null) {
      if (reply.trim().isEmpty) {
        try {
          await streaming.cancel();
        } on Object catch (_) {
          // An empty reply has no audio to preserve.
        }
        if (_current(generation)) await _listen();
        return;
      }
      await _awaitStreamingCompletion(streaming.finish(reply));
      if (!_current(generation)) return;
      if (!acousticBargeIn || !_port.listening) {
        await Future<void>.delayed(settleDelay);
      }
      if (_current(generation)) await _listen();
      return;
    }
    if (alreadyFinishing != null) {
      await _awaitStreamingCompletion(alreadyFinishing);
      if (!_current(generation)) return;
      if (!acousticBargeIn || !_port.listening) {
        await Future<void>.delayed(settleDelay);
      }
      if (_current(generation)) await _listen();
      return;
    }
    if (_phase == CallPhase.speaking) return;
    if (reply.trim().isEmpty) {
      await _listen();
      return;
    }
    try {
      final Object port = _port;
      if (_observation && port is PlaybackControlledCallSpeech) {
        _setPhase(CallPhase.thinking);
        await port.speakWhenReady(reply, () => _preparePlayback(generation));
      } else if (await _preparePlayback(generation)) {
        await _port.speakToCompletion(reply);
      }
    } on Object catch (error) {
      if (_current(generation)) _lastError = error.toString();
    }
    if (!_current(generation)) return;
    if (_phase == CallPhase.speaking &&
        (!acousticBargeIn || !_port.listening)) {
      await Future<void>.delayed(settleDelay);
    }
    if (_current(generation)) await _listen();
  }

  Future<bool> _preparePlayback(int generation) async {
    if (_observation) await _openingCapture;
    if (!_current(generation) || observationInputPending) return false;
    _setPhase(CallPhase.speaking);
    if (!acousticBargeIn || _observation && !_port.listening) {
      await _openingCapture;
      if (!_current(generation)) return false;
      if (_port.listening) await _port.stopListening();
    }
    return _current(generation);
  }

  Future<void> _awaitStreamingCompletion(Future<void> completion) async {
    try {
      await completion;
    } on Object catch (error) {
      if (!_disposed) _lastError = error.toString();
    }
  }

  void onResponseFailed() {
    if (!active || !_acceptResponses || _interruptOperation != null) return;
    if (_phase != CallPhase.thinking && _phase != CallPhase.speaking) return;
    _acceptResponses = false;
    final generation = _generation;
    final drain = _phase == CallPhase.speaking && !acousticBargeIn;
    unawaited(() async {
      await _cancelStreamingSpeech();
      if (drain) await Future<void>.delayed(settleDelay);
      if (_current(generation)) await _listen();
    }());
  }

  Future<void> _cancelStreamingSpeech() async {
    final speech = _streamingSpeech;
    _streamingSpeech = null;
    final completion = _streamingCompletion;
    _streamingCompletion = null;
    if (speech != null) {
      try {
        await speech.cancel();
      } on Object catch (_) {
        // Cancellation is best-effort; the microphone still has to reopen.
      }
    }
    if (completion != null) {
      try {
        await _port.stopSpeaking();
        await completion;
      } on Object catch (_) {
        // A cancelled utterance is allowed to fail while unwinding.
      }
    }
  }

  void _handleTranscript(String raw) {
    if (!active) return;
    final transcript = raw.trim();
    if (transcript.isEmpty) return;
    if (_acousticInterrupt == _generation) {
      _pendingTranscript = _observation && _pendingTranscript != null
          ? '$_pendingTranscript $transcript'
          : _pendingTranscript ?? transcript;
      return;
    }
    if (_interruptOperation != null ||
        _phase != CallPhase.listening && !_canHearInterruption) {
      return;
    }
    // While the loudspeaker is active only sustained near-end frame energy
    // can yield the turn. ASR alone cannot identify the speaker.
    if (_port.speaking) return;
    if (_continuousCapture != null) {
      if (_microphonePaused) return;
      _observationSegments.add(transcript);
      if (_observationSegments.length > 8) _observationSegments.removeAt(0);
      _scheduleObservationEndpoint();
      return;
    }
    _dispatchTranscript(transcript);
  }

  void _scheduleObservationEndpoint() {
    _observationEndpoint?.cancel();
    _observationEndpoint = Timer(const Duration(milliseconds: 300), () {
      if (!active || _microphonePaused || _observationSegments.isEmpty) return;
      if (_continuousCapture?.pendingSpeech == true) {
        _scheduleObservationEndpoint();
        return;
      }
      final transcript = _observationSegments.join(' ');
      _clearObservationEndpoint();
      _dispatchTranscript(transcript);
    });
  }

  void _clearObservationEndpoint() {
    _observationEndpoint?.cancel();
    _observationEndpoint = null;
    _observationSegments.clear();
  }

  void _dispatchTranscript(String transcript) {
    if (_phase == CallPhase.speaking || _phase == CallPhase.thinking) {
      final grace = _dispatchGraceUntil;
      if (_phase == CallPhase.thinking &&
          grace != null &&
          DateTime.now().isBefore(grace)) {
        return;
      }
      _bargeInCount++;
      unawaited(_interruptAndDispatch(transcript));
      return;
    }
    if (_busy || _microphonePaused || _phase != CallPhase.listening) return;
    unawaited(_dispatch(transcript));
  }

  void _handleFrameEnergy(double rms) {
    if (_phase == CallPhase.listening && rms >= _gate.minimumThreshold) {
      ++_voiceActivity;
      _lastVoiceAt = _clock.elapsedMilliseconds;
    }
    if (canSpeakOpening && rms >= _gate.minimumThreshold) {
      _waitingForFirstUtterance = false;
    }
    if (!_canHearInterruption || _interruptOperation != null) return;
    if (_phase != CallPhase.speaking && _phase != CallPhase.thinking) return;
    if (_continuousCapture != null && _phase == CallPhase.thinking) return;
    final grace = _dispatchGraceUntil;
    if (_phase == CallPhase.thinking &&
        grace != null &&
        DateTime.now().isBefore(grace)) {
      return;
    }
    final snapshot = _gate.evaluate(
      observedRms: rms,
      referenceAmplitude: _port.playbackRms,
      playbackActive: _port.speaking,
    );
    if (snapshot.decision == TurnTakingDecision.bargeIn) {
      _bargeInCount++;
      unawaited(_yieldToVoice());
    }
  }

  Future<void> _yieldToVoice() async {
    final turn = _generation + 1;
    _acousticInterrupt = turn;
    await interrupt();
    if (_acousticInterrupt != turn) return;
    final text = _pendingTranscript;
    _pendingTranscript = null;
    _acousticInterrupt = null;
    if (text != null && _current(turn) && _phase == CallPhase.listening) {
      _handleTranscript(text);
    }
  }

  Future<void> _interruptAndDispatch(
    String transcript, {
    CompanionPerformance? selection,
    bool typed = false,
  }) async {
    final generation = _generation + 1;
    await interrupt();
    if (!_current(generation) || _phase != CallPhase.listening) return;
    await _dispatch(transcript, selection: selection, typed: typed);
  }

  Future<void> _dispatch(
    String transcript, {
    CompanionPerformance? selection,
    bool typed = false,
  }) async {
    final generation = ++_generation;
    _busy = true;
    _waitingForFirstUtterance = false;
    final isAgentRequest =
        selection == null &&
        resolveTool != null &&
        (CompanionAgentPlan.isConversationExport(transcript) ||
            CompanionAgentPlan.fromUser(transcript) != null);
    var performance = isAgentRequest
        ? null
        : selection ?? performanceRequest(transcript);
    var captureHeld = false;
    if (!isAgentRequest && performance == null && resolveTool != null) {
      _setPhase(CallPhase.thinking);
      try {
        if (!acousticBargeIn) {
          await _openingCapture;
          if (!_current(generation)) return;
          await _port.stopListening();
          captureHeld = true;
        }
        if (!_current(generation)) return;
        performance = await resolveTool!(transcript);
      } catch (error) {
        if (_current(generation)) _fail(error);
        return;
      }
      if (!_current(generation)) return;
    }
    final perform = onPerformance;
    if (performance != null && perform != null) {
      _acceptResponses = false;
      _turnTimeout?.cancel();
      _holdCaptureForPlayback = performance != CompanionPerformance.dance;
      _setPhase(CallPhase.speaking);
      try {
        if (!acousticBargeIn && !captureHeld) {
          await _openingCapture;
          if (!_current(generation)) return;
          await _port.stopListening();
        }
        if (!_current(generation)) return;
        _performanceRequestText = transcript;
        await perform(performance);
        if (_current(generation)) await Future<void>.delayed(settleDelay);
      } on Object catch (error) {
        if (_current(generation)) _lastError = error.toString();
      } finally {
        if (_current(generation)) {
          _performanceRequestText = null;
          await _listen();
        }
      }
      return;
    }
    _acceptResponses = true;
    _dispatchGraceUntil = _observation
        ? null
        : DateTime.now().add(const Duration(milliseconds: 900));
    _setPhase(CallPhase.thinking);
    _turnTimeout?.cancel();
    // onSend can await the entire generation, so arm before calling it.
    _turnTimeout = Timer(Duration(milliseconds: maximumTurnMilliseconds), () {
      if (_current(generation) && _phase == CallPhase.thinking) {
        unawaited(interrupt());
      }
    });
    try {
      if (!_interruptibleThinking && !captureHeld) {
        await _openingCapture;
        await _port.stopListening();
        if (!_current(generation)) return;
      }
      if (_observation) {
        await _ensureCapture(generation);
        if (!_current(generation)) return;
      }
      await (typed ? onTypedSend ?? _onSend : _onSend)(transcript);
    } catch (error) {
      if (_current(generation)) _fail(error);
    }
  }

  Future<void> submitTyped(
    String text, {
    CompanionPerformance? selection,
  }) async {
    if (!active || text.trim().isEmpty) return;
    _clearObservationEndpoint();
    if (_phase == CallPhase.listening) {
      await _dispatch(text, selection: selection, typed: true);
    } else {
      await _interruptAndDispatch(text, selection: selection, typed: true);
    }
  }

  Future<void> _listen() async {
    if (!active || _disposed) return;
    _holdCaptureForPlayback = false;
    _turnTimeout?.cancel();
    _busy = false;
    _setPhase(CallPhase.listening);
    if (!_microphonePaused) await _ensureCapture(_generation);
  }

  Future<void> _ensureCapture(int generation) {
    final pending = _openingCapture;
    if (pending != null) return pending;
    if (_port.listening ||
        !_current(generation) ||
        _clock.elapsedMilliseconds < _captureRetryAt) {
      return Future.value();
    }
    return _openingCapture = _openCapture(
      generation,
    ).whenComplete(() => _openingCapture = null);
  }

  Future<void> _openCapture(int generation) async {
    try {
      final continuous = _continuousCapture;
      if (continuous == null) {
        await _port.startListening();
      } else {
        await continuous.startContinuousListening();
      }
      if (!_current(generation)) {
        // A stop during startup must not leave a newly opened microphone alive.
        if (!active) await _port.stopListening();
        return;
      }
      _gate.bindHardwareEchoCancellation(_port.echoCancellationVerified);
    } catch (error) {
      if (!_current(generation)) return;
      if (_captureFailureCount == 0) {
        _fail(error);
      } else {
        _handleCaptureError(error);
      }
    }
  }

  void _handleCaptureError(Object error) {
    if (!active || _disposed) return;
    final now = _clock.elapsedMilliseconds;
    if (now - _lastCaptureFailureAt > 15000) _captureFailureCount = 0;
    _lastCaptureFailureAt = now;
    _clearObservationEndpoint();
    _gate.reset();
    if (++_captureFailureCount >= 3) {
      _fail(error);
      return;
    }
    _captureRetryAt = now + _captureFailureCount * 500;
    if (_phase == CallPhase.speaking) unawaited(interrupt());
  }

  void _fail(Object error) {
    _lastError = error.toString();
    _holdCaptureForPlayback = false;
    _busy = false;
    _acceptResponses = false;
    _turnTimeout?.cancel();
    _captureWatchdog?.cancel();
    _clearObservationEndpoint();
    _setPhase(CallPhase.halted);
  }

  void _setPhase(CallPhase value) {
    if (_disposed || _phase == value) return;
    _phase = value;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _generation++;
    _turnTimeout?.cancel();
    _captureWatchdog?.cancel();
    _clearObservationEndpoint();
    _transcriptSubscription?.cancel();
    _energySubscription?.cancel();
    _captureErrorSubscription?.cancel();
    unawaited(_cancelStreamingSpeech());
    super.dispose();
  }
}
