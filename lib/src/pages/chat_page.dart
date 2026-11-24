import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback, MethodChannel;
import 'package:talk2u/src/services/sherpa_speech_service.dart';
import 'package:provider/provider.dart';
import 'package:talk2u/l10n/generated/app_localizations.dart';
import 'package:talk2u/src/l10n/provider_names.dart';
import 'package:talk2u/src/state/chat_state.dart';
import 'package:talk2u/src/rust/api/data_models.dart';
import 'package:talk2u/src/widgets/chat_input.dart';
import 'package:talk2u/src/pages/conversation_list_page.dart';
import 'package:talk2u/src/pages/character_list_page.dart';
import 'package:talk2u/src/pages/settings_page.dart';
import 'package:talk2u/src/services/call_session.dart';
import 'package:talk2u/src/services/camera_observation_service.dart';
import 'package:talk2u/src/services/companion_behavior.dart';
import 'package:talk2u/src/services/companion_tools.dart';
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
import 'package:talk2u/src/widgets/fluid_switcher.dart';
import 'package:talk2u/src/widgets/live2d_avatar.dart';
import 'package:talk2u/src/widgets/chat_execution_status.dart';
import 'package:talk2u/src/widgets/camera_observation_banner.dart';
import 'package:talk2u/src/widgets/chat_message_area.dart';
import 'package:talk2u/src/widgets/chat_error_banner.dart';
import 'package:talk2u/src/widgets/chat_options_sheet.dart';
import 'package:talk2u/src/widgets/contact_settings.dart';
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
      if (state == AppLifecycleState.paused &&
          (_backgroundCall || _backgroundMusic)) {
        unawaited(_camera.stop());
        return;
      }
      _leaveCompanion();
    }
  }

  void _leaveCompanion() {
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
    final previous = _cameraState.value;
    if (previous.status != state.status ||
        previous.reason != state.reason ||
        previous.faceDetected != state.faceDetected) {
      _cameraState.value = state;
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
    final speech = OfflineSpeechService.instance;
    if (signal == null ||
        !_foreground ||
        _route?.isCurrent == false ||
        _performing ||
        _caption.value.isNotEmpty && signal != CompanionSignal.smile ||
        speech.listening ||
        speech.speaking ||
        speech.generating ||
        _chatState?.isStreaming == true ||
        _callSession?.active == true) {
      return;
    }
    final strings = AppLocalizations.of(context);
    final (cue, text) = switch (signal) {
      CompanionSignal.arrival => ('greeting', strings.companionArrival),
      CompanionSignal.smile => ('happySoft', strings.companionSmile),
      CompanionSignal.closer => ('shySoft', strings.companionCloser),
      CompanionSignal.dim => ('thinkingSoft', strings.companionDim),
      CompanionSignal.concern => ('comfort', strings.ferConcern),
    };
    final mayAsk =
        signal == CompanionSignal.arrival ||
        signal == CompanionSignal.smile ||
        signal == CompanionSignal.concern;
    if (mayAsk && _chatState?.canAskCompanionQuestion == true && !_composing) {
      unawaited(
        _askAndReact(
          cue,
          smile: signal == CompanionSignal.smile,
          concern: signal == CompanionSignal.concern,
        ),
      );
    } else {
      _avatarController.perform(cue);
      if (_caption.value.isEmpty) {
        _showCaption(text, duration: const Duration(milliseconds: 2200));
      }
    }
  }

  String get _persona {
    final card = _chatState?.currentCharacter;
    return card == null
        ? ''
        : '${card.setting} ${card.description} ${card.tags.join(' ')}';
  }

  Future<String?> _openingQuestion({
    bool concern = false,
    bool smile = false,
    CallSession? call,
  }) async {
    final chat = _chatState;
    if (chat == null || !chat.canAskCompanionQuestion) return null;
    final strings = AppLocalizations.of(context);
    final song = _previousSong?.song.title(
      Localizations.localeOf(context).languageCode,
    );
    final question = companionOpening(
      strings,
      song: song,
      smile: smile,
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
      occasion: concern
          ? 'The local camera observed a sustained downturned expression. Gently offer company in character without assuming a feeling.'
          : openingOccasion(song: song, smile: smile),
      language: strings.localeName,
      fallback: concern ? strings.ferConcern : question,
      stillWelcome: () =>
          mounted &&
          _foreground &&
          _route?.isCurrent != false &&
          token == _interaction &&
          (call == null || call.canSpeakOpening) &&
          !_composing,
    );
  }

  Future<void> _askAndReact(
    String cue, {
    bool smile = false,
    bool concern = false,
  }) async {
    final token = _interaction;
    final question = await _openingQuestion(smile: smile, concern: concern);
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
    final state = _camera.latest;
    if (state.isObserving || state.isStarting) {
      await _camera.stop();
      return;
    }
    final strings = AppLocalizations.of(context);
    final enabled = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(strings.cameraObservationStart),
        content: Text(strings.cameraObservationDescription),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(strings.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(strings.cameraObservationEnable),
          ),
        ],
      ),
    );
    if (enabled != true || !mounted) return;
    await _camera.start();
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
    _chatState = chatState;
    _observedConversationId = chatState.currentConversationId;
    _handledResponseRevision = chatState.completedResponseRevision;
    chatState.addListener(_handleChatStateChanged);
    _responseEventSubscription?.cancel();
    _responseEventSubscription = chatState.responseEvents.listen(
      _handleResponseEvent,
    );
    _callSession ??= CallSession(
      port: OfflineSpeechService.instance,
      onSend: chatState.sendMessage,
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
    if (_lastAvatarCallPhase != session.phase) {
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
      if (previousId != null || chatState.currentCharacter != null) {
        _touchResponses = TouchResponses();
        _previousSong = null;
        _endInteraction();
        unawaited(OfflineSpeechService.instance.stopSpeaking());
        unawaited(_cancelNormalSpeech());
        unawaited(_callSession?.stop());
        unawaited(_camera.stop());
      }
      if (chatState.messages.isNotEmpty) _scheduleGreeting(chatState);
    }

    if (chatState.isStreaming != _lastStreamingState) {
      _lastStreamingState = chatState.isStreaming;
      if (chatState.isStreaming) {
        _cueText = '';
        _lastTextCue = -2000;
        _avatarController.perform('thinking');
      } else if (!OfflineSpeechService.instance.speaking &&
          !OfflineSpeechService.instance.generating &&
          _clock.elapsedMilliseconds - _lastTextCue > 1600) {
        _avatarController.perform('calm');
      }
    }
    if (chatState.isStreaming && _autoFollow) {
      _scheduleAutoScroll();
    }
    final session = _callSession;
    if (session == null || !session.active) return;
    if (chatState.errorMessage != null &&
        !chatState.isStreaming &&
        (session.phase == CallPhase.thinking ||
            session.phase == CallPhase.speaking)) {
      session.onResponseFailed();
    }
    if (chatState.completedResponseRevision <= _handledResponseRevision) {
      return;
    }
    _handledResponseRevision = chatState.completedResponseRevision;
    for (final message in chatState.messages.reversed) {
      if (message.role == MessageRole.assistant &&
          message.content.trim().isNotEmpty) {
        unawaited(session.onResponseCompleted(message.content));
        return;
      }
    }
    session.onResponseFailed();
  }

  void _scheduleAutoScroll() {
    if (_autoScrollScheduled) return;
    _autoScrollScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _autoScrollScheduled = false;
      if (!mounted || !_scrollController.hasClients) return;
      _scrollController.jumpTo(_scrollController.position.maxScrollExtent);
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
    return pos.maxScrollExtent - pos.pixels < 150;
  }

  @override
  void dispose() {
    _endBackgroundAudio(call: true);
    if (Platform.isAndroid) ContactSchedule.channel.setMethodCallHandler(null);
    WidgetsBinding.instance.removeObserver(this);
    _lostFaceTimer?.cancel();
    _endInteraction();
    _caption.dispose();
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
          _scrollController.position.maxScrollExtent,
          duration: AppMotion.swap,
          curve: AppMotion.emphasizedDecelerate,
        );
      } else {
        _scrollController.jumpTo(_scrollController.position.maxScrollExtent);
      }
    });
  }

  Future<void> _handleSend(
    String content, {
    CompanionPerformance? selection,
  }) async {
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

  Future<void> _perform(
    CompanionPerformance performance, {
    String? request,
  }) async {
    _endInteraction();
    final token = _interaction;
    _performing = true;
    bool recorded = false;
    var playingCatalog = false;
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
        if (!_camera.latest.isObserving && !_camera.latest.isStarting) {
          await _toggleCameraObservation();
        }
        if (!mounted || token != _interaction) return;
        var observation = _camera.latest;
        if (observation.isStarting) {
          observation = await _camera.states
              .firstWhere((s) => !s.isStarting)
              .timeout(
                const Duration(seconds: 65),
                onTimeout: () => _camera.latest,
              );
        }
        if (!mounted || token != _interaction || !observation.isObserving) {
          return;
        }
        final strings = AppLocalizations.of(context);
        final face = observation.primaryFace;
        final (cue, line) = face == null
            ? ('listening', strings.cameraObservationSearching)
            : (face.smile ?? 0) >= .82
            ? ('happySoft', strings.companionSmile)
            : (face.sadness ?? 0) >= .85
            ? ('comfort', strings.ferConcern)
            : ('listening', strings.cameraObservationDetected);
        record(line);
        _avatarController.perform(cue);
        _showCaption(line);
        if (_callSession?.active == true && MossTtsService.instance.ready) {
          await OfflineSpeechService.instance.speakToCompletion(line);
        }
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
        _catalogTrack = null;
        final strings = AppLocalizations.of(context);
        final line = playingCatalog
            ? strings.recordingPreviewFailed
            : strings.offlineTtsUnavailable('$error');
        _showCaption(line);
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
        _callSession?.phase == CallPhase.thinking ||
        _callSession?.phase == CallPhase.speaking) {
      // Leave the mouth, active motion and playback caption with the current turn.
      HapticFeedback.selectionClick();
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
    final strings = AppLocalizations.of(context);
    try {
      final speech = OfflineSpeechService.instance;
      if (!speech.capabilities.offlineTts) await speech.initialize();
      if (!speech.capabilities.offlineTts) {
        throw StateError(strings.noOfflineTtsVoice);
      }
      if (speech.speaking || speech.generating) await speech.stopSpeaking();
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

  void _openCharacterList() {
    Navigator.push(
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
  }

  void _showChatOptions() {
    final chatState = context.read<ChatState>();
    unawaited(
      showChatOptionsSheet(
        context,
        chatState: chatState,
        onRestartStory: _confirmRestartStory,
        onOpenSongbook: _openSongbook,
        onContactSettings: Platform.isAndroid ? _contactSettings : null,
        preferences: _uiPreferences,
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
              return IconButton(
                tooltip: playing
                    ? strings.stopReading
                    : speech.capabilities.offlineTts
                    ? strings.readLastReply
                    : strings.noOfflineTtsPack,
                onPressed: playing || speech.capabilities.offlineTts
                    ? () => _speakLastReply(context.read<ChatState>())
                    : null,
                icon: Icon(
                  playing
                      ? Icons.stop_circle_outlined
                      : Icons.volume_up_outlined,
                ),
              );
            },
          ),
          Builder(
            builder: (context) {
              final (isThinking, provider, model) = context.select(
                (ChatState s) =>
                    (s.enableThinking, s.selectedProvider, s.selectedModel),
              );
              return IconButton(
                icon: Icon(
                  isThinking ? Icons.psychology : Icons.psychology_outlined,
                  color: isThinking ? theme.colorScheme.primary : null,
                ),
                tooltip:
                    '${provider == null ? strings.notConfigured : providerDisplayName(provider, strings)} · $model',
                onPressed: () {
                  context.read<ChatState>().setEnableThinking(!isThinking);
                },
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
          final session = _callSession;
          final callActive = session?.active ?? false;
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
          final keyboardInset = MediaQuery.viewInsetsOf(context).bottom;
          return Stack(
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
                      onTap: _handleAvatarTap,
                      onTouch: _handleAvatarTap,
                    ),
                  ),
                ),
              ),
              if (_stageOnly) ...[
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
                Align(
                  alignment: Alignment.bottomCenter,
                  child: SafeArea(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: ValueListenableBuilder<String>(
                        valueListenable: _caption,
                        builder: (_, text, _) => text.isEmpty
                            ? const SizedBox.shrink()
                            : Chip(
                                label: Text(
                                  text,
                                  maxLines: 3,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                      ),
                    ),
                  ),
                ),
              ] else
                AnimatedPadding(
                  duration: AppMotion.of(context, AppMotion.swap),
                  curve: AppMotion.emphasizedDecelerate,
                  padding: EdgeInsets.only(bottom: keyboardInset),
                  child: Column(
                    children: [
                      Expanded(
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            Positioned(
                              left: 12,
                              top: 12,
                              child: SafeArea(
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    IconButton.filledTonal(
                                      tooltip: _showTranscript
                                          ? strings.hideConversation
                                          : strings.showConversation,
                                      onPressed: () => setState(
                                        () =>
                                            _showTranscript = !_showTranscript,
                                      ),
                                      icon: Icon(
                                        _showTranscript
                                            ? Icons.visibility_off_outlined
                                            : Icons.forum_outlined,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    MenuAnchor(
                                      builder: (context, menu, _) =>
                                          IconButton.filledTonal(
                                            tooltip: strings.live2dModel,
                                            icon: const Icon(
                                              Icons.face_retouching_natural,
                                            ),
                                            onPressed: _isImportingLive2d
                                                ? null
                                                : menu.open,
                                          ),
                                      menuChildren: [
                                        for (final entry in {
                                          Live2dModelPaths.bundledMao:
                                              defaultCompanionName,
                                          Live2dModelPaths.bundledDeepSeek:
                                              'DeepSeek',
                                        }.entries)
                                          MenuItemButton(
                                            leadingIcon: Icon(
                                              modelPath == entry.key
                                                  ? Icons.check
                                                  : Icons.face_outlined,
                                            ),
                                            onPressed: () async {
                                              final prefs = _uiPreferences;
                                              if (characterId == null) {
                                                await prefs?.setDefaultAvatar(
                                                  entry.key,
                                                );
                                              } else {
                                                await chatState
                                                    .setCurrentCharacterLive2dModelPath(
                                                      entry.key,
                                                    );
                                              }
                                              if (mounted &&
                                                  characterId ==
                                                      chatState
                                                          .currentCharacter
                                                          ?.id) {
                                                setState(() {
                                                  _modelOverridePath =
                                                      entry.key;
                                                  _modelOverrideCharacterId =
                                                      characterId;
                                                });
                                              }
                                            },
                                            child: Text(entry.value),
                                          ),
                                        MenuItemButton(
                                          leadingIcon: const Icon(
                                            Icons.fullscreen,
                                          ),
                                          onPressed: () =>
                                              setState(() => _stageOnly = true),
                                          child: Text(strings.avatarStage),
                                        ),
                                        MenuItemButton(
                                          leadingIcon: const Icon(
                                            Icons.folder_open_outlined,
                                          ),
                                          onPressed: _importLive2dModel,
                                          child: Text(
                                            strings.importLive2dModel,
                                          ),
                                        ),
                                        if (Theme.of(context).platform ==
                                            TargetPlatform.android)
                                          MenuItemButton(
                                            leadingIcon: const Icon(
                                              Icons.wallpaper,
                                            ),
                                            onPressed: () async {
                                              try {
                                                await Live2dModelImporter.setWallpaper(
                                                  modelPath,
                                                );
                                              } on Exception catch (e) {
                                                if (mounted) _showCaption('$e');
                                              }
                                            },
                                            child: Text(strings.liveWallpaper),
                                          ),
                                      ],
                                    ),
                                    const SizedBox(width: 8),
                                    IconButton.filled(
                                      tooltip: callActive
                                          ? strings.endContinuousCall
                                          : strings.startContinuousCall,
                                      onPressed: _toggleCall,
                                      icon: Icon(
                                        callActive
                                            ? Icons.call_end_outlined
                                            : Icons.call_outlined,
                                      ),
                                    ),
                                    if (Theme.of(context).platform ==
                                        TargetPlatform.android) ...[
                                      const SizedBox(width: 8),
                                      ValueListenableBuilder<
                                        CameraObservationState
                                      >(
                                        valueListenable: _cameraState,
                                        builder: (context, state, _) =>
                                            IconButton.filledTonal(
                                              tooltip:
                                                  state.isObserving ||
                                                      state.isStarting
                                                  ? strings
                                                        .cameraObservationStop
                                                  : strings
                                                        .cameraObservationStart,
                                              onPressed:
                                                  _toggleCameraObservation,
                                              icon: Icon(
                                                state.isObserving ||
                                                        state.isStarting
                                                    ? Icons
                                                          .videocam_off_outlined
                                                    : Icons.videocam_outlined,
                                              ),
                                            ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                            FluidSwitcher(
                              axis: Axis.vertical,
                              child: !_showTranscript
                                  ? const SizedBox.shrink(
                                      key: ValueKey('hidden'),
                                    )
                                  : Align(
                                      key: const ValueKey('transcript'),
                                      alignment: Alignment.bottomCenter,
                                      child: LayoutBuilder(
                                        builder: (context, constraints) {
                                          final factor = keyboardVisible
                                              ? 0.46
                                              : 0.58;
                                          final minimum = keyboardVisible
                                              ? 104.0
                                              : 180.0;
                                          final scaledHeight =
                                              constraints.maxHeight * factor;
                                          final targetHeight =
                                              scaledHeight < minimum
                                              ? minimum
                                              : scaledHeight;
                                          final panelHeight = targetHeight
                                              .clamp(0.0, constraints.maxHeight)
                                              .toDouble();
                                          return SizedBox(
                                            width: double.infinity,
                                            height: panelHeight,
                                            child: _buildTranscriptPanel(
                                              chatState,
                                            ),
                                          );
                                        },
                                      ),
                                    ),
                            ),
                            if (_showScrollToBottom && _showTranscript)
                              Positioned(
                                right: 16,
                                bottom: 12,
                                child: AnimatedBuilder(
                                  animation: _fabController,
                                  child: FloatingActionButton.small(
                                    onPressed: () => _scrollToBottom(),
                                    child: const Icon(
                                      Icons.keyboard_arrow_down,
                                    ),
                                  ),
                                  builder: (context, child) => Transform.scale(
                                    scale: _fabController.value.clamp(
                                      0.0,
                                      1.06,
                                    ),
                                    child: child,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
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
                                    color:
                                        theme.colorScheme.surfaceContainerHigh,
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
                                                  await RecordingLibrary
                                                      .instance
                                                      .openTrack(track.store);
                                                } on Exception {
                                                  if (mounted) {
                                                    _showCaption(
                                                      strings
                                                          .recordingSearchFailed,
                                                    );
                                                  }
                                                }
                                              },
                                            )
                                          : Text(
                                              text,
                                              textAlign: TextAlign.center,
                                            ),
                                    ),
                                  ),
                                ),
                              ),
                      ),
                      ValueListenableBuilder<CameraObservationState>(
                        valueListenable: _cameraState,
                        builder: (context, state, _) => FluidSwitcher(
                          axis: Axis.vertical,
                          child: CameraObservationBanner(
                            key: ValueKey(
                              'camera-${state.status}-${state.faceDetected}',
                            ),
                            state: state,
                            onClose: () => unawaited(_camera.stop()),
                          ),
                        ),
                      ),
                      Builder(
                        builder: (context) => ChatExecutionStatus(
                          offlineProvider: context.select(
                            (ChatState s) => s.usesAndroidOfflineProvider,
                          ),
                          session: _callSession,
                        ),
                      ),
                      Builder(
                        builder: (context) {
                          final (error, canRetry) = context.select(
                            (ChatState s) => (
                              s.errorMessage,
                              s.currentConversationId != null,
                            ),
                          );
                          if (error == null) return const SizedBox.shrink();
                          final banner = ChatErrorBanner(
                            message: error,
                            canRetry: canRetry,
                            onRetry: _handleRetry,
                            onDismiss: chatState.clearError,
                          );
                          return keyboardVisible
                              ? ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    maxHeight: 112,
                                  ),
                                  child: SingleChildScrollView(child: banner),
                                )
                              : banner;
                        },
                      ),
                      AnimatedBuilder(
                        animation: OfflineSpeechService.instance,
                        builder: (context, _) {
                          final speech = OfflineSpeechService.instance;
                          return ChatInput(
                            isStreaming: context.select(
                              (ChatState s) => s.isStreaming,
                            ),
                            onSend: _handleSend,
                            onStop: () {
                              unawaited(
                                OfflineSpeechService.instance.stopSpeaking(),
                              );
                              unawaited(chatState.stopGeneration());
                            },
                            onVoiceInput: _toggleListening,
                            isListening: speech.listening,
                            voiceEnabled: speech.capabilities.offlineStt,
                            allowVoiceDuringStreaming: callActive,
                            dictatedText: callActive
                                ? ''
                                : speech.recognizedText,
                            maxLines: keyboardVisible ? 3 : 5,
                          );
                        },
                      ),
                    ],
                  ),
                ),
            ],
          );
        },
      ),
    );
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
            child: Builder(
              builder: (context) {
                context.select(
                  (ChatState s) => (s.displayMessages, s.isStreaming),
                );
                return ChatMessageArea(
                  chatState: chatState,
                  scrollController: _scrollController,
                  onChooseCharacter: _openCharacterList,
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
