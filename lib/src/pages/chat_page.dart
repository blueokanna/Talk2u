import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data' show BytesBuilder;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback, MethodChannel;
import 'package:talk2u/src/services/sherpa_speech_service.dart';
import 'package:provider/provider.dart';
import 'package:talk2u/l10n/generated/app_localizations.dart';
import 'package:talk2u/src/lexicon/companion_lexicon.dart' show requestsQuiet;
import 'package:talk2u/src/state/chat_state.dart';
import 'package:talk2u/src/models/character.dart';
import 'package:talk2u/src/rust/api/data_models.dart';
import 'package:talk2u/src/widgets/chat_input.dart';
import 'package:talk2u/src/widgets/chat_stage_layout.dart';
import 'package:talk2u/src/pages/conversation_list_page.dart';
import 'package:talk2u/src/pages/character_list_page.dart';
import 'package:talk2u/src/pages/settings_page.dart';
import 'package:talk2u/src/services/call_session.dart';
import 'package:talk2u/src/services/camera_observation_service.dart';
import 'package:talk2u/src/services/observation_dialogue.dart';
import 'package:talk2u/src/services/offline_llm_service.dart';
import 'package:talk2u/src/services/companion_behavior.dart';
import 'package:talk2u/src/services/companion_tools.dart';
import 'package:talk2u/src/services/companion_agent.dart';
import 'package:talk2u/src/services/photo_day.dart';
import 'package:talk2u/src/services/songbook.dart';
import 'package:talk2u/src/services/recording_library.dart';
import 'package:talk2u/src/services/music_catalog.dart';
import 'package:talk2u/src/services/catalog_preview.dart';
import 'package:talk2u/src/services/song_selection.dart';
import 'package:talk2u/src/widgets/songbook_dialog.dart';
import 'package:talk2u/src/rendering/motion_policy.dart';
import 'package:talk2u/src/services/offline_speech_service.dart';
import 'package:talk2u/src/services/moss_tts_service.dart';
import 'package:talk2u/src/services/live2d_model_importer.dart';
import 'package:talk2u/src/services/normal_speech.dart';
import 'package:talk2u/src/settings/ui_preferences.dart';
import 'package:talk2u/src/theme/app_motion.dart';
import 'package:talk2u/src/theme/app_shapes.dart';
import 'package:talk2u/src/widgets/live2d_avatar.dart';
import 'package:talk2u/src/widgets/chat_execution_status.dart';
import 'package:talk2u/src/widgets/agent_activity.dart';
import 'package:talk2u/src/widgets/camera_observation_banner.dart';
import 'package:talk2u/src/widgets/chat_message_area.dart';
import 'package:talk2u/src/widgets/chat_error_banner.dart';
import 'package:talk2u/src/widgets/chat_options_sheet.dart';
import 'package:talk2u/src/widgets/contact_settings.dart';
import 'package:talk2u/src/widgets/message_bubble.dart';
import 'package:talk2u/src/services/contact_schedule.dart';
import 'package:talk2u/src/prompts/persona_prompts.dart';

class ChatPage extends StatefulWidget {
  const ChatPage({super.key});

  @override
  State<ChatPage> createState() => _ChatPageState();
}

/// First visible glyph of a name, or `?` when the profile has none. Imported
/// characters are not required to carry a name, and `.characters.first` on an
/// empty string throws, so every avatar goes through this helper.
String _characterInitial(String name) {
  final trimmed = name.trim();
  return trimmed.isEmpty ? '?' : trimmed.characters.first;
}

class _ChatPageState extends State<ChatPage>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  final _scrollController = ScrollController();
  StreamSubscription<ChatStreamEvent>? _responseEventSubscription;
  late final NormalReplySpeech _normalSpeech = NormalReplySpeech(
    create: OfflineSpeechService.instance.beginStreamingSpeech,
    autoRead: () =>
        mounted &&
        (_uiPreferences?.autoReadReplies ?? true) &&
        OfflineSpeechService.instance.capabilities.offlineTts,
  );

  /// Preferences are provided by the app shell. Widget tests mount the chat
  /// page without that provider, so a missing preference must not crash TTS.
  UiPreferences? get _uiPreferences {
    try {
      return context.read<UiPreferences>();
    } on ProviderNotFoundException {
      return null;
    }
  }

  // Unbounded on purpose: the Expressive spring overshoots slightly, and a
  // bounded controller would clip that overshoot and turn the spring into a
  // plateau. The build clamps the painted scale instead.
  late final AnimationController _fabController = AnimationController.unbounded(
    vsync: this,
  );
  bool _fabHiding = false;
  bool _showScrollToBottom = false;
  bool _showTranscript = false;
  bool _isImportingLive2d = false;
  String? _modelOverridePath;
  bool _stageOnly = false;
  String? _modelOverrideCharacterId;
  ChatState? _chatState;
  int _handledResponseRevision = 0;
  CallSession? _callSession;
  CallPhase? _lastAvatarCallPhase;
  bool _lastStreamingState = false;
  bool _autoFollow = true;
  bool _autoScrollScheduled = false;
  final _avatarController = Live2dAvatarController();
  final _camera = CameraObservationService();
  final _cameraState = ValueNotifier(
    const CameraObservationState(status: 'idle'),
  );
  StreamSubscription<CameraObservationState>? _cameraSubscription;
  ObservationDialogue? _observation;
  ObservationDialogue? _requestingObservationMic;
  CallSession? _observationCall;
  final _observationAgentProgress = ValueNotifier<AgentProgress?>(null);
  final _observationAgentReply = ValueNotifier<({String text, int timestamp})?>(
    null,
  );
  StreamController<void>? _observationAgentCancellation;
  bool _cameraRequested = false, _openingObservationMic = false;
  Future<void>? _closingObservation;
  Future<void>? _closingObservationMic;
  Future<void>? _observationPlayback;
  CompanionSignal? _scene;
  int _sceneAt = 0;
  bool _routeVisible = true;
  ModalRoute<dynamic>? _route;
  Animation<double>? _routeSecondary;
  String? _observedConversationId;
  final _attention = CompanionAttention();
  SongSelection? _previousSong;
  CatalogPreview? _preview;
  Future<void>? _closingPreview;
  CatalogTrack? _catalogTrack;
  final _clock = Stopwatch()..start();
  TouchResponses _touchResponses = TouchResponses();
  final _caption = ValueNotifier('');
  Timer? _captionTimer, _danceTimer, _firstGreeting;
  Timer? _lostFaceTimer;
  Completer<void>? _danceEnd;
  bool _performing = false;
  bool _exportInProgress = false;
  int _interaction = 0;
  int _lastTextCue = -2000;
  String _cueText = '';
  bool _foreground = true;
  static const _backgroundAudio = MethodChannel('talk2u/background_audio');
  bool _backgroundCall = false, _backgroundMusic = false;

  Future<void> _beginBackgroundAudio({
    required bool call,
    required String label,
  }) async {
    if (!Platform.isAndroid || _backgroundCall) return;
    if (call) {
      _backgroundCall = true;
    } else {
      _backgroundMusic = true;
    }
    try {
      await _backgroundAudio.invokeMethod<void>('start', {
        'microphone': call,
        'label': label,
      });
    } catch (_) {
      _endBackgroundAudio(call: call);
      rethrow;
    }
  }

  void _endBackgroundAudio({bool call = false}) {
    if (call) {
      if (!_backgroundCall) return;
      _backgroundCall = false;
    } else {
      if (!_backgroundMusic) return;
      _backgroundMusic = false;
    }
    if (!_backgroundMusic && !_backgroundCall) {
      _backgroundAudio.invokeMethod<void>('stop').ignore();
    }
  }

  bool get _composing =>
      MediaQuery.viewInsetsOf(context).bottom > 0 ||
      FocusManager.instance.primaryFocus?.context
              ?.findAncestorWidgetOfExactType<EditableText>() !=
          null;

  void _showCaption(
    String text, {
    Duration? duration = const Duration(seconds: 4),
  }) {
    _captionTimer?.cancel();
    _caption.value = text;
    _captionTimer = duration == null
        ? null
        : Timer(duration, () => _caption.value = '');
  }

  void _endInteraction() {
    _chatState?.cancelOpeningDraft();
    _firstGreeting?.cancel();
    ++_interaction;
    final lookup = _observationAgentCancellation;
    _observationAgentCancellation = null;
    lookup?.add(null);
    _observationAgentProgress.value = null;
    _observationAgentReply.value = null;
    _catalogTrack = null;
    final preview = _preview;
    _preview = null;
    if (preview != null) {
      final closing = _closingPreview = preview.close();
      closing.whenComplete(() {
        if (identical(_closingPreview, closing)) _closingPreview = null;
      }).ignore();
    }
    _captionTimer?.cancel();
    _caption.value = '';
    _danceTimer?.cancel();
    _danceEnd?.complete();
    _danceEnd = null;
    if (_performing) _avatarController.perform('calm');
    _performing = false;
    _endBackgroundAudio();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      final returning = !_foreground;
      _foreground = true;
      if (returning && _chatState != null) _scheduleGreeting(_chatState!);
    }
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _foreground = false;
      if (_observation != null) {
        unawaited(_stopObservation());
        return;
      }
      if (state == AppLifecycleState.paused &&
          (_backgroundCall || _backgroundMusic)) {
        unawaited(_camera.stop());
        return;
      }
      _leaveCompanion();
    }
  }

  void _leaveCompanion() {
    if (_observation != null) {
      unawaited(_stopObservation());
      return;
    }
    _endInteraction();
    unawaited(_camera.stop());
    if (_callSession?.active == true) {
      unawaited(_callSession!.stop());
    } else {
      unawaited(_cancelNormalSpeech());
      unawaited(OfflineSpeechService.instance.stopSpeaking());
      unawaited(
        OfflineSpeechService.instance.stopListening().catchError((Object _) {}),
      );
    }
  }

  void _handleCameraState(CameraObservationState state) {
    if (!mounted) return;
    if ((state.isStarting || state.isObserving) &&
        (_observation == null ||
            !_cameraRequested ||
            !identical(state, _camera.latest))) {
      return;
    }
    final previous = _cameraState.value;
    if (previous.status != state.status ||
        previous.reason != state.reason ||
        previous.faceDetected != state.faceDetected) {
      _cameraState.value = state;
      if (_observation != null &&
          const {
            'error',
            'unsupported',
            'permissionDenied',
          }.contains(state.status)) {
        final reason = CameraObservationBanner.statusLabel(
          AppLocalizations.of(context),
          state,
        );
        if (reason != null) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text(reason)));
        }
      }
    }
    final face = state.primaryFace;
    if (state.isObserving && face != null) {
      _lostFaceTimer?.cancel();
      _lostFaceTimer = null;
      _avatarController.lookAt(face.centerX * 2 - 1, face.centerY * 2 - 1);
    } else if (state.isObserving && _avatarController.tracking) {
      _lostFaceTimer ??= Timer(const Duration(milliseconds: 620), () {
        _lostFaceTimer = null;
        _avatarController.clearGaze();
      });
    } else {
      _lostFaceTimer?.cancel();
      _lostFaceTimer = null;
      _avatarController.clearGaze();
    }
    final signal = _attention.observe(state);
    final dialogue = _observation;
    if (dialogue == null || !_cameraRequested) return;
    if (!state.isObserving) {
      if (!state.isStarting &&
          state.status != 'idle' &&
          identical(state, _camera.latest)) {
        unawaited(_stopObservation(stopCamera: false));
      }
      return;
    }
    _startObservationCapture();
    if (state.faceCount > 1 ||
        !(switch (_scene) {
          CompanionSignal.arrival => face != null,
          CompanionSignal.smile => (face?.smile ?? 0) >= .82,
          CompanionSignal.concern => (face?.sadness ?? 0) >= .85,
          CompanionSignal.closer => (face?.area ?? 0) >= .25,
          CompanionSignal.dim => (state.luma ?? 1) <= .13,
          null => false,
        })) {
      _scene = null;
    }
    if (signal != null) {
      _scene = signal;
      _sceneAt = _clock.elapsedMilliseconds;
      unawaited(_respondToObservation(dialogue, signal: signal));
    }
  }

  void _startObservationCapture() {
    final call = _observationCall;
    if (call == null || _openingObservationMic || !_camera.latest.isObserving) {
      return;
    }
    _openingObservationMic = true;
    unawaited(call.start(voiceInterruptions: true, observation: true));
  }

  bool get _observationVoice =>
      (_uiPreferences?.autoReadReplies ?? true) &&
      OfflineSpeechService.instance.capabilities.offlineTts;

  Future<void> _runObservationAgent(
    CompanionAgentPlan plan,
    bool Function() welcome,
    CallSession? call,
  ) async {
    final cancellation = _observationAgentCancellation =
        StreamController<void>.broadcast(sync: true);
    bool current() =>
        identical(_observationAgentCancellation, cancellation) && welcome();
    try {
      final local = OfflineLlmService.instance;
      final result = await plan.execute(
        disconnected: () => local.deviceDisconnected,
        infer: null,
        isCurrent: current,
        cancellation: cancellation.stream,
        onProgress: (progress) => _observationAgentProgress.value = progress,
      );
      if (!current()) return;
      _observationAgentProgress.value = null;
      if (result == null) return;
      _observationAgentReply.value = (
        text: result.reply,
        timestamp: DateTime.now().millisecondsSinceEpoch,
      );
      if (call != null) {
        await call.onResponseCompleted(_observationVoice ? result.reply : '');
      }
    } finally {
      if (identical(_observationAgentCancellation, cancellation)) {
        _observationAgentCancellation = null;
        _observationAgentProgress.value = null;
      }
      unawaited(cancellation.close());
    }
  }

  Future<void> _respondToObservation(
    ObservationDialogue dialogue, {
    CompanionSignal? signal,
    String? transcript,
    bool typed = false,
  }) async {
    final chat = _chatState!;
    final call = _observationCall;
    final activity = call?.voiceActivity;
    final conversationId = chat.currentConversationId;
    final token = _interaction;
    final proactive = transcript == null;
    final now = _clock.elapsedMilliseconds;
    bool welcome() =>
        mounted &&
        identical(_observation, dialogue) &&
        identical(_observationCall, call) &&
        chat.currentConversationId == conversationId &&
        _closingObservationMic == null &&
        _foreground &&
        _routeVisible &&
        token == _interaction &&
        _camera.latest.isObserving &&
        (!proactive ||
            (!_composing &&
                !_performing &&
                _observationAgentCancellation == null &&
                _observationAgentReply.value == null &&
                (dialogue.hasUserTurn || chat.canAskCompanionQuestion) &&
                !chat.isStreaming &&
                _scene == signal &&
                _clock.elapsedMilliseconds - now < 12000 &&
                _camera.latest.faceCount <= 1 &&
                (signal == CompanionSignal.dim ||
                    _camera.latest.faceDetected) &&
                !OfflineSpeechService.instance.speaking &&
                !OfflineSpeechService.instance.generating &&
                (call == null ||
                    call.canOfferObservation &&
                        call.voiceActivity == activity)));
    if (!welcome()) return;
    try {
      if (transcript != null) {
        final plan = CompanionAgentPlan.fromUser(transcript);
        if (plan != null && !requestsQuiet.hasMatch(transcript)) {
          dialogue.userTurn(transcript);
          await _runObservationAgent(plan, welcome, call);
          return;
        }
        if (!OfflineLlmService.instance.modelReady &&
            !requestsQuiet.hasMatch(transcript)) {
          dialogue.userTurn(transcript);
          if (typed) {
            _showCaption(AppLocalizations.of(context).qwenModelMissingHint);
          }
          if (call != null) await call.onResponseCompleted('');
          return;
        }
      }
      if (proactive && !OfflineLlmService.instance.modelReady) return;
      final camera = _camera.latest;
      final line = await dialogue.respond(
        history: chat.messages,
        persona: chat.currentPersona,
        recall: chat.recallMemories,
        strings: AppLocalizations.of(context),
        now: now,
        welcome: welcome,
        signal: signal ?? (now - _sceneAt < 5000 ? _scene : null),
        scene: (faces: camera.faceCount, dim: (camera.luma ?? 1) <= .13),
        transcript: transcript,
        typed: typed,
      );
      if (line != null && !proactive && call != null) {
        while (welcome() && call.observationInputPending) {
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
      }
      if (!welcome()) return;
      if (line != null) {
        dialogue.delivered(line, proactive: proactive);
        _showCaption(line, duration: const Duration(seconds: 12));
        final cue = OfflineSpeechService.inferAnimationCue(line);
        _avatarController.perform(
          cue == 'neutral'
              ? switch (signal) {
                  CompanionSignal.arrival => 'greeting',
                  CompanionSignal.smile => 'happySoft',
                  CompanionSignal.concern => 'comfort',
                  _ => 'listening',
                }
              : cue,
        );
      }
      if (!proactive && call != null) {
        await call.onResponseCompleted(_observationVoice ? line ?? '' : '');
      } else if (line != null && _observationVoice) {
        if (call != null) {
          await call.speakObservation(line);
        } else {
          final playback = _observationPlayback = OfflineSpeechService.instance
              .speakToCompletion(line);
          try {
            await playback;
          } finally {
            if (identical(playback, _observationPlayback)) {
              _observationPlayback = null;
            }
          }
        }
      }
    } catch (error) {
      if (welcome() && !proactive) {
        _showCaption(
          error is TimeoutException ? error.message ?? '$error' : '$error',
        );
        call?.onResponseFailed();
      }
    }
  }

  String get _persona {
    final card = _chatState?.currentCharacter;
    return card == null
        ? ''
        : '${card.setting} ${card.description} ${card.tags.join(' ')}';
  }

  Future<String?> _openingQuestion({CallSession? call}) async {
    final chat = _chatState;
    if (_observation != null || chat == null || !chat.canAskCompanionQuestion) {
      return null;
    }
    final strings = AppLocalizations.of(context);
    final song = _previousSong?.song.title(
      Localizations.localeOf(context).languageCode,
    );
    final question = companionOpening(
      strings,
      song: song,
      persona: chat.currentCharacter == null ? null : _persona,
      previous: chat.lastCompanionQuestion,
      lastUserLine: chat.messages.reversed
          .where((m) => m.role == MessageRole.user)
          .firstOrNull
          ?.content,
      greeting: chat.messages.isEmpty ? chat.currentCharacter?.greeting : null,
    );
    final token = _interaction;
    return chat.openAsCompanion(
      occasion: openingOccasion(song: song, smile: false),
      language: strings.localeName,
      fallback: question,
      stillWelcome: () =>
          mounted &&
          _foreground &&
          _route?.isCurrent != false &&
          token == _interaction &&
          (call == null || call.canSpeakOpening) &&
          !_composing,
    );
  }

  Future<void> _askAndReact(String cue) async {
    final token = _interaction;
    final question = await _openingQuestion();
    if (!mounted ||
        token != _interaction ||
        !_foreground ||
        _route?.isCurrent == false ||
        question == null) {
      return;
    }
    _react(cue, question, duration: const Duration(seconds: 12));
  }

  void _react(
    String cue,
    String line, {
    Duration duration = const Duration(seconds: 4),
  }) {
    _avatarController.perform(cue);
    _showCaption(line, duration: duration);
    final speech = OfflineSpeechService.instance;
    if (!speech.listening &&
        _callSession?.active != true &&
        (_uiPreferences?.autoReadReplies ?? true) &&
        speech.capabilities.offlineTts) {
      unawaited(_speakReply(line, cue: cue));
    }
  }

  Future<void> _toggleCameraObservation() async {
    if (_observation != null) {
      await _stopObservation();
      return;
    }
    if (_closingObservation != null) return;
    final consentToken = _interaction;
    final strings = AppLocalizations.of(context);
    final mode = await showDialog<ObservationMode>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(strings.cameraObservationStart),
        scrollable: true,
        content: Text(strings.cameraObservationDescription),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(strings.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, ObservationMode.camera),
            child: Text(strings.cameraObservationEnable),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, ObservationMode.listen),
            child: Text(strings.observationWithListening),
          ),
        ],
      ),
    );
    if (mode == null ||
        !mounted ||
        !_foreground ||
        !_routeVisible ||
        consentToken != _interaction) {
      return;
    }
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    _endInteraction();
    final local = OfflineLlmService.instance;
    final speech = OfflineSpeechService.instance;
    var ownsModel = false;
    final dialogue = ObservationDialogue(
      generate: (messages) async {
        if (!local.modelReady) return null;
        if (local.generating) throw StateError(strings.offlineModelBusy);
        ownsModel = true;
        try {
          return await local.generate(messages, maxTokens: 160);
        } finally {
          ownsModel = false;
        }
      },
      cancelGeneration: () async {
        if (ownsModel) await local.stopGeneration();
      },
    );
    setState(() => _observation = dialogue);
    _cameraState.value = const CameraObservationState(status: 'starting');
    bool current() =>
        mounted &&
        identical(_observation, dialogue) &&
        _foreground &&
        _routeVisible;
    try {
      final previousCall = _callSession;
      if (previousCall != null && previousCall.runningOrStarting) {
        await previousCall.stop();
      } else {
        await _chatState?.stopGeneration();
      }
      if (!current()) return;
      await Future.wait([
        speech.discardCapture(),
        _cancelNormalSpeech(),
        if (speech.speaking || speech.generating) speech.stopSpeaking(),
      ]);
      if (!current()) return;
      if (mode == ObservationMode.listen) {
        await _enableObservationMic(dialogue);
        if (!current()) return;
      }
      _cameraRequested = true;
      await _camera.start();
    } catch (error) {
      if (!current()) return;
      await _stopObservation();
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$error')));
      }
    }
  }

  Future<void> _enableObservationMic(ObservationDialogue dialogue) async {
    if (identical(_requestingObservationMic, dialogue)) return;
    _requestingObservationMic = dialogue;
    final speech = OfflineSpeechService.instance;
    final strings = AppLocalizations.of(context);
    bool current() =>
        mounted &&
        _foreground &&
        _routeVisible &&
        identical(_observation, dialogue);
    try {
      await speech.initialize();
      if (!current()) return;
      if (!speech.capabilities.offlineStt) {
        throw StateError(strings.senseVoiceInstallFirst);
      }
      final granted = await SherpaSpeechService.instance
          .requestMicrophonePermission();
      if (!current()) return;
      if (!granted) throw StateError(strings.micPermissionDenied);
      if (_camera.latest.isObserving) {
        _endInteraction();
        await Future.wait([
          dialogue.cancel(),
          if (_observationPlayback != null) speech.stopSpeaking(),
        ]);
        if (!current()) return;
      }

      late final CallSession call;
      Future<void> send(String text, {required bool typed}) async {
        if (!current()) return;
        _endInteraction();
        final turn = _interaction;
        await dialogue.cancel();
        if (!current() ||
            !identical(call, _observationCall) ||
            turn != _interaction) {
          return;
        }
        if (CompanionAgentPlan.isConversationExport(text)) {
          await _exportDuringCall(call);
        } else if ((!typed && CompanionAgentPlan.fromUser(text) == null
                ? performanceRequest(text)
                : null)
            case final action?) {
          if (action == CompanionPerformance.observe) {
            await call.onResponseCompleted('');
            return;
          }
          await _stopObservation();
          if (mounted && _foreground && _routeVisible) {
            await _perform(action, request: text);
          }
        } else {
          await _respondToObservation(dialogue, transcript: text, typed: typed);
        }
      }

      call = CallSession(
        port: speech,
        onSend: (text) => send(text, typed: false),
        onTypedSend: (text) => send(text, typed: true),
        onStopGeneration: () async {
          if (current() && identical(call, _observationCall)) _endInteraction();
          await dialogue.cancel();
        },
      )..addListener(_observationPhaseChanged);
      setState(() => _observationCall = call);
      _startObservationCapture();
    } finally {
      if (identical(_requestingObservationMic, dialogue)) {
        _requestingObservationMic = null;
      }
    }
  }

  void _observationPhaseChanged() {
    final call = _observationCall;
    if (!mounted || call == null) return;
    if (call.phase == CallPhase.halted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            AppLocalizations.of(
              context,
            ).continuousCallStopped(call.lastError ?? ''),
          ),
        ),
      );
      unawaited(_toggleListening());
    } else {
      setState(() {});
    }
  }

  Future<void> _stopObservation({
    bool stopCamera = true,
    bool disposing = false,
  }) {
    final dialogue = _observation;
    if (dialogue == null) return _closingObservation ?? Future.value();
    final call = _observationCall;
    _observation = null;
    _observationCall = null;
    _cameraRequested = _openingObservationMic = false;
    _scene = null;
    _attention.observe(const CameraObservationState(status: 'stopped'));
    _lostFaceTimer?.cancel();
    _lostFaceTimer = null;
    _avatarController.clearGaze();
    _endInteraction();
    call?.removeListener(_observationPhaseChanged);
    final speech = OfflineSpeechService.instance;
    speech.clearRecognizedText();
    final closing =
        Future.wait([
          if (stopCamera) _camera.stop().then<void>((_) {}),
          dialogue.cancel(),
          if (call != null)
            call.stop()
          else if (speech.speaking ||
              speech.generating ||
              _observationPlayback != null)
            speech.stopSpeaking(),
          ?_closingObservationMic,
        ]).then<void>((_) {}).whenComplete(() {
          call?.dispose();
          _closingObservation = null;
          if (!disposing && mounted) setState(() {});
        });
    _closingObservation = closing;
    if (!disposing && mounted) setState(() {});
    return closing;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _cameraSubscription = _camera.states.listen(_handleCameraState);
    _scrollController.addListener(_onScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final chat = context.read<ChatState>();
      final token = _interaction;
      await chat.initialize();
      if (mounted && Platform.isAndroid) {
        ContactSchedule.channel.setMethodCallHandler((call) async {
          if (call.method == 'opened') await _openContact();
          if (call.method == 'delivered') {
            final id = call.arguments as String;
            if (!chat.isStreaming && chat.currentConversationId == id) {
              await chat.loadConversation(id, preserveError: true);
            }
            await chat.refreshConversationList();
          }
        });
        await _openContact();
      }
      if (mounted && token == _interaction) _scheduleGreeting(chat);
    });
  }

  void _scheduleGreeting(ChatState chat) {
    _firstGreeting?.cancel();
    final last = chat.messages.lastOrNull;
    if (last == null
        ? chat.conversations.isNotEmpty
        : DateTime.now().millisecondsSinceEpoch - last.timestamp <
              const Duration(minutes: 30).inMilliseconds) {
      return;
    }
    final conversation = chat.currentConversationId;
    _firstGreeting = Timer(const Duration(seconds: 8), () {
      final speech = OfflineSpeechService.instance;
      if (!_foreground ||
          _route?.isCurrent == false ||
          chat.currentConversationId != conversation ||
          chat.messages.lastOrNull?.id != last?.id ||
          !chat.canAskCompanionQuestion ||
          _caption.value.isNotEmpty ||
          _performing ||
          _observation != null ||
          _callSession?.active == true ||
          speech.listening ||
          speech.speaking ||
          speech.generating ||
          _composing) {
        return;
      }
      unawaited(_askAndReact('greeting'));
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (!identical(_route, route)) {
      _routeSecondary?.removeListener(_handleRouteAnimation);
      _route = route;
      _routeSecondary = route?.secondaryAnimation;
      _routeSecondary?.addListener(_handleRouteAnimation);
    }
    final routeVisible =
        _route == null || _route!.isCurrent || _isCoveredByPopup;
    if (!routeVisible && _routeVisible) _leaveCompanion();
    _routeVisible = routeVisible;
    final chatState = context.read<ChatState>();
    if (identical(_chatState, chatState)) return;
    _chatState?.removeListener(_handleChatStateChanged);
    _chatState?.streamUpdates.removeListener(_handleStreamUpdate);
    _chatState = chatState;
    _observedConversationId = chatState.currentConversationId;
    _handledResponseRevision = chatState.completedResponseRevision;
    chatState.addListener(_handleChatStateChanged);
    chatState.streamUpdates.addListener(_handleStreamUpdate);
    _responseEventSubscription?.cancel();
    _responseEventSubscription = chatState.responseEvents.listen(
      _handleResponseEvent,
    );
    _callSession ??= CallSession(
      port: OfflineSpeechService.instance,
      onSend: (text) => CompanionAgentPlan.isConversationExport(text)
          ? _exportDuringCall(_callSession!)
          : chatState.sendMessage(text, spoken: true),
      onStopGeneration: () async {
        if (mounted) _endInteraction();
        await Future.wait([?_closingPreview, chatState.stopGeneration()]);
      },
      onPerformance: (action) =>
          _perform(action, request: _callSession?.performanceRequestText),
      resolveTool: (text) => resolveCompanionTool(text, chatState.inferTool),
    )..addListener(_handleCallPhaseChanged);
  }

  void _handleCallPhaseChanged() {
    final session = _callSession;
    if (session == null) return;
    if (!session.active) _endBackgroundAudio(call: true);
    if (!Platform.isAndroid && _lastAvatarCallPhase != session.phase) {
      _lastAvatarCallPhase = session.phase;
      _avatarController.perform(switch (session.phase) {
        CallPhase.listening => 'listening',
        CallPhase.thinking => 'thinking',
        CallPhase.speaking => 'talking',
        CallPhase.idle || CallPhase.halted => 'calm',
      });
    }
    if (!mounted) return;
    setState(() {});
    final error = session.lastError;
    if (session.phase == CallPhase.halted && error != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            AppLocalizations.of(context).continuousCallStopped(error),
          ),
        ),
      );
    }
  }

  void _handleResponseEvent(ChatStreamEvent event) {
    if (_observation != null || _closingObservation != null) return;
    final session = _callSession;
    if (session != null && session.active) {
      event.when(
        contentDelta: (delta) {
          if (delta.isNotEmpty) session.onResponseDelta(delta);
        },
        thinkingDelta: (_) {},
        retryReset: () => unawaited(session.onResponseReset()),
        generationCancelled: () => unawaited(session.onResponseReset()),
        done: () => unawaited(
          session.onResponseStreamDone(
            _chatState?.currentStreamingContent ?? '',
          ),
        ),
        error: (_) => session.onResponseFailed(),
      );
      return;
    }
    event.when(
      contentDelta: _appendNormalSpeech,
      thinkingDelta: (_) {},
      retryReset: () => unawaited(_cancelNormalSpeech()),
      generationCancelled: () => unawaited(_cancelNormalSpeech()),
      done: () => unawaited(
        _finishNormalSpeech(_chatState?.currentStreamingContent ?? ''),
      ),
      error: (_) => unawaited(_cancelNormalSpeech()),
    );
  }

  /// Normal chat keeps the same sentence pipeline as call mode, but without a
  /// microphone lifecycle. Auto-read starts on the first delta; the speaker
  /// button can also start it manually from the partial text.
  void _appendNormalSpeech(String delta) {
    if (!_routeVisible || !_foreground || _performing) return;
    _normalSpeech.append(delta);
    if (_normalSpeech.active) return;
    final text = _cueText + delta;
    _cueText = text.length > 256 ? text.substring(text.length - 256) : text;
    if (_clock.elapsedMilliseconds - _lastTextCue >= 1400 &&
        RegExp(r'[。！？.!?*]').hasMatch(delta)) {
      _flushTextCue();
    }
  }

  void _flushTextCue() {
    if (_cueText.trim().isEmpty) return;
    _avatarController.perform(OfflineSpeechService.inferAnimationCue(_cueText));
    _lastTextCue = _clock.elapsedMilliseconds;
    _cueText = '';
  }

  Future<void> _finishNormalSpeech(String fullReply) async {
    if (!_normalSpeech.active && _routeVisible) _flushTextCue();
    try {
      await _normalSpeech.finish(fullReply);
    } on Object catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            AppLocalizations.of(context).offlineTtsUnavailable('$error'),
          ),
        ),
      );
    }
  }

  Future<void> _cancelNormalSpeech() async {
    _cueText = '';
    try {
      await _normalSpeech.cancel();
    } on Object catch (_) {
      // A cancelled reply has no audio left to preserve.
    }
  }

  void _handleChatStateChanged() {
    final chatState = _chatState;
    if (chatState == null) return;
    if (_observedConversationId != chatState.currentConversationId) {
      final previousId = _observedConversationId;
      _observedConversationId = chatState.currentConversationId;
      _handledResponseRevision = chatState.completedResponseRevision;
      // Creating the first conversation during a call is normal. Switching
      // an existing conversation must not carry its microphone turn forward.
      if (previousId != null ||
          chatState.currentCharacter != null ||
          _observation != null) {
        _touchResponses = TouchResponses();
        _previousSong = null;
        _endInteraction();
        unawaited(OfflineSpeechService.instance.stopSpeaking());
        unawaited(_cancelNormalSpeech());
        unawaited(_callSession?.stop());
        if (_observation != null) unawaited(_stopObservation());
      }
      if (chatState.messages.isNotEmpty) _scheduleGreeting(chatState);
    }

    if (chatState.isStreaming != _lastStreamingState) {
      _lastStreamingState = chatState.isStreaming;
      if (chatState.isStreaming) {
        if (_observation != null) unawaited(_stopObservation());
        _cueText = '';
        _lastTextCue = -2000;
        _avatarController.perform('thinking');
      } else if (!OfflineSpeechService.instance.speaking &&
          !OfflineSpeechService.instance.generating &&
          _clock.elapsedMilliseconds - _lastTextCue > 1600) {
        _avatarController.perform('calm');
      }
    }
    if (chatState.isStreaming) _handleStreamUpdate();
    final session = _callSession;
    if (session != null &&
        session.active &&
        chatState.errorMessage != null &&
        !chatState.isStreaming &&
        (session.phase == CallPhase.thinking ||
            session.phase == CallPhase.speaking)) {
      session.onResponseFailed();
    }
    if (chatState.completedResponseRevision <= _handledResponseRevision) {
      return;
    }
    _handledResponseRevision = chatState.completedResponseRevision;
    final reply = chatState.messages.reversed
        .where((message) => message.role == MessageRole.assistant)
        .firstOrNull;
    if (reply != null &&
        (reply.model == CompanionAgentPlan.lookupModel ||
            reply.model == PhotoDay.model) &&
        mounted &&
        _routeVisible &&
        _foreground &&
        !_stageOnly &&
        !_showTranscript) {
      setState(() => _showTranscript = true);
      _autoFollow = true;
      _scheduleAutoScroll();
    }
    if (session != null && session.active) {
      if (reply != null && reply.content.trim().isNotEmpty) {
        unawaited(session.onResponseCompleted(reply.content));
      } else {
        session.onResponseFailed();
      }
    }
  }

  void _handleStreamUpdate() {
    if (_autoFollow && _scrollController.hasClients) _scheduleAutoScroll();
  }

  void _scheduleAutoScroll() {
    if (_autoScrollScheduled) return;
    _autoScrollScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _autoScrollScheduled = false;
      if (!mounted || !_autoFollow || !_scrollController.hasClients) return;
      final position = _scrollController.position;
      if (position.pixels > position.minScrollExtent) {
        _scrollController.jumpTo(position.minScrollExtent);
      }
    });
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final isNearBottom = _isUserNearBottom();
    _autoFollow = isNearBottom;
    if (!isNearBottom && !_showScrollToBottom) {
      _setFabVisible(true);
    } else if (isNearBottom && _showScrollToBottom) {
      _setFabVisible(false);
    }
  }

  /// Shows or hides the jump-to-bottom action with the Expressive spring.
  ///
  /// The hide path keeps the button mounted until the spring settles; removing
  /// it immediately would make the exit invisible.
  void _setFabVisible(bool visible) {
    final animate = AppMotionPolicy.of(context).animate;
    if (visible) {
      _fabHiding = false;
      setState(() => _showScrollToBottom = true);
      if (animate) {
        AppMotion.springTo(_fabController, 1);
      } else {
        _fabController.value = 1;
      }
      return;
    }
    if (_fabHiding) return;
    _fabHiding = true;
    if (!animate) {
      _fabController.value = 0;
      _fabHiding = false;
      setState(() => _showScrollToBottom = false);
      return;
    }
    AppMotion.springTo(_fabController, 0).whenComplete(() {
      _fabHiding = false;
      if (mounted) setState(() => _showScrollToBottom = false);
    });
  }

  bool _isUserNearBottom() {
    if (!_scrollController.hasClients) return true;
    final pos = _scrollController.position;
    return pos.pixels - pos.minScrollExtent < 150;
  }

  @override
  void dispose() {
    if (_observation != null) {
      unawaited(_stopObservation(stopCamera: false, disposing: true));
    }
    _endBackgroundAudio(call: true);
    if (Platform.isAndroid) ContactSchedule.channel.setMethodCallHandler(null);
    WidgetsBinding.instance.removeObserver(this);
    _lostFaceTimer?.cancel();
    _endInteraction();
    _caption.dispose();
    _observationAgentProgress.dispose();
    _observationAgentReply.dispose();
    _routeSecondary?.removeListener(_handleRouteAnimation);
    unawaited(_responseEventSubscription?.cancel());
    _responseEventSubscription = null;
    unawaited(_cancelNormalSpeech());
    unawaited(_cameraSubscription?.cancel());
    unawaited(_camera.dispose());
    _cameraState.dispose();
    final session = _callSession;
    _callSession = null;
    if (session != null) {
      session.removeListener(_handleCallPhaseChanged);
      unawaited(session.stop());
      session.dispose();
    }
    _chatState?.removeListener(_handleChatStateChanged);
    _chatState?.streamUpdates.removeListener(_handleStreamUpdate);
    _scrollController.dispose();
    _fabController.dispose();
    _avatarController.dispose();
    super.dispose();
  }

  void _scrollToBottom({bool animate = true}) {
    _autoFollow = true;
    if (!_scrollController.hasClients) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollController.hasClients) return;
      if (animate) {
        _scrollController.animateTo(
          _scrollController.position.minScrollExtent,
          duration: AppMotion.swap,
          curve: AppMotion.emphasizedDecelerate,
        );
      } else {
        _scrollController.jumpTo(_scrollController.position.minScrollExtent);
      }
    });
  }

  Future<void> _handleSend(
    String content, {
    CompanionPerformance? selection,
  }) async {
    if (_closingObservation != null || _closingObservationMic != null) return;
    final export =
        selection == null && CompanionAgentPlan.isConversationExport(content);
    if (export && _exportInProgress) return;
    final dialogue = _observation;
    if (dialogue != null) {
      final action =
          selection ??
          (export || CompanionAgentPlan.fromUser(content) != null
              ? null
              : performanceRequest(content));
      if (action == CompanionPerformance.observe) return;
      if (action != null) {
        await _stopObservation();
        if (mounted && _foreground && _routeVisible) {
          await _perform(action, request: content);
        }
        return;
      }
      if (!_camera.latest.isObserving) return;
      final call = _observationCall;
      if (call != null && call.active) {
        await call.submitTyped(content);
      } else if (call == null) {
        _endInteraction();
        final token = _interaction;
        await Future.wait([
          dialogue.cancel(),
          if (_observationPlayback != null)
            OfflineSpeechService.instance.stopSpeaking(),
        ]);
        if (mounted &&
            token == _interaction &&
            identical(dialogue, _observation)) {
          if (export) {
            await _exportConversation();
          } else {
            await _respondToObservation(
              dialogue,
              transcript: content,
              typed: true,
            );
          }
        }
      }
      return;
    }
    final session = _callSession;
    if (session != null && session.active) {
      await session.submitTyped(content, selection: selection);
      return;
    }
    _endInteraction();
    final token = _interaction;
    await _cancelNormalSpeech();
    await OfflineSpeechService.instance.stopSpeaking();
    if (!mounted || token != _interaction) return;
    if (export) {
      await _exportConversation();
      return;
    }
    final chat = context.read<ChatState>();
    final performance =
        selection ?? await resolveCompanionTool(content, chat.inferTool);
    if (!mounted || token != _interaction) return;
    if (performance != null) {
      FocusManager.instance.primaryFocus?.unfocus();
      await _perform(performance, request: content);
      return;
    }
    unawaited(chat.sendMessage(content));
    _autoFollow = true;
    _scrollToBottom();
  }

  Future<void> _exportDuringCall(CallSession call) async {
    final turn = _interaction;
    await _exportConversation();
    if (mounted && turn == _interaction && call.active) {
      await call.onResponseCompleted('');
    }
  }

  Future<void> _exportConversation() async {
    if (_exportInProgress || !_foreground || !_routeVisible) return;
    final chat = _chatState!;
    final id = chat.currentConversationId;
    final visibleMessages = chat.messages;
    final token = _interaction;
    final strings = AppLocalizations.of(context);
    if (id == null) {
      _showCaption(strings.agentExportEmpty);
      return;
    }
    if (chat.isStreaming) return;
    final characterName = chat.currentCharacter?.name ?? strings.appTitle;
    bool current() =>
        _foreground &&
        _routeVisible &&
        identical(chat, _chatState) &&
        chat.currentConversationId == id &&
        identical(chat.messages, visibleMessages) &&
        !chat.isStreaming &&
        token == _interaction;
    _exportInProgress = true;
    try {
      final savedMessages = await chat.readSavedMessages(id);
      if (!mounted || !current()) return;
      final messages = savedMessages?.where(
        (m) => m.role != MessageRole.system,
      );
      if (messages == null || messages.isEmpty) {
        _showCaption(strings.agentExportEmpty);
        return;
      }
      final approved = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: Text(strings.agentExportConversation),
          content: Text(strings.agentExportConfirmation),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: Text(strings.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: Text(strings.agentExportChooseLocation),
            ),
          ],
        ),
      );
      if (approved != true || !mounted || !current()) return;
      final bytes = BytesBuilder(copy: false);
      for (final message in messages) {
        final time = DateTime.fromMillisecondsSinceEpoch(
          message.timestamp,
          isUtc: true,
        ).toIso8601String();
        final role = message.role == MessageRole.user
            ? strings.agentExportYou
            : characterName;
        bytes.add(utf8.encode('[$time] $role\n'));
        bytes.add(utf8.encode(message.content));
        bytes.add(const [10, 10]);
      }
      final saved = await FilePicker.saveFile(
        fileName:
            'Talk2U-${DateTime.now().toIso8601String().substring(0, 10)}.txt',
        bytes: bytes.takeBytes(),
        mimeType: 'text/plain',
        dialogTitle: strings.agentExportConversation,
      );
      if (saved != null && mounted && chat.currentConversationId == id) {
        _showCaption(strings.agentExportSaved);
      }
    } on Object {
      if (mounted && chat.currentConversationId == id) {
        _showCaption(strings.agentExportFailed);
      }
    } finally {
      _exportInProgress = false;
    }
  }

  Future<void> _perform(
    CompanionPerformance performance, {
    String? request,
  }) async {
    _endInteraction();
    final token = _interaction;
    _performing = true;
    bool recorded = false;
    var playingCatalog = false;
    var catalogStarted = false;
    void record(String line) {
      if (recorded || request == null || !mounted || token != _interaction) {
        return;
      }
      recorded = true;
      unawaited(
        _chatState?.saveToolTurn(request, line).catchError((Object error) {
          debugPrint('Tool transcript write failed (${error.runtimeType})');
        }),
      );
    }

    try {
      await _closingPreview;
      if (!mounted || token != _interaction) return;
      if (performance == CompanionPerformance.stop) {
        await OfflineSpeechService.instance.stopSpeaking();
        if (mounted && token == _interaction) {
          record(AppLocalizations.of(context).companionPlaybackStopped);
        }
        return;
      }
      if (performance == CompanionPerformance.observe) {
        if (_observation == null) await _toggleCameraObservation();
        return;
      }
      if (performance != CompanionPerformance.dance) {
        final speech = OfflineSpeechService.instance;
        if (speech.listening && _callSession?.active != true) {
          await speech.stopListening();
          if (!mounted || token != _interaction) return;
        }
        final book = Songbook.instance;
        final music = RecordingLibrary.instance;
        var bookUnavailable = false;
        try {
          await Future.wait([book.load(), music.load()]);
        } on Exception {
          bookUnavailable = true;
        }
        if (!mounted || token != _interaction) return;
        final strings = AppLocalizations.of(context);
        final language = Localizations.localeOf(context).languageCode;
        await _beginBackgroundAudio(
          call: false,
          label: strings.companionSongbook,
        );
        if (!mounted || token != _interaction) {
          _endBackgroundAudio();
          return;
        }
        final requested = performance.title;
        SongSelection? selection;
        bool catalogUnavailable = false;
        if (performance != CompanionPerformance.catalog) {
          _showCaption(strings.recordingFinding, duration: null);
          try {
            selection = await selectSong(
              performance,
              book: book,
              library: music,
              catalog: MusicCatalog.instance,
              previous: _previousSong,
            );
          } on Exception {
            catalogUnavailable = true;
          }
          if (!mounted || token != _interaction) return;
        }
        final score = selection?.song;
        if (score == null) {
          final reply =
              performance == CompanionPerformance.catalog &&
                  music.tracks.isNotEmpty
              ? strings.recordingChoices(
                  music.tracks.take(3).map((t) => t.title(language)).join(', '),
                )
              : catalogUnavailable
              ? strings.recordingNetworkError
              : bookUnavailable
              ? strings.companionSongStorageError
              : requested == null
              ? strings.recordingChoose
              : strings.companionSongMissing(requested);
          _showCaption(reply, duration: const Duration(seconds: 8));
          record(reply);
          if (music.supported && requested != null) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(requested),
                action: SnackBarAction(
                  label: strings.recordingOpenMusic,
                  onPressed: () => _searchMusic(requested),
                ),
              ),
            );
          }
          if (_callSession?.active == true && MossTtsService.instance.ready) {
            await speech.speakToCompletion(reply);
          }
          return;
        }
        void started() {
          if (mounted && token == _interaction) {
            _previousSong = selection;
            record(strings.companionSongTitle(score.title(language)));
          }
        }

        if (score is CatalogTrack) {
          playingCatalog = true;
          _catalogTrack = score;
          final previous = _previousSong?.song;
          await playCatalogSelection(
            selection!,
            replay: performance == CompanionPerformance.replay,
            exclude:
                performance == CompanionPerformance.next &&
                    previous is CatalogTrack
                ? previous
                : null,
            catalog: MusicCatalog.instance,
            current: () => mounted && token == _interaction,
            play: (track, url, duration, onStarted) {
              final preview = _preview = CatalogPreview();
              return preview.play(url, duration, onStarted);
            },
            started: (playing) {
              catalogStarted = true;
              final track = playing.song as CatalogTrack;
              _catalogTrack = track;
              _previousSong = playing;
              record(track.title(language));
              _avatarController.perform(
                _avatarController.supports('dance') ? 'dance' : 'happySoft',
              );
              _showCaption(track.title(language), duration: null);
            },
          );
        } else {
          _showCaption(
            strings.companionSongTitle(score.title(language)),
            duration: null,
          );
          await speech.singToCompletion(score, onStarted: started);
        }
      } else {
        if (!_avatarController.supports('dance') ||
            !AppMotionPolicy.of(context).animate) {
          _showCaption(AppLocalizations.of(context).companionDanceUnavailable);
          return;
        }
        _avatarController.perform('dance');
        final end = Completer<void>();
        _danceEnd = end;
        _danceTimer = Timer(const Duration(seconds: 8), () {
          _danceEnd = null;
          end.complete();
        });
        await end.future;
      }
      if (mounted && token == _interaction) _endInteraction();
    } catch (error) {
      if (mounted && token == _interaction) {
        final track = _catalogTrack;
        final strings = AppLocalizations.of(context);
        var line = playingCatalog
            ? '${track?.title(Localizations.localeOf(context).languageCode) ?? ''}\n${strings.recordingPreviewFailed}'
                  .trim()
            : strings.offlineTtsUnavailable('$error');
        if (playingCatalog &&
            !catalogStarted &&
            track != null &&
            performance.title != null &&
            RecordingLibrary.instance.supported &&
            _foreground &&
            _routeVisible) {
          final title = track.title(
            Localizations.localeOf(context).languageCode,
          );
          try {
            await RecordingLibrary.instance.openTrack(track.store);
            line = strings.recordingOpenedOriginal(title);
          } on Exception {
            // Keep the exact track and its link available for a manual retry.
          }
          if (!mounted || token != _interaction) return;
        }
        _showCaption(
          line,
          duration: playingCatalog ? null : const Duration(seconds: 4),
        );
        record(line);
      }
    } finally {
      if (token == _interaction) {
        _performing = false;
        _endBackgroundAudio();
      }
    }
  }

  void _handleRetry() {
    _endInteraction();
    unawaited(_cancelNormalSpeech());
    unawaited(OfflineSpeechService.instance.stopSpeaking());
    context.read<ChatState>().retryLastMessage();
    _autoFollow = true;
    _scrollToBottom();
  }

  Future<void> _toggleListening() async {
    final dialogue = _observation;
    if (dialogue != null) {
      final call = _observationCall;
      if (call == null) {
        if (_closingObservationMic != null || !_camera.latest.isObserving) {
          return;
        }
        try {
          await _enableObservationMic(dialogue);
        } catch (error) {
          if (mounted && identical(_observation, dialogue)) {
            ScaffoldMessenger.of(
              context,
            ).showSnackBar(SnackBar(content: Text('$error')));
          }
        }
        return;
      }
      _endInteraction();
      call.removeListener(_observationPhaseChanged);
      setState(() {
        _observationCall = null;
        _openingObservationMic = false;
      });
      _closingObservationMic = Future.wait([
        dialogue.cancel(),
        call.stop(),
      ]).then<void>((_) {});
      try {
        await _closingObservationMic;
      } finally {
        call.dispose();
        _closingObservationMic = null;
        if (mounted) setState(() {});
      }
      return;
    }
    if (_closingObservation != null) return;
    final strings = AppLocalizations.of(context);
    final speech = OfflineSpeechService.instance;
    final session = _callSession;
    if (session != null && session.active) {
      await session.toggleMicrophone();
      return;
    }
    _endInteraction();
    final token = _interaction;
    try {
      await _closingPreview;
      if (!mounted || token != _interaction) return;
      if (speech.listening) {
        await speech.stopListening();
        _avatarController.perform('calm');
        return;
      }
      if (speech.speaking || speech.generating) await speech.stopSpeaking();
      if (!mounted || token != _interaction) return;
      await speech.startListening();
      if (mounted && token == _interaction) {
        _avatarController.perform('listening');
      }
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(strings.offlineSttUnavailable('$error'))),
      );
    }
  }

  Future<void> _toggleCall() async {
    if (_observation != null) {
      await _stopObservation();
      return;
    }
    if (_closingObservation != null) return;
    _endInteraction();
    final token = _interaction;
    final strings = AppLocalizations.of(context);
    final session = _callSession;
    if (session == null) return;
    if (session.active) {
      await session.stop();
      return;
    }
    final speech = OfflineSpeechService.instance;
    try {
      await _closingPreview;
      if (!mounted || token != _interaction) return;
      await speech.initialize();
      if (!mounted || token != _interaction) return;
      if (!speech.capabilities.offlineStt || !speech.capabilities.offlineTts) {
        throw StateError(strings.continuousCallRequiresSpeech);
      }
      await _cancelNormalSpeech();
      if (speech.speaking || speech.generating) await speech.stopSpeaking();
      if (speech.listening) await speech.stopListening();
      await _chatState?.stopGeneration();
      if (!mounted || token != _interaction) return;
      if (Platform.isAndroid &&
          !await SherpaSpeechService.instance.requestMicrophonePermission()) {
        throw StateError(strings.micPermissionDenied);
      }
      if (!mounted || token != _interaction) return;
      await _beginBackgroundAudio(
        call: true,
        label: strings.startContinuousCall,
      );
      if (!mounted || token != _interaction) {
        _endBackgroundAudio(call: true);
        return;
      }
      await session.start(
        voiceInterruptions: _uiPreferences?.voiceInterruptions ?? false,
      );
      if (session.phase == CallPhase.halted) {
        throw StateError(session.lastError ?? 'call session failed');
      }
      if (!mounted || token != _interaction || !session.canSpeakOpening) return;
      final line = await _openingQuestion(call: session);
      if (line != null &&
          mounted &&
          token == _interaction &&
          session.canSpeakOpening) {
        _showCaption(line, duration: const Duration(seconds: 12));
        await session.speakOpening(line);
      }
    } catch (error) {
      if (!session.active) _endBackgroundAudio(call: true);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(strings.continuousCallStartFailed('$error'))),
      );
    }
  }

  Future<void> _interruptAssistant() async {
    final session = _callSession;
    if (session != null && session.active) {
      await session.interrupt();
      return;
    }
    final speech = OfflineSpeechService.instance;
    await _cancelNormalSpeech();
    if (speech.speaking || speech.generating) await speech.stopSpeaking();
    if (_chatState?.isStreaming == true) await _chatState!.stopGeneration();
    _avatarController.perform('calm');
  }

  void _handleAvatarTap([AvatarTouch? area]) {
    final speech = OfflineSpeechService.instance;
    if (area == null) return;
    final reaction = _touchResponses.react(
      area,
      persona: _persona,
      strings: AppLocalizations.of(context),
      now: _clock.elapsedMilliseconds,
    );
    if (reaction == null) return;
    if (speech.speaking ||
        speech.generating ||
        _normalSpeech.active ||
        _chatState?.isStreaming == true ||
        _performing ||
        _observationAgentCancellation != null ||
        _observationCall?.phase == CallPhase.thinking ||
        _observationCall?.phase == CallPhase.speaking ||
        _callSession?.phase == CallPhase.thinking ||
        _callSession?.phase == CallPhase.speaking) {
      // Leave the mouth, active motion and playback caption with the current turn.
      HapticFeedback.selectionClick();
      return;
    }
    if (_observation != null) {
      HapticFeedback.selectionClick();
      _avatarController.perform(reaction.cue);
      return;
    }
    if (area == AvatarTouch.body &&
        !speech.listening &&
        _callSession?.active != true &&
        _chatState?.canAskCompanionQuestion == true) {
      unawaited(_askAndReact(reaction.cue));
      return;
    }
    _react(reaction.cue, reaction.line);
  }

  Future<void> _speakLastReply(ChatState state) async {
    if (_observation != null || _closingObservation != null) return;
    final speech = OfflineSpeechService.instance;
    if (_performing) {
      _endInteraction();
      await _interruptAssistant();
      return;
    }
    if (_normalSpeech.active || speech.speaking || speech.generating) {
      if (_callSession?.active == true) {
        await _callSession!.interrupt();
        return;
      }
      await _cancelNormalSpeech();
      if (speech.speaking || speech.generating) await speech.stopSpeaking();
      return;
    }
    if (state.isStreaming) {
      final strings = AppLocalizations.of(context);
      try {
        if (!speech.capabilities.offlineTts) await speech.initialize();
        if (!speech.capabilities.offlineTts) {
          throw StateError(strings.noOfflineTtsVoice);
        }
        _normalSpeech.startManual(state.currentStreamingContent);
      } on Object catch (error) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(strings.offlineTtsUnavailable('$error'))),
        );
      }
      return;
    }
    String? reply;
    for (final message in state.messages.reversed) {
      if (message.role == MessageRole.assistant) {
        reply = message.content;
        break;
      }
    }
    if (reply == null || reply.trim().isEmpty) return;
    await _speakReply(reply);
  }

  Future<void> _speakReply(String reply, {String? cue}) async {
    final token = _interaction;
    final strings = AppLocalizations.of(context);
    try {
      final speech = OfflineSpeechService.instance;
      if (!speech.capabilities.offlineTts) await speech.initialize();
      if (!mounted || token != _interaction) return;
      if (!speech.capabilities.offlineTts) {
        throw StateError(strings.noOfflineTtsVoice);
      }
      if (speech.speaking || speech.generating) await speech.stopSpeaking();
      if (!mounted || token != _interaction) return;
      if (cue == null) {
        await speech.speak(reply);
      } else {
        await speech.speakReaction(reply, cue);
      }
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(strings.offlineTtsUnavailable('$error'))),
      );
    }
  }

  Future<void> _importLive2dModel() async {
    final strings = AppLocalizations.of(context);
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: const ['zip'],
    );
    final archivePath = file?.path;
    if (archivePath == null || !mounted) return;
    setState(() => _isImportingLive2d = true);
    try {
      final modelPaths = await Live2dModelImporter.importArchiveModels(
        archivePath,
      );
      if (!mounted) return;
      final modelPath = await _selectImportedModel(modelPaths);
      if (modelPath == null || !mounted) return;
      final chatState = context.read<ChatState>();
      final characterId = chatState.currentCharacter?.id;
      await chatState.setCurrentCharacterLive2dModelPath(modelPath);
      if (!mounted) return;
      setState(() {
        _modelOverridePath = modelPath;
        _modelOverrideCharacterId = characterId;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(strings.live2dModelsImported(modelPaths.length)),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(strings.live2dModelImportFailed('$error'))),
      );
    } finally {
      if (mounted) setState(() => _isImportingLive2d = false);
    }
  }

  Future<String?> _selectImportedModel(List<String> modelPaths) async {
    if (modelPaths.length == 1) return modelPaths.first;
    final strings = AppLocalizations.of(context);
    return showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(strings.chooseLive2dModel),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420, maxHeight: 360),
          child: ListView.separated(
            shrinkWrap: true,
            itemCount: modelPaths.length,
            separatorBuilder: (_, _) => const Divider(height: 1),
            itemBuilder: (_, index) {
              final path = modelPaths[index];
              final name = path.replaceAll('\\', '/').split('/').last;
              return ListTile(
                leading: const Icon(Icons.view_in_ar_outlined),
                title: Text(name),
                subtitle: Text(
                  path,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                onTap: () => Navigator.pop(dialogContext, path),
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(strings.cancel),
          ),
        ],
      ),
    );
  }

  Future<void> _openCharacterList() async {
    final chat = context.read<ChatState>();
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => CharacterListPage(
          onSelectAssistant: () {
            Navigator.pop(context);
            unawaited(OfflineSpeechService.instance.stopSpeaking());
            context.read<ChatState>().createNewConversation();
          },
          onSelectCharacter: (character) {
            Navigator.pop(context);
            unawaited(OfflineSpeechService.instance.stopSpeaking());
            context.read<ChatState>().startCharacterChat(character);
          },
        ),
      ),
    );
    if (mounted) chat.refreshCurrentCharacter();
  }

  Future<void> _selectStageModel(ChatState chat, String path) async {
    final id = chat.currentCharacter?.id;
    if (id == null || id == 'talk2u-deepseek') {
      if (path == Live2dModelPaths.bundledDeepSeek) {
        await CharacterStore.instance.load();
        if (!mounted || chat.currentCharacter?.id != id) return;
        final preset = CharacterStore.instance.getById('talk2u-deepseek');
        if (preset == null) {
          _openCharacterList();
          return;
        }
        if (id != preset.id) await chat.startCharacterChat(preset);
      } else {
        await _uiPreferences?.setDefaultAvatar(path);
        if (!mounted || chat.currentCharacter?.id != id) return;
        if (id != null) await chat.createNewConversation();
      }
    } else {
      await chat.setCurrentCharacterLive2dModelPath(path);
    }
    if (mounted) {
      setState(() {
        _modelOverridePath = null;
        _modelOverrideCharacterId = null;
      });
    }
  }

  void _showChatOptions() {
    final chatState = context.read<ChatState>();
    unawaited(
      showChatOptionsSheet(
        context,
        chatState: chatState,
        onRestartStory: _confirmRestartStory,
        onOpenSongbook: _openSongbook,
        onAgentRequest: _closingObservation == null
            ? (text) => unawaited(_handleSend(text))
            : null,
        onContactSettings: Platform.isAndroid ? _contactSettings : null,
        preferences: _uiPreferences,
        onReadReply:
            _observation == null &&
                OfflineSpeechService.instance.capabilities.offlineTts
            ? () => _speakLastReply(chatState)
            : null,
        runtimeStatus: ListenableBuilder(
          listenable: Listenable.merge([
            chatState,
            _cameraState,
            SherpaSpeechService.instance,
            ?_callSession,
            ?_observationCall,
          ]),
          builder: (context, _) => Column(
            children: [
              ChatExecutionStatus(
                offlineProvider:
                    chatState.usesAndroidOfflineProvider ||
                    _observation != null,
                session: _observationCall ?? _callSession,
              ),
              CameraObservationBanner(
                state: _cameraState.value,
                listeningLabel:
                    _observationCall?.active == true &&
                        SherpaSpeechService.instance.capturing
                    ? (_observationVoice
                          ? AppLocalizations.of(
                              context,
                            ).observationListeningStatus
                          : AppLocalizations.of(
                              context,
                            ).observationCaptionStatus)
                    : null,
                onClose: () => unawaited(
                  _observation != null ? _stopObservation() : _camera.stop(),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openContact() async {
    final state = _chatState;
    if (state == null) return;
    final launch = await ContactSchedule.channel
        .invokeMapMethod<String, String>('launch');
    if (!mounted || launch == null) return;
    final id = launch['conversation'];
    if (id == null) return;
    final chatRoute = _route;
    if (chatRoute != null && !chatRoute.isCurrent) {
      Navigator.of(
        context,
      ).popUntil((route) => route == chatRoute || route.isFirst);
    }
    if (state.currentConversationId != id || !state.isStreaming) {
      if (!await state.loadConversation(id) || !mounted) return;
    }
    if (launch['action'] == 'call' && _callSession?.active != true) {
      await _toggleCall();
    } else if (launch['action'] == 'chat') {
      setState(() {
        _stageOnly = false;
        _showTranscript = true;
      });
      _scrollToBottom();
    }
  }

  Future<void> _contactSettings() async {
    final state = _chatState!;
    if (state.currentConversationId == null) {
      await state.createNewConversation();
    }
    final id = state.currentConversationId;
    if (!mounted || id == null) return;
    try {
      await showContactSettings(
        context,
        state.currentCharacter?.id ?? 'default',
        state.currentCharacter?.name ?? defaultCompanionName,
        id,
        state.currentCharacter?.buildSystemPrompt() ?? defaultCompanionPrompt,
      );
    } on Exception catch (e) {
      if (mounted) _showCaption('$e');
    }
  }

  Future<void> _openSongbook() async {
    final request = await showDialog<CompanionPerformance>(
      context: context,
      builder: (_) => SongbookDialog(book: Songbook.instance),
    );
    if (request == null || !mounted || !_routeVisible || !_foreground) return;
    final name =
        request.selected?.title(Localizations.localeOf(context).languageCode) ??
        request.title!;
    await _handleSend(name, selection: request);
  }

  Future<void> _searchMusic(String query) async {
    try {
      await RecordingLibrary.instance.openMusic(query);
    } on Exception {
      if (mounted) {
        _showCaption(AppLocalizations.of(context).recordingSearchFailed);
      }
    }
  }

  void _confirmRestartStory() {
    final strings = AppLocalizations.of(context);
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(strings.restartStory),
        content: Text(strings.restartStoryConfirm),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(strings.cancel),
          ),
          FilledButton(
            onPressed: () {
              Navigator.pop(ctx);
              context.read<ChatState>().restartStory();
            },
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
            ),
            child: Text(strings.restart),
          ),
        ],
      ),
    );
  }

  void _handleRouteAnimation() {
    if (!mounted) return;
    final visible = _route == null || _route!.isCurrent || _isCoveredByPopup;
    if (visible == _routeVisible) return;
    if (!visible) _leaveCompanion();
    setState(() => _routeVisible = visible);
  }

  /// A dialog or bottom sheet does not animate the page below it. Keeping the
  /// Live2D view mounted under a popup is what lets the diagnostics dialog show
  /// a live frame counter; a full page route animates `secondaryAnimation` and
  /// is treated as a real cover.
  bool get _isCoveredByPopup => _routeSecondary?.value == 0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final strings = AppLocalizations.of(context);

    return Scaffold(
      // The Live2D platform view is opaque, so the chat route has no aurora
      // behind it. An explicit surface keeps the app bar, the status bar and the
      // area revealed during a route transition from falling through to the
      // window background.
      backgroundColor: theme.colorScheme.surface,
      resizeToAvoidBottomInset: false,
      onDrawerChanged: (isOpened) {
        if (isOpened) FocusManager.instance.primaryFocus?.unfocus();
      },
      appBar: AppBar(
        title: Builder(
          builder: (context) {
            final (characterName, id, conversations) = context.select(
              (ChatState s) => (
                s.currentCharacter?.name,
                s.currentConversationId,
                s.conversations,
              ),
            );
            if (characterName != null) {
              return GestureDetector(
                onTap: _showChatOptions,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CircleAvatar(
                      radius: 14,
                      backgroundColor: theme.colorScheme.primaryContainer,
                      child: Text(
                        _characterInitial(characterName),
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: theme.colorScheme.onPrimaryContainer,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        characterName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    Icon(
                      Icons.arrow_drop_down,
                      size: 20,
                      color: theme.colorScheme.outline,
                    ),
                  ],
                ),
              );
            }
            if (id == null) {
              return const Text(defaultCompanionName);
            }
            final summary = conversations.where((c) => c.id == id).firstOrNull;
            final title = summary != null && summary.title.isNotEmpty
                ? summary.title
                : defaultCompanionName;
            return Text(title, maxLines: 1, overflow: TextOverflow.ellipsis);
          },
        ),
        centerTitle: true,
        actions: [
          AnimatedBuilder(
            animation: Listenable.merge([
              OfflineSpeechService.instance,
              _caption,
            ]),
            builder: (context, _) {
              final speech = OfflineSpeechService.instance;
              final playing =
                  _performing ||
                  speech.speaking ||
                  speech.generating ||
                  _normalSpeech.active;
              if (!playing) return const SizedBox.shrink();
              return IconButton.filledTonal(
                tooltip: strings.stopReading,
                onPressed: _observation != null
                    ? _stopObservation
                    : () => _speakLastReply(context.read<ChatState>()),
                icon: const Icon(Icons.stop_circle_outlined),
              );
            },
          ),
          IconButton(
            icon: const Icon(Icons.person_rounded),
            tooltip: strings.characterList,
            onPressed: _openCharacterList,
          ),
          IconButton(
            icon: const Icon(Icons.more_vert_rounded),
            tooltip: strings.companionChatOptions,
            onPressed: _showChatOptions,
          ),
        ],
      ),
      drawer: Builder(
        builder: (context) {
          final (chatState, conversations, id) = context.select(
            (ChatState s) => (s, s.conversations, s.currentConversationId),
          );
          return Drawer(
            child: SafeArea(
              child: Column(
                children: [
                  Expanded(
                    child: ConversationListPage(
                      conversations: conversations,
                      currentConversationId: id,
                      onNewConversation: () {
                        Navigator.pop(context);
                        unawaited(OfflineSpeechService.instance.stopSpeaking());
                        chatState.createNewConversation();
                      },
                      onSelectConversation: (id) {
                        Navigator.pop(context);
                        unawaited(OfflineSpeechService.instance.stopSpeaking());
                        chatState.clearError();
                        chatState.loadConversation(id);
                      },
                      onDeleteConversation: (id) {
                        chatState.deleteConversation(id);
                      },
                    ),
                  ),
                  const Divider(height: 1),
                  ListTile(
                    leading: Icon(
                      Icons.settings_rounded,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                    title: Text(strings.settings),
                    subtitle: Text(strings.settingsSubtitle),
                    onTap: () async {
                      Navigator.pop(context);
                      FocusManager.instance.primaryFocus?.unfocus();
                      await Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => const SettingsPage()),
                      );
                      if (mounted) await chatState.reloadProviderSettings();
                    },
                  ),
                ],
              ),
            ),
          );
        },
      ),
      body: Builder(
        builder: (context) {
          final (chatState, characterId, characterModel) = context.select(
            (ChatState s) => (
              s,
              s.currentCharacter?.id,
              s.currentCharacter?.live2dModelPath,
            ),
          );
          final session = _observationCall ?? _callSession;
          final callActive = session?.active ?? false;
          final streaming = context.select(
            (ChatState state) => state.isStreaming,
          );
          final attention = switch (session?.phase) {
            CallPhase.listening => AvatarAttention.listening,
            CallPhase.thinking => AvatarAttention.thinking,
            CallPhase.speaking => AvatarAttention.idle,
            _ when streaming => AvatarAttention.thinking,
            _ => AvatarAttention.idle,
          };
          final overridePath = _modelOverrideCharacterId == characterId
              ? _modelOverridePath
              : null;
          final configuredPath =
              overridePath?.trim() ?? characterModel?.trim() ?? '';
          final fallback = characterId == null
              ? _uiPreferences?.defaultAvatar ?? ''
              : '';
          final modelPath = configuredPath.isNotEmpty
              ? configuredPath
              : fallback.isNotEmpty
              ? fallback
              : Live2dModelPaths.bundledMao;
          final keyboardVisible = MediaQuery.viewInsetsOf(context).bottom > 0;
          final showHistory = !_stageOnly && _showTranscript;
          return ChatStageLayout(
            stageOnly: _stageOnly,
            typingActions: keyboardVisible && !_stageOnly
                ? _buildStageActions(
                    chatState,
                    modelPath,
                    callActive,
                    corners: true,
                  )
                : null,
            stage: Stack(
              fit: StackFit.expand,
              children: [
                TickerMode(
                  enabled: _routeVisible,
                  child: Offstage(
                    // A pushed route must not keep painting the Live2D platform
                    // view through a translucent page. Offstage stops the platform
                    // view from being painted as soon as the chat route stops being
                    // current, so the settings transition shows the aurora and not
                    // a frozen avatar under the new page.
                    offstage: !_routeVisible,
                    child: RepaintBoundary(
                      child: Live2dAvatar(
                        key: ValueKey(modelPath),
                        modelPath: modelPath,
                        controller: _avatarController,
                        attention: attention,
                        showDiagnosticsButton: _stageOnly,
                        highRefreshRate: _stageOnly,
                        onTap: _handleAvatarTap,
                        onTouch: _handleAvatarTap,
                      ),
                    ),
                  ),
                ),
                if (_stageOnly) ...[
                  if (_observation != null)
                    Align(
                      alignment: Alignment.topRight,
                      child: SafeArea(
                        child: IconButton.filledTonal(
                          tooltip: strings.cameraObservationStop,
                          onPressed: _stopObservation,
                          icon: const Icon(Icons.videocam_off_outlined),
                        ),
                      ),
                    ),
                  Align(
                    alignment: Alignment.topLeft,
                    child: SafeArea(
                      child: IconButton.filledTonal(
                        tooltip: MaterialLocalizations.of(
                          context,
                        ).backButtonTooltip,
                        icon: const Icon(Icons.fullscreen_exit),
                        onPressed: () => setState(() => _stageOnly = false),
                      ),
                    ),
                  ),
                ],
              ],
            ),
            history: showHistory
                ? LayoutBuilder(
                    builder: (context, box) {
                      if (box.maxHeight < 64) return const SizedBox.shrink();
                      return Stack(
                        fit: StackFit.expand,
                        children: [
                          _buildTranscriptPanel(chatState),
                          if (_showScrollToBottom)
                            Positioned(
                              right: 16,
                              bottom: 12,
                              child: AnimatedBuilder(
                                animation: _fabController,
                                child: FloatingActionButton.small(
                                  onPressed: () => _scrollToBottom(),
                                  child: const Icon(Icons.keyboard_arrow_down),
                                ),
                                builder: (context, child) => Transform.scale(
                                  scale: _fabController.value.clamp(0.0, 1.06),
                                  child: child,
                                ),
                              ),
                            ),
                        ],
                      );
                    },
                  )
                : null,
            controls: Column(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                if (_stageOnly)
                  ValueListenableBuilder<String>(
                    valueListenable: _caption,
                    builder: (_, text, _) => text.isEmpty
                        ? const SizedBox.shrink()
                        : SafeArea(
                            top: false,
                            child: Chip(
                              label: Text(
                                text,
                                maxLines: 3,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                  ),
                if (!_stageOnly) ...[
                  ValueListenableBuilder<String>(
                    valueListenable: _caption,
                    builder: (context, text, _) => text.isEmpty
                        ? const SizedBox.shrink()
                        : Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 6,
                            ),
                            child: Semantics(
                              liveRegion: true,
                              child: Material(
                                color: theme.colorScheme.surfaceContainerHigh,
                                shape: AppShapes.field,
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 16,
                                    vertical: 8,
                                  ),
                                  child: _catalogTrack != null
                                      ? TextButton.icon(
                                          icon: const Icon(
                                            Icons.open_in_new,
                                            size: 16,
                                          ),
                                          label: Text(
                                            '$text\n${strings.recordingOpenOriginal}',
                                            textAlign: TextAlign.center,
                                          ),
                                          onPressed: () async {
                                            final track = _catalogTrack;
                                            if (track == null) return;
                                            try {
                                              await RecordingLibrary.instance
                                                  .openTrack(track.store);
                                            } on Exception {
                                              if (mounted) {
                                                _showCaption(
                                                  strings.recordingSearchFailed,
                                                );
                                              }
                                            }
                                          },
                                        )
                                      : Text(
                                          text,
                                          textAlign: TextAlign.center,
                                          maxLines: keyboardVisible ? 2 : null,
                                          overflow: keyboardVisible
                                              ? TextOverflow.ellipsis
                                              : null,
                                        ),
                                ),
                              ),
                            ),
                          ),
                  ),
                  Builder(
                    builder: (context) {
                      final (error, canRetry) = context.select(
                        (ChatState s) =>
                            (s.errorMessage, s.currentConversationId != null),
                      );
                      if (error == null) return const SizedBox.shrink();
                      final banner = ChatErrorBanner(
                        message: error,
                        canRetry:
                            canRetry &&
                            _observation == null &&
                            _closingObservation == null,
                        onRetry: _handleRetry,
                        onDismiss: chatState.clearError,
                      );
                      return keyboardVisible
                          ? ConstrainedBox(
                              constraints: const BoxConstraints(maxHeight: 112),
                              child: SingleChildScrollView(child: banner),
                            )
                          : banner;
                    },
                  ),
                  if (!keyboardVisible)
                    _buildStageActions(chatState, modelPath, callActive),
                  AgentActivity(
                    progress: _observation == null
                        ? chatState.agentProgress
                        : _observationAgentProgress,
                  ),
                  if (_observation != null)
                    ValueListenableBuilder(
                      valueListenable: _observationAgentReply,
                      builder: (_, reply, _) => reply == null
                          ? const SizedBox.shrink()
                          : ConstrainedBox(
                              constraints: const BoxConstraints(maxHeight: 160),
                              child: SingleChildScrollView(
                                primary: false,
                                child: MessageBubble(
                                  content: reply.text,
                                  isUser: false,
                                  model: '',
                                  timestamp: reply.timestamp,
                                ),
                              ),
                            ),
                    ),
                ],
                Visibility(
                  visible: !_stageOnly,
                  maintainState: true,
                  child: AnimatedBuilder(
                    animation: Listenable.merge([
                      OfflineSpeechService.instance,
                      _cameraState,
                    ]),
                    builder: (context, _) {
                      final speech = OfflineSpeechService.instance;
                      return ChatInput(
                        isStreaming: context.select(
                          (ChatState s) => s.isStreaming,
                        ),
                        onSend: _handleSend,
                        onStop: () {
                          if (_observation != null) {
                            unawaited(_stopObservation());
                            return;
                          }
                          unawaited(
                            OfflineSpeechService.instance.stopSpeaking(),
                          );
                          unawaited(chatState.stopGeneration());
                        },
                        onVoiceInput: _toggleListening,
                        isListening: speech.listening,
                        voiceEnabled:
                            _closingObservation == null &&
                            (_observation == null
                                ? speech.capabilities.offlineStt
                                : _closingObservationMic == null &&
                                      _camera.latest.isObserving &&
                                      speech.capabilities.offlineStt),
                        voiceTooltip: _observation == null
                            ? null
                            : _observationCall == null
                            ? strings.observationWithListening
                            : strings.observationMute,
                        allowVoiceDuringStreaming: callActive,
                        dictatedText:
                            callActive ||
                                _observation != null ||
                                _closingObservation != null
                            ? ''
                            : speech.recognizedText,
                        maxLines: keyboardVisible ? 3 : 5,
                      );
                    },
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildStageActions(
    ChatState chatState,
    String modelPath,
    bool callActive, {
    bool corners = false,
  }) {
    final strings = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final android = theme.platform == TargetPlatform.android;
    final historyLabel = _showTranscript
        ? strings.hideConversation
        : strings.showConversation;
    final callLabel = callActive
        ? strings.endContinuousCall
        : strings.startContinuousCall;
    final callIcon = callActive ? Icons.call_end_outlined : Icons.call_outlined;
    final toggleCall = _observation == null ? _toggleCall : null;
    void toggleHistory() {
      setState(() => _showTranscript = !_showTranscript);
    }

    return Center(
      heightFactor: 1,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 864),
        child: LayoutBuilder(
          builder: (context, space) {
            final compact = corners || space.maxWidth < 260;
            final labelled =
                !corners &&
                space.maxWidth >= 320 &&
                MediaQuery.textScalerOf(context).scale(14) <= 20;
            final historyIcon = Icon(
              _showTranscript ? Icons.forum : Icons.forum_outlined,
              size: 20,
            );
            return ValueListenableBuilder<CameraObservationState>(
              valueListenable: _cameraState,
              builder: (context, state, _) {
                final observing = state.isObserving || state.isStarting;
                final cameraLabel = observing
                    ? strings.cameraObservationStop
                    : strings.cameraObservationStart;
                final cameraIcon = observing
                    ? Icons.videocam_off_outlined
                    : Icons.videocam_outlined;
                final modelMenu = Builder(
                  builder: (buttonContext) => IconButton(
                    tooltip: strings.live2dModel,
                    icon: Icon(
                      compact
                          ? Icons.more_horiz
                          : Icons.face_retouching_natural,
                      size: 21,
                    ),
                    onPressed: () => _showStageMenu(buttonContext, [
                      if (compact) ...[
                        _stageMenuItem(callIcon, callLabel, toggleCall),
                        if (android)
                          _stageMenuItem(
                            cameraIcon,
                            cameraLabel,
                            _toggleCameraObservation,
                          ),
                      ],
                      for (final entry in {
                        Live2dModelPaths.bundledMao: defaultCompanionName,
                        Live2dModelPaths.bundledDeepSeek: 'DeepSeek',
                      }.entries)
                        _stageMenuItem(
                          modelPath == entry.key
                              ? Icons.check
                              : Icons.face_outlined,
                          entry.value,
                          _isImportingLive2d
                              ? null
                              : () => _selectStageModel(chatState, entry.key),
                        ),
                      _stageMenuItem(Icons.fullscreen, strings.avatarStage, () {
                        FocusManager.instance.primaryFocus?.unfocus();
                        setState(() => _stageOnly = true);
                      }),
                      _stageMenuItem(
                        Icons.folder_open_outlined,
                        strings.importLive2dModel,
                        _isImportingLive2d ? null : _importLive2dModel,
                      ),
                      if (android)
                        _stageMenuItem(
                          Icons.wallpaper,
                          strings.liveWallpaper,
                          () async {
                            try {
                              await Live2dModelImporter.setWallpaper(modelPath);
                            } on Exception catch (e) {
                              if (mounted) _showCaption('$e');
                            }
                          },
                        ),
                      if (android ||
                          {
                            TargetPlatform.windows,
                            TargetPlatform.linux,
                            TargetPlatform.macOS,
                          }.contains(theme.platform))
                        _stageMenuItem(
                          Icons.info_outline,
                          strings.live2dDiagnosticsTooltip,
                          _avatarController.showDiagnostics,
                        ),
                    ]),
                  ),
                );
                return Padding(
                  padding: EdgeInsets.symmetric(horizontal: compact ? 4 : 16),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      if (labelled)
                        Flexible(
                          child: Tooltip(
                            message: historyLabel,
                            child: TextButton.icon(
                              onPressed: toggleHistory,
                              icon: historyIcon,
                              label: Text(
                                strings.conversation,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              style: TextButton.styleFrom(
                                foregroundColor: _showTranscript
                                    ? theme.colorScheme.primary
                                    : theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        )
                      else
                        IconButton(
                          tooltip: historyLabel,
                          icon: historyIcon,
                          onPressed: toggleHistory,
                        ),
                      if (!compact) const Spacer(),
                      modelMenu,
                      if (!compact) ...[
                        IconButton(
                          tooltip: callLabel,
                          onPressed: toggleCall,
                          color: callActive ? theme.colorScheme.error : null,
                          icon: Icon(callIcon, size: 21),
                        ),
                        if (android)
                          IconButton(
                            tooltip: cameraLabel,
                            onPressed: _toggleCameraObservation,
                            color: observing ? theme.colorScheme.primary : null,
                            icon: Icon(cameraIcon, size: 21),
                          ),
                      ],
                    ],
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }

  PopupMenuItem<VoidCallback> _stageMenuItem(
    IconData icon,
    String label,
    VoidCallback? action,
  ) => PopupMenuItem(
    value: action,
    enabled: action != null,
    child: Row(
      children: [
        Icon(icon, size: 20),
        const SizedBox(width: 12),
        Flexible(child: Text(label)),
      ],
    ),
  );

  Future<void> _showStageMenu(
    BuildContext buttonContext,
    List<PopupMenuEntry<VoidCallback>> entries,
  ) async {
    // Opening the menu can dismiss the IME and move its button. The page owns
    // the selection so it survives the switch between typing and idle layouts.
    final button = buttonContext.findRenderObject()! as RenderBox;
    final overlay =
        Navigator.of(context).overlay!.context.findRenderObject()! as RenderBox;
    final origin = button.localToGlobal(Offset.zero, ancestor: overlay);
    final action = await showMenu<VoidCallback>(
      context: context,
      position: RelativeRect.fromRect(
        origin & button.size,
        Offset.zero & overlay.size,
      ),
      items: entries,
    );
    if (mounted) action?.call();
  }

  Widget _buildTranscriptPanel(ChatState chatState) {
    final theme = Theme.of(context);
    final strings = AppLocalizations.of(context);
    return Material(
      color: theme.colorScheme.surfaceContainerLow,
      shape: AppShapes.sheet,
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          SizedBox(
            height: 48,
            child: Row(
              children: [
                const SizedBox(width: 16),
                Expanded(
                  child: Text(
                    strings.conversation,
                    style: theme.textTheme.titleSmall,
                  ),
                ),
                IconButton(
                  tooltip: strings.hideConversation,
                  onPressed: () => setState(() => _showTranscript = false),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: ChatMessageArea(
              chatState: chatState,
              readOnly: _observation != null || _closingObservation != null,
              scrollController: _scrollController,
              onChooseCharacter: _openCharacterList,
            ),
          ),
        ],
      ),
    );
  }
}
