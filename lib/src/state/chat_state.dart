import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';
import 'package:talk2u/src/models/character.dart';
import 'package:talk2u/src/models/provider_profile.dart';
import 'package:talk2u/src/l10n/app_strings.dart';
import 'package:talk2u/src/prompts/persona_prompts.dart';
import 'package:talk2u/src/prompts/offline_prompt.dart';
import 'package:talk2u/src/prompts/companion_tool_prompt.dart';
import 'package:talk2u/src/rust/api/chat_api.dart' as rust_api;
import 'package:talk2u/src/rust/api/data_models.dart';
import 'package:talk2u/src/services/offline_llm_service.dart';
import 'package:talk2u/src/services/contact_schedule.dart';
import 'package:talk2u/src/services/companion_agent.dart';
import 'package:talk2u/src/services/photo_day.dart';
import 'package:talk2u/src/settings/ui_preferences.dart';

@visibleForTesting
typedef TestStreamSetup = void Function(Stream<ChatStreamEvent>, String);

typedef SaveAssistantMessage =
    Future<bool> Function({
      required String conversationId,
      required String content,
      required String model,
    });

const _companionModel = 'companion';

bool isCompanionOpening(Message message) =>
    message.role == MessageRole.assistant && message.model == _companionModel;

class ChatState extends ChangeNotifier with WidgetsBindingObserver {
  ChatState({
    this.preferences,
    Future<Conversation?> Function(String)? readConversation,
    Future<List<ConversationSummary>> Function()? listConversations,
    SaveAssistantMessage? saveAssistant,
  }) : _readConversation =
           readConversation ?? ((id) => rust_api.getConversation(id: id)),
       _listConversations = listConversations ?? rust_api.getConversationList,
       _saveAssistant = saveAssistant ?? rust_api.addAssistantMessageWithModel;

  final Future<Conversation?> Function(String) _readConversation;
  final Future<List<ConversationSummary>> Function() _listConversations;
  final SaveAssistantMessage _saveAssistant;
  final UiPreferences? preferences;
  String get runtimeContext => _turnContext(spoken: false);

  String _turnContext({required bool spoken}) {
    final now = DateTime.now();
    return '${spoken ? companionSpokenStyle : companionVisualStyle}\n'
        'Local time ${now.toIso8601String().split('.').first}. '
        'User gender preference ${preferences?.userGender.name ?? 'male'}.';
  }

  Future<String> inferTool(String instructions, String user) async {
    cancelOpeningDraft();
    await _stoppingDraft;
    final provider = selectedProvider;
    if (_disposed || _isStreaming || provider == null) return '';
    final selection = _selectionToken;
    final useLocal = await _useLocalForTurn();
    if (_disposed ||
        selection != _selectionToken ||
        !identical(provider, selectedProvider)) {
      return '';
    }
    if (useLocal) {
      final local = OfflineLlmService.instance;
      if (!local.modelReady || local.generating) return '';
      final ticket = _toolTicket = Object();
      try {
        return await local.generate([
          OfflineChatMessage(role: 'system', content: instructions),
          OfflineChatMessage(role: 'user', content: user),
        ], maxTokens: 96);
      } finally {
        if (identical(ticket, _toolTicket)) _toolTicket = null;
      }
    }
    if (!provider.isConfigured) return '';
    Message turn(MessageRole role, String text) => Message(
      id: '',
      role: role,
      content: text,
      model: '',
      timestamp: 0,
      messageType: MessageType.say,
    );
    return rust_api.draftCompanionLine(
      messages: [
        turn(MessageRole.system, instructions),
        turn(MessageRole.user, user),
      ],
      providerId: provider.id,
    );
  }

  Future<void> saveToolTurn(String request, String result) async {
    final selection = _selectionToken;
    final id = await _ensureConversation(selection);
    if (id == null || selection != _selectionToken || _disposed) return;
    if (!_conversationCharacterMap.containsKey(id)) {
      _conversationCharacterMap[id] = _currentCharacter?.id ?? 'default';
      await _saveConversationCharacterMap();
    }
    if (!await rust_api.saveToolTurn(
      conversationId: id,
      request: request,
      result: result,
    )) {
      throw StateError('Failed to save executed tool result');
    }
    if (selection == _selectionToken &&
        !_disposed &&
        _currentConversationId == id) {
      await loadConversation(id, preserveError: true);
      await refreshConversationList();
    }
  }

  Future<bool>? _questionWrite;
  Object? _openingDraft;
  Object? _toolTicket;
  bool _draftUsesOfflineModel = false;
  Future<void>? _stoppingDraft;
  bool _disposed = false;
  bool _observingLifecycle = false;
  bool _appActive = true;
  bool _preparingSend = false;
  int _selectionToken = 0;
  final _streamUpdates = ValueNotifier(0);
  Listenable get streamUpdates => _streamUpdates;
  final _agentProgress = ValueNotifier<AgentProgress?>(null);
  ValueListenable<AgentProgress?> get agentProgress => _agentProgress;
  StreamController<void>? _agentCancellation;

  @override
  void notifyListeners() {
    if (_disposed) return;
    // Only structural changes need a new immutable view; streaming content
    // updates keep the same message list and must not allocate one per frame.
    if (!identical(_messagesViewSource, _messages)) {
      _messagesView = UnmodifiableListView(_messages);
      _messagesViewSource = _messages;
      _displayMessagesCache = null;
    }
    super.notifyListeners();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _appActive = true;
      // Materialise whatever streamed while the app was in the background and
      // repaint once; no timer was running during that time.
      if (_isStreaming) {
        _streamUpdates.value++;
        notifyListeners();
      }
      return;
    }
    // A backgrounded app has no visible transcript. Cancelling the repaint
    // timer avoids 20 Hz wakeups while deltas keep buffering in memory.
    _appActive = false;
    _streamFlushTimer?.cancel();
    _streamFlushTimer = null;
  }

  @visibleForTesting
  bool get hasScheduledStreamFlush => _streamFlushTimer != null;

  String? _currentConversationId;
  bool _enableThinking = true;
  bool _isStreaming = false;
  // Deltas are appended to buffers; the materialised strings are produced at
  // most once per read, so a long reply does not allocate O(n) per token.
  final StringBuffer _streamingBuffer = StringBuffer();
  final StringBuffer _thinkingBuffer = StringBuffer();
  String _currentStreamingContent = '';
  String _currentThinkingContent = '';
  bool _streamingTextDirty = false;
  bool _thinkingTextDirty = false;
  List<Message> _messages = [];
  late UnmodifiableListView<Message> _messagesView = UnmodifiableListView(
    _messages,
  );
  Object? _messagesViewSource;
  List<Message>? _displayMessagesCache;
  (bool, String?)? _displayCacheKey;
  int _displayMessagesBuildCount = 0;
  String? _errorMessage;
  String? _lastFailedContent;
  List<ConversationSummary> _conversations = const [];
  int _listRequest = 0;
  StreamSubscription<ChatStreamEvent>? _streamSubscription;
  final StreamController<ChatStreamEvent> _responseEvents =
      StreamController<ChatStreamEvent>.broadcast(sync: true);

  Timer? _retryDoneTimer;

  Map<String, String> _conversationCharacterMap = {};
  Future<void> _mapWrite = Future.value();
  Character? _currentCharacter;

  String _selectedModel = 'glm-4.7';
  static const String chatModel = 'glm-4.7';
  static const String thinkingModel = 'glm-4-air';
  static const String flashModel = 'glm-4.7-flash';
  List<ProviderProfile> _providers = [];
  String _selectedProviderId = 'zhipu';

  DialogueStyle _dialogueStyle = DialogueStyle.mixed;

  Timer? _streamFlushTimer;
  static const _streamFlushInterval = Duration(milliseconds: 48);

  bool _doneEventReceived = false;
  bool _generationWasCancelled = false;
  int _completedResponseRevision = 0;
  String? _regeneratingMessageId;
  int _loadToken = 0;
  int _streamToken = 0;
  Set<String> _assistantIdsAtStreamStart = {};

  String? get currentConversationId => _currentConversationId;
  bool get enableThinking => _enableThinking;
  bool get isStreaming => _isStreaming;

  /// Reads persisted messages without changing the active transcript.
  Future<List<Message>?> readSavedMessages(String conversationId) async =>
      (await _readConversation(conversationId))?.messages;

  /// Raw reply events for consumers that must react before persistence.
  ///
  /// The call screen uses this to start TTS on the first sentence instead of
  /// waiting for the full reply to be saved and reloaded. The stream is
  /// broadcast and carries no state of its own; late subscribers simply miss
  /// earlier deltas, so consumers must read [currentStreamingContent] when they
  /// attach during an active turn.
  Stream<ChatStreamEvent> get responseEvents => _responseEvents.stream;

  String get currentStreamingContent {
    if (_streamingTextDirty) {
      _currentStreamingContent = _streamingBuffer.toString();
      _streamingTextDirty = false;
    }
    return _currentStreamingContent;
  }

  String get currentThinkingContent {
    if (_thinkingTextDirty) {
      _currentThinkingContent = _thinkingBuffer.toString();
      _thinkingTextDirty = false;
    }
    return _currentThinkingContent;
  }

  List<Message> get messages => _messagesView;
  String? get errorMessage => _errorMessage;
  String? get lastFailedContent => _lastFailedContent;
  int get completedResponseRevision => _completedResponseRevision;
  String? get regeneratingMessageId => _regeneratingMessageId;
  List<ConversationSummary> get conversations => _conversations;
  Character? get currentCharacter => _currentCharacter;
  String get currentPersona {
    final character = _currentCharacter;
    if (character != null) return character.buildSystemPrompt();
    final saved = _messages
        .where(
          (m) => m.role == MessageRole.system && m.content.trim().isNotEmpty,
        )
        .firstOrNull
        ?.content;
    return saved == null || isBundledCompanionPrompt(saved)
        ? defaultCompanionPrompt
        : saved;
  }

  String get selectedModel => _selectedModel;
  String get responseModel =>
      _streamAgentModel ??
      (usesAndroidOfflineProvider
          ? ProviderProfile.androidOffline.chatModel
          : _selectedModel);
  List<ProviderProfile> get providers => List.unmodifiable(_providers);
  String get selectedProviderId => _selectedProviderId;
  ProviderProfile? get selectedProvider {
    for (final provider in _providers) {
      if (provider.id == _selectedProviderId) return provider;
    }
    return null;
  }

  bool _streamUsesLocalModel = false;
  String? _streamAgentModel;
  bool get usesAndroidOfflineProvider => _isStreaming
      ? _streamUsesLocalModel
      : _selectedProviderId == ProviderProfile.androidOfflineId;

  Future<bool> _useLocalForTurn() async =>
      selectedProvider?.isLocal == true ||
      _messages.any((m) => m.model == PhotoDay.model) ||
      await OfflineLlmService.instance.deviceDisconnected;

  DialogueStyle get dialogueStyle => _dialogueStyle;

  List<Message> get displayMessages {
    final key = (_isStreaming, _regeneratingMessageId);
    if (_displayMessagesCache == null || _displayCacheKey != key) {
      _displayCacheKey = key;
      _displayMessagesBuildCount++;
      _displayMessagesCache = _messages
          .where((m) => m.role != MessageRole.system)
          .where((m) => !(isStreaming && m.id == _regeneratingMessageId))
          .toList(growable: false);
    }
    return _displayMessagesCache!;
  }

  @visibleForTesting
  int get displayMessagesBuildCount => _displayMessagesBuildCount;

  Future<void> initialize() async {
    if (!_observingLifecycle) {
      WidgetsBinding.instance.addObserver(this);
      _observingLifecycle = true;
    }
    // Restore character associations before a saved chat can be selected.
    // Reading history must succeed even when provider initialization fails.
    await _loadConversationCharacterMap();
    try {
      await CharacterStore.instance.load();
    } catch (e) {
      debugPrint('Failed to load character library: $e');
    }
    await refreshConversationList();
    try {
      final settings = await rust_api.getSettings();
      _applyProviderSettings(settings);
      await OfflineLlmService.instance.initialize();
      if (OfflineLlmService.instance.modelReady &&
          !_providers.any(
            (provider) => !provider.isLocal && provider.isConfigured,
          )) {
        final offline = _providers.where((provider) => provider.isLocal);
        if (offline.isNotEmpty) {
          _selectedProviderId = offline.first.id;
          _selectedModel = offline.first.chatModel;
          _enableThinking = false;
          await _persistSelectedProvider(offline.first);
        }
      }
    } catch (e) {
      debugPrint('Failed to initialize: $e');
    }
    notifyListeners();
  }

  void _applyProviderSettings(AppSettings settings) {
    _providers = ProviderProfile.withRuntimeDefaults(
      ProviderProfile.decodeList(settings.providersJson),
      includeAndroidOffline: OfflineLlmService.instance.supported,
    );
    final legacyZhipuKey = settings.apiKey?.trim();
    if (legacyZhipuKey?.isNotEmpty == true) {
      final zhipuIndex = _providers.indexWhere(
        (provider) => provider.id == 'zhipu',
      );
      if (zhipuIndex >= 0 &&
          _providers[zhipuIndex].apiKey?.trim().isNotEmpty != true) {
        _providers[zhipuIndex] = _providers[zhipuIndex].copyWith(
          apiKey: legacyZhipuKey,
        );
      }
    }
    _selectedProviderId =
        _providers.any((provider) => provider.id == settings.selectedProvider)
        ? settings.selectedProvider
        : _providers.first.id;
    _selectedModel = selectedProvider?.chatModel ?? settings.chatModel;
    _enableThinking =
        settings.enableThinkingByDefault &&
        (selectedProvider?.supportsThinking ?? false);
  }

  Future<void> reloadProviderSettings() async {
    try {
      _applyProviderSettings(await rust_api.getSettings());
      notifyListeners();
    } catch (error) {
      debugPrint('Failed to reload provider settings: $error');
    }
  }

  Future<void> setSelectedProvider(String providerId) async {
    if (_selectedProviderId == providerId || _isStreaming || _preparingSend) {
      return;
    }
    final provider = _providers.firstWhere((item) => item.id == providerId);
    _selectedProviderId = providerId;
    _selectedModel = provider.chatModel;
    _enableThinking = provider.supportsThinking && _enableThinking;
    notifyListeners();

    await _persistSelectedProvider(provider);
  }

  Future<void> _persistSelectedProvider(ProviderProfile provider) async {
    try {
      final old = await rust_api.getSettings();
      await rust_api.saveSettings(
        settings: AppSettings(
          apiKey: old.apiKey,
          defaultModel: provider.chatModel,
          enableThinkingByDefault: old.enableThinkingByDefault,
          chatModel: provider.chatModel,
          thinkingModel: provider.thinkingModel ?? '',
          selectedProvider: provider.id,
          providersJson: ProviderProfile.encodeList(_providers),
        ),
      );
    } catch (error) {
      debugPrint('Failed to persist selected provider: $error');
    }
  }

  void setSelectedModel(String model) {
    _selectedModel = model;
    if (model == selectedProvider?.thinkingModel) {
      _enableThinking = true;
    }
    notifyListeners();
  }

  void setDialogueStyle(DialogueStyle style) {
    _dialogueStyle = style;
    if (_currentConversationId != null) {
      rust_api.setDialogueStyle(
        conversationId: _currentConversationId!,
        style: style,
      );
    }
    notifyListeners();
  }

  Future<String> get _mapFilePath async {
    final appDir = await getApplicationDocumentsDirectory();
    return '${appDir.path}/conversation_character_map.json';
  }

  Future<void> _loadConversationCharacterMap() async {
    try {
      final path = await _mapFilePath;
      final file = File(path);
      if (await file.exists()) {
        final content = await file.readAsString();
        final map = jsonDecode(content) as Map<String, dynamic>;
        _conversationCharacterMap = map.cast<String, String>();
      }
    } catch (e) {
      debugPrint('Failed to load conversation-character map: $e');
    }
  }

  Future<void> _saveConversationCharacterMap() {
    final snapshot = jsonEncode(_conversationCharacterMap);
    return _mapWrite = _mapWrite.then((_) async {
      try {
        final path = await _mapFilePath;
        final staging = File('$path.tmp');
        await staging.writeAsString(snapshot, flush: true);
        await staging.rename(path);
      } catch (e) {
        debugPrint('Failed to save conversation-character map: $e');
      }
    });
  }

  Future<void> refreshConversationList() async {
    final request = ++_listRequest;
    try {
      final conversations = await _listConversations();
      if (_disposed || request != _listRequest) return;
      _conversations = List.unmodifiable(conversations);
      notifyListeners();
    } catch (e) {
      debugPrint('Failed to load conversations: $e');
    }
  }

  Future<void> createNewConversation() async {
    try {
      _abortActiveGeneration();
      final selectionToken = _selectionToken;
      final conv = await rust_api.createConversation();
      if (_disposed || selectionToken != _selectionToken) return;
      _currentConversationId = conv.id;
      _messages = [];
      _resetStreamText();
      _errorMessage = null;
      _currentCharacter = null;
      await refreshConversationList();
      notifyListeners();
    } catch (e) {
      debugPrint('Failed to create conversation: $e');
    }
  }

  Future<void> startCharacterChat(Character character) async {
    try {
      _abortActiveGeneration();
      final selectionToken = _selectionToken;
      final conv = await rust_api.createConversation();
      if (_disposed || selectionToken != _selectionToken) return;
      _currentConversationId = conv.id;
      _messages = [];
      _resetStreamText();
      _errorMessage = null;
      _currentCharacter = character;

      _conversationCharacterMap[conv.id] = character.id;
      await _saveConversationCharacterMap();

      final systemPrompt = character.buildSystemPrompt();
      await rust_api.addSystemMessage(
        conversationId: conv.id,
        content: systemPrompt,
      );

      if (character.greeting.isNotEmpty) {
        await rust_api.addAssistantMessage(
          conversationId: conv.id,
          content: character.greeting,
        );
      }

      if (_disposed || selectionToken != _selectionToken) return;
      await loadConversation(conv.id);
      await refreshConversationList();
    } catch (e) {
      debugPrint('Failed to start character chat: $e');
    }
  }

  Future<void> setCurrentCharacterLive2dModelPath(String modelPath) async {
    final character = _currentCharacter;
    if (character == null) return;
    final updated = character.copyWith(
      live2dModelPath: modelPath,
      updatedAt: DateTime.now().millisecondsSinceEpoch,
    );
    await CharacterStore.instance.save(updated);
    if (_currentCharacter?.id != updated.id) return;
    _currentCharacter = updated;
    notifyListeners();
  }

  void refreshCurrentCharacter() {
    final active = _currentCharacter;
    if (active == null) return;
    final updated = CharacterStore.instance.getById(active.id);
    if (updated == null || identical(active, updated)) return;
    cancelOpeningDraft();
    _currentCharacter = updated;
    notifyListeners();
  }

  Future<bool> loadConversation(String id, {bool preserveError = false}) async {
    if (_currentConversationId != id) {
      _abortActiveGeneration();
    }
    final token = ++_loadToken;
    try {
      final conv = await _readConversation(id);
      // A newer load or a new generation started while this read was in
      // flight; applying it now would overwrite fresher UI state.
      if (_disposed || token != _loadToken) return false;
      if (conv != null) {
        _regeneratingMessageId = null;
        _currentConversationId = conv.id;
        _messages = conv.messages;
        if (!preserveError) {
          _errorMessage = null;
        }
        _resetStreamText();
        _dialogueStyle = conv.dialogueStyle;

        final characterId = _conversationCharacterMap[id];
        if (characterId != null) {
          _currentCharacter = CharacterStore.instance.getById(characterId);
        } else {
          _currentCharacter = null;
        }

        notifyListeners();
        return true;
      }
      return false;
    } catch (e) {
      debugPrint('Failed to load conversation: $e');
      return false;
    }
  }

  Future<void> deleteConversation(String id) async {
    try {
      if (_currentConversationId == id) {
        _abortActiveGeneration();
      }
      await rust_api.deleteConversation(id: id);
      if (Platform.isAndroid) {
        ContactSchedule.channel.invokeMethod<void>('forget', {
          'conversation': id,
        }).ignore();
      }
      if (_currentConversationId == id) {
        _currentConversationId = null;
        _messages = [];
        _currentCharacter = null;
      }
      _conversationCharacterMap.remove(id);
      await _saveConversationCharacterMap();
      await refreshConversationList();
      notifyListeners();
    } catch (e) {
      debugPrint('Failed to delete conversation: $e');
    }
  }

  Future<void> deleteMessage(String messageId) async {
    if (_currentConversationId == null || _isStreaming) return;
    try {
      await rust_api.deleteMessage(
        conversationId: _currentConversationId!,
        messageId: messageId,
      );
      _messages = List.from(_messages)..removeWhere((m) => m.id == messageId);
      notifyListeners();
      await refreshConversationList();
    } catch (e) {
      debugPrint('Failed to delete message: $e');
    }
  }

  Future<void> editMessage(String messageId, String newContent) async {
    if (_currentConversationId == null || _isStreaming) return;
    if (newContent.trim().isEmpty) return;
    try {
      final success = await rust_api.editMessage(
        conversationId: _currentConversationId!,
        messageId: messageId,
        newContent: newContent,
      );
      if (success) {
        await loadConversation(_currentConversationId!);
        await refreshConversationList();
      }
    } catch (e) {
      debugPrint('Failed to edit message: $e');
    }
  }

  Future<void> rollbackToMessage(String messageId) async {
    if (_currentConversationId == null || _isStreaming) return;
    try {
      final deletedIds = await rust_api.rollbackToMessage(
        conversationId: _currentConversationId!,
        messageId: messageId,
      );
      if (deletedIds.isNotEmpty) {
        await loadConversation(_currentConversationId!);
        await refreshConversationList();
      }
    } catch (e) {
      debugPrint('Failed to rollback to message: $e');
    }
  }

  Future<void> editAndResend(String messageId, String newContent) async {
    if (_currentConversationId == null ||
        _isStreaming ||
        _preparingSend ||
        _disposed) {
      return;
    }
    if (newContent.trim().isEmpty) return;
    final conversationId = _currentConversationId!;
    final selectionToken = _selectionToken;
    _preparingSend = true;
    try {
      await rust_api.rollbackToMessage(
        conversationId: conversationId,
        messageId: messageId,
      );
      if (_disposed || selectionToken != _selectionToken) return;
      if (!await loadConversation(conversationId)) return;
      if (_disposed || selectionToken != _selectionToken) return;
    } catch (error) {
      if (!_disposed && selectionToken == _selectionToken) {
        setError(AppStrings.current.editResendFailed('$error'));
      }
      return;
    } finally {
      _preparingSend = false;
    }
    await sendMessage(newContent);
  }

  Future<void> regenerateResponse(String assistantMessageId) async {
    if (_currentConversationId == null ||
        _isStreaming ||
        _preparingSend ||
        _disposed) {
      return;
    }
    final conversationId = _currentConversationId!;
    final selectionToken = _selectionToken;
    _preparingSend = true;
    try {
      final msgIndex = _messages.indexWhere((m) => m.id == assistantMessageId);
      if (msgIndex < 0 || isCompanionOpening(_messages[msgIndex])) return;
      final rejectedReply = _messages[msgIndex].content;
      final request = _messages.reversed
          .skip(_messages.length - msgIndex)
          .where((message) => message.role == MessageRole.user)
          .firstOrNull;
      final agent = CompanionAgentPlan.fromUser(request?.content ?? '');
      final local = agent != null || await _useLocalForTurn();
      if (_disposed || selectionToken != _selectionToken) return;
      if (local && agent == null && !await _localModelReady()) {
        return;
      }
      if (_disposed || selectionToken != _selectionToken) return;

      final hasLaterMessages = _messages
          .skip(msgIndex + 1)
          .any((message) => message.role != MessageRole.system);

      // The remote pipeline replaces the trailing reply in place: keeping it
      // lets Rust extract the previous text for an explicit anti-repetition
      // directive. Older replies, and the on-device provider (which appends),
      // still need a rollback first.
      if (hasLaterMessages || local) {
        await rust_api.rollbackToMessage(
          conversationId: conversationId,
          messageId: assistantMessageId,
        );
        if (_disposed || selectionToken != _selectionToken) return;
        if (!await loadConversation(conversationId)) return;
        if (_disposed || selectionToken != _selectionToken) return;
      } else {
        _regeneratingMessageId = assistantMessageId;
      }

      _cancelExistingSubscription();
      startStreaming(local: local, agent: agent);

      if (usesAndroidOfflineProvider) {
        await _generateOfflineAssistant(
          conversationId,
          avoidRepeat: rejectedReply,
          agent: agent,
        );
        return;
      }

      final stream = rust_api.regenerateResponse(
        runtimeContext: runtimeContext,
        persona: currentPersona,
        conversationId: conversationId,
        providerId: _selectedProviderId,
        model: _selectedModel,
        enableThinking: _enableThinking,
      );

      _listenToChatStream(stream, conversationId);
    } catch (e) {
      debugPrint('Failed to regenerate response: $e');
      if (_disposed || selectionToken != _selectionToken) return;
      _regeneratingMessageId = null;
      if (_isStreaming) endStreaming();
      await loadConversation(conversationId, preserveError: true);
    } finally {
      _preparingSend = false;
    }
  }

  Future<void> restartStory() async {
    final conversationId = _currentConversationId;
    if (conversationId == null || _disposed) return;
    _abortActiveGeneration();
    final selectionToken = _selectionToken;
    try {
      final success = await rust_api.restartStory(
        conversationId: conversationId,
      );
      if (_disposed || selectionToken != _selectionToken) return;
      if (success) {
        await loadConversation(conversationId);
        await refreshConversationList();
      }
    } catch (e) {
      debugPrint('Failed to restart story: $e');
    }
  }

  void setEnableThinking(bool enabled) {
    _enableThinking =
        enabled &&
        (_providers.isEmpty || (selectedProvider?.supportsThinking ?? false));
    notifyListeners();
  }

  void _cancelExistingSubscription() {
    _streamSubscription?.cancel();
    _streamSubscription = null;
  }

  void _abortActiveGeneration() {
    cancelOpeningDraft();
    _questionWrite = null;
    _selectionToken++;
    _loadToken++;
    _streamToken++;
    _retryDoneTimer?.cancel();
    final wasStreaming = _isStreaming;
    final previous = _currentConversationId;
    _generationWasCancelled = true;
    _cancelAgent();
    _cancelExistingSubscription();
    if (wasStreaming && previous != null) {
      unawaited(_cancelBackend(previous, usesAndroidOfflineProvider));
    }
    if (wasStreaming) endStreaming();
  }

  Future<void> _cancelBackend(String conversationId, bool offline) async {
    try {
      if (offline) {
        await OfflineLlmService.instance.stopGeneration();
      } else {
        await rust_api.cancelGeneration(conversationId: conversationId);
      }
    } catch (error) {
      debugPrint('[ChatState] Failed to cancel generation: $error');
    }
  }

  void startStreaming({bool? local, CompanionAgentPlan? agent}) {
    // Any pending conversation read belongs to the previous turn and must not
    // clear the stream that is about to start.
    _loadToken++;
    _streamToken++;
    _retryDoneTimer?.cancel();
    _assistantIdsAtStreamStart = _messages
        .where((message) => message.role == MessageRole.assistant)
        .map((message) => message.id)
        .toSet();
    _streamUsesLocalModel = local ?? (selectedProvider?.isLocal == true);
    _streamAgentModel = agent?.model;
    _isStreaming = true;
    _resetStreamText();
    _errorMessage = null;
    _doneEventReceived = false;
    _generationWasCancelled = false;
    _streamFlushTimer?.cancel();
    _streamFlushTimer = null;
    notifyListeners();
  }

  /// One repaint per ~48 ms of deltas, with no timer while the stream is idle.
  void _scheduleStreamFlush() {
    if (!_appActive) return;
    if (_streamFlushTimer != null) return;
    _streamFlushTimer = Timer(_streamFlushInterval, () {
      _streamFlushTimer = null;
      if (!_isStreaming) return;
      _streamUpdates.value++;
    });
  }

  void _emitResponseEvent(ChatStreamEvent event) {
    if (_disposed || _responseEvents.isClosed) return;
    _responseEvents.add(event);
  }

  void appendStreamingContent(String delta) {
    if (delta.isEmpty) return;
    if (_streamingBuffer.isEmpty) {
      _streamingBuffer.write(_currentStreamingContent);
    }
    _streamingBuffer.write(delta);
    _streamingTextDirty = true;
    _scheduleStreamFlush();
  }

  void _replaceStreamingContent(String content) {
    _streamingBuffer.clear();
    _currentStreamingContent = content;
    _streamingTextDirty = false;
    _scheduleStreamFlush();
  }

  /// The on-device bridge reports whole snapshots, not deltas. Convert a
  /// snapshot into the same event contract the cloud stream uses, so the call
  /// screen can start TTS from the first completed sentence in both modes.
  void _applyOfflineStreamingText(String text) {
    if (_disposed || !_isStreaming || _generationWasCancelled) return;
    final previous = currentStreamingContent;
    if (text.startsWith(previous)) {
      final delta = text.substring(previous.length);
      if (delta.isNotEmpty) {
        _emitResponseEvent(ChatStreamEvent.contentDelta(delta));
      }
    } else {
      _emitResponseEvent(const ChatStreamEvent.retryReset());
      if (text.isNotEmpty) {
        _emitResponseEvent(ChatStreamEvent.contentDelta(text));
      }
    }
    _replaceStreamingContent(text);
  }

  void appendThinkingContent(String delta) {
    if (delta.isEmpty) return;
    _thinkingBuffer.write(delta);
    _thinkingTextDirty = true;
    _scheduleStreamFlush();
  }

  void _resetStreamText() {
    _streamingBuffer.clear();
    _thinkingBuffer.clear();
    _currentStreamingContent = '';
    _currentThinkingContent = '';
    _streamingTextDirty = false;
    _thinkingTextDirty = false;
  }

  void endStreaming() {
    _isStreaming = false;
    _streamAgentModel = null;
    _agentProgress.value = null;
    // Release delta chunks even when recovery retains the materialized text.
    if (_streamingTextDirty) {
      _currentStreamingContent = _streamingBuffer.toString();
    }
    if (_thinkingTextDirty) {
      _currentThinkingContent = _thinkingBuffer.toString();
    }
    _streamingTextDirty = false;
    _thinkingTextDirty = false;
    _streamingBuffer.clear();
    _thinkingBuffer.clear();
    _assistantIdsAtStreamStart = const {};
    _streamFlushTimer?.cancel();
    _streamFlushTimer = null;
    _regeneratingMessageId = null;
    notifyListeners();
  }

  void _listenToChatStream(
    Stream<ChatStreamEvent> stream,
    String conversationId,
  ) {
    final streamToken = _streamToken;
    _streamSubscription = stream.listen(
      (event) {
        if (_disposed || streamToken != _streamToken || _doneEventReceived) {
          return;
        }
        if (_currentConversationId != conversationId) return;

        _emitResponseEvent(event);
        // Synchronous consumers may switch conversations or start another turn.
        if (_disposed ||
            streamToken != _streamToken ||
            _currentConversationId != conversationId) {
          return;
        }
        try {
          event.when(
            contentDelta: (delta) {
              if (!_generationWasCancelled) appendStreamingContent(delta);
            },
            thinkingDelta: (delta) {
              if (!_generationWasCancelled) appendThinkingContent(delta);
            },
            retryReset: () {
              _resetStreamText();
              _scheduleStreamFlush();
            },
            generationCancelled: () {
              _generationWasCancelled = true;
            },
            done: () {
              _doneEventReceived = true;
              unawaited(_finishStream(conversationId, streamToken));
            },
            error: (msg) {
              _errorMessage = msg;
              debugPrint('[ChatState] Stream error event: $msg');
              notifyListeners();
            },
          );
        } catch (e) {
          debugPrint('[ChatState] Error processing stream event: $e');
          _errorMessage = e.toString();
          _doneEventReceived = true;
          unawaited(_finishStream(conversationId, streamToken));
        }
      },
      onError: (e) {
        debugPrint('[ChatState] Stream error: $e');
        if (_disposed || streamToken != _streamToken || _doneEventReceived) {
          return;
        }
        if (_currentConversationId != conversationId) return;
        _errorMessage = e.toString();
        _doneEventReceived = true;
        unawaited(_finishStream(conversationId, streamToken));
      },
      onDone: () {
        if (_disposed || streamToken != _streamToken) return;
        if (_currentConversationId != conversationId) return;
        if (!_isStreaming || _doneEventReceived) return;

        _retryDoneCheck(conversationId, 0, streamToken);
      },
    );
  }

  // Keep the stream bubble visible until persistence has been read. Apply the
  // saved reply and end streaming in one notification, so no frame loses text.
  Future<void> _finishStream(
    String conversationId,
    int streamToken, {
    bool summarize = true,
  }) async {
    final loadToken = ++_loadToken;
    final previousAssistantIds = _assistantIdsAtStreamStart;
    Conversation? conversation;
    try {
      conversation = await _readConversation(conversationId);
    } catch (error) {
      debugPrint('[ChatState] Failed to read completed response: $error');
    }
    if (_disposed ||
        streamToken != _streamToken ||
        loadToken != _loadToken ||
        _currentConversationId != conversationId) {
      return;
    }

    final last = conversation?.messages.reversed
        .where((message) => message.role != MessageRole.system)
        .firstOrNull;
    final hasNewReply =
        last != null &&
        last.role == MessageRole.assistant &&
        !previousAssistantIds.contains(last.id);
    if (hasNewReply) {
      _messages = conversation!.messages;
      _dialogueStyle = conversation.dialogueStyle;
      _resetStreamText();
      if (_errorMessage == null && !_generationWasCancelled) {
        _completedResponseRevision++;
        if (summarize) _checkAndTriggerMemorySummarize(conversationId);
      }
      unawaited(refreshConversationList());
    } else {
      // A failed read or an unchanged regeneration target is not proof of a
      // completed turn. Retain received text in the transcript for retry/reload.
      if (!_generationWasCancelled) {
        _errorMessage ??= AppStrings.current.responseInterrupted;
      }
      final partial = currentStreamingContent;
      if (partial.isNotEmpty) {
        _messages =
            _messages
                .where((message) => message.id != _regeneratingMessageId)
                .toList()
              ..add(
                Message(
                  id: 'local-stream-$streamToken',
                  role: MessageRole.assistant,
                  content: partial,
                  thinkingContent: currentThinkingContent.isEmpty
                      ? null
                      : currentThinkingContent,
                  model: _selectedModel,
                  timestamp: DateTime.now().millisecondsSinceEpoch,
                  messageType: MessageType.say,
                ),
              );
      }
    }
    endStreaming();
  }

  void _retryDoneCheck(String conversationId, int attempt, int streamToken) {
    const delays = [300, 700, 1000];

    if (_disposed || streamToken != _streamToken) return;
    if (attempt >= delays.length) {
      if (_doneEventReceived || !_isStreaming) return;
      if (_currentConversationId != conversationId) return;

      debugPrint(
        '[ChatState] Stream closed without Done after 2s grace (conv=$conversationId)',
      );
      _doneEventReceived = true;
      unawaited(_finishStream(conversationId, streamToken));
      return;
    }

    _retryDoneTimer?.cancel();
    _retryDoneTimer = Timer(Duration(milliseconds: delays[attempt]), () {
      if (_disposed || streamToken != _streamToken) return;
      if (_doneEventReceived || !_isStreaming) return;
      if (_currentConversationId != conversationId) return;
      _retryDoneCheck(conversationId, attempt + 1, streamToken);
    });
  }

  // A local opening is an assistant turn. Joining its write before sending
  // ensures even an immediate spoken answer sees the question in history.
  bool get canAskCompanionQuestion {
    if (_disposed || _isStreaming || _preparingSend || _questionWrite != null) {
      return false;
    }
    var answered = false;
    for (final message in _messages.reversed) {
      if (message.role == MessageRole.user) answered = true;
      if (isCompanionOpening(message)) {
        return answered &&
            DateTime.now().millisecondsSinceEpoch - message.timestamp >= 300000;
      }
      if (!answered &&
          message.role == MessageRole.assistant &&
          (message.content.trimRight().endsWith('?') ||
              message.content.trimRight().endsWith('？'))) {
        return false;
      }
    }
    return true;
  }

  void cancelOpeningDraft() {
    _openingDraft = null;
    if (_draftUsesOfflineModel || _toolTicket != null) {
      _toolTicket = null;
      _draftUsesOfflineModel = false;
      _stoppingDraft = OfflineLlmService.instance.stopGeneration().catchError(
        (Object _) {},
      );
    }
  }

  Future<String?> openAsCompanion({
    required String occasion,
    required String language,
    required String fallback,
    required bool Function() stillWelcome,
  }) async {
    if (_openingDraft != null || !canAskCompanionQuestion) return null;
    final draft = _openingDraft = Object();
    final selection = _selectionToken;
    final provider = selectedProvider;
    final lastMessage = _messages.lastOrNull?.id;
    bool current() =>
        identical(_openingDraft, draft) &&
        selection == _selectionToken &&
        identical(selectedProvider, provider) &&
        _messages.lastOrNull?.id == lastMessage &&
        canAskCompanionQuestion &&
        stillWelcome();
    var line = fallback;
    try {
      final local = OfflineLlmService.instance;
      final useLocal = await _useLocalForTurn();
      if (!current()) throw const FormatException('Stale opening');
      if (provider != null &&
          (useLocal ? local.modelReady : provider.isConfigured)) {
        final prompt = await rust_api.companionPrompt(
          conversationId: _currentConversationId,
          persona: currentPersona,
          occasion: occasion,
          language: language,
        );
        if (!current()) throw const FormatException('Stale opening');
        final String draftText;
        if (useLocal) {
          await _stoppingDraft;
          if (!current() || local.generating) {
            throw const FormatException('Opening superseded');
          }
          _draftUsesOfflineModel = true;
          draftText = await local
              .generate(buildOfflinePrompt(prompt).messages, maxTokens: 128)
              .timeout(
                const Duration(seconds: 10),
                onTimeout: () async {
                  if (identical(_openingDraft, draft)) {
                    await local.stopGeneration();
                  }
                  return '';
                },
              );
        } else {
          draftText = await rust_api.draftCompanionLine(
            messages: prompt,
            providerId: provider.id,
          );
        }
        final candidate = draftText.trim();
        if (candidate.isNotEmpty &&
            candidate.length <= 280 &&
            !candidate.contains('<think>') &&
            !_messages.reversed
                .take(12)
                .any((m) => m.content.trim() == candidate)) {
          line = candidate;
        }
      }
    } catch (error) {
      debugPrint('Companion draft unavailable (${error.runtimeType})');
    } finally {
      if (identical(_openingDraft, draft)) _draftUsesOfflineModel = false;
    }
    if (!current()) {
      if (identical(_openingDraft, draft)) _openingDraft = null;
      return null;
    }
    _openingDraft = null;
    return await askCompanionQuestion(line) ? line : null;
  }

  Future<bool> askCompanionQuestion(String text) async {
    if (!canAskCompanionQuestion || text.trim().isEmpty) return false;
    final write = _questionWrite = _saveQuestion(text, _selectionToken);
    try {
      return await write;
    } finally {
      if (identical(write, _questionWrite)) _questionWrite = null;
    }
  }

  String? get lastCompanionQuestion =>
      _messages.reversed.where(isCompanionOpening).firstOrNull?.content;

  Future<String?> _ensureConversation(int token) async {
    if (_currentConversationId != null) return _currentConversationId;
    final conversation = await rust_api.createConversation();
    if (_disposed || token != _selectionToken) return null;
    _currentCharacter = null;
    _messages = [];
    return _currentConversationId = conversation.id;
  }

  Future<bool> _saveQuestion(String text, int token) async {
    try {
      final id = await _ensureConversation(token);
      if (id == null || _disposed || token != _selectionToken) return false;
      final saved = await _saveAssistant(
        conversationId: id,
        content: text,
        model: _companionModel,
      );
      if (!saved || _disposed || token != _selectionToken) return false;
      final loaded = await loadConversation(id, preserveError: true);
      if (loaded) unawaited(refreshConversationList());
      return loaded;
    } catch (error) {
      debugPrint('Failed to save companion question: $error');
      return false;
    }
  }

  Future<void> sendMessage(String content, {bool spoken = false}) async {
    if (content.trim().isEmpty || _isStreaming || _preparingSend || _disposed) {
      return;
    }
    // Reserve the turn before the first await: two taps or an STT callback
    // during provider initialization must never submit the same turn twice.
    _preparingSend = true;
    final selectionToken = _selectionToken;
    _cancelExistingSubscription();
    _regeneratingMessageId = null;
    _errorMessage = null;
    _lastFailedContent = null;
    var local = false;
    final agent = CompanionAgentPlan.fromUser(content);
    try {
      cancelOpeningDraft();
      await _stoppingDraft;
      await _questionWrite;
      if (_disposed || selectionToken != _selectionToken) return;
      local = agent != null || await _useLocalForTurn();
      if (_disposed || selectionToken != _selectionToken) return;
      if (local
          ? agent == null && !await _localModelReady()
          : !await _ensureSelectedProviderReady()) {
        return;
      }
      local = local || selectedProvider?.isLocal == true;
      if (_disposed || selectionToken != _selectionToken) return;
      final id = await _ensureConversation(selectionToken);
      if (id == null || _disposed || selectionToken != _selectionToken) return;
      if (!_conversationCharacterMap.containsKey(id)) {
        _conversationCharacterMap[id] = _currentCharacter?.id ?? 'default';
        await _saveConversationCharacterMap();
        if (_disposed || selectionToken != _selectionToken) return;
      }
      if (!_messages.any((m) => m.role == MessageRole.system)) {
        final saved = await rust_api.addSystemMessage(
          conversationId: id,
          content:
              _currentCharacter?.buildSystemPrompt() ?? defaultCompanionPrompt,
        );
        if (_disposed || selectionToken != _selectionToken) return;
        if (!saved || !await loadConversation(id, preserveError: true)) {
          throw StateError('Unable to prepare the conversation persona');
        }
        if (_disposed || selectionToken != _selectionToken) return;
      }
    } catch (error) {
      if (!_disposed && selectionToken == _selectionToken) {
        setError(
          AppStrings.current.prepareChatFailed('$error'),
          failedContent: content,
        );
      }
      return;
    } finally {
      _preparingSend = false;
    }

    final conversationId = _currentConversationId;
    if (conversationId == null || _disposed) return;

    unawaited(
      ContactSchedule.observe(
        _currentCharacter?.id ?? 'default',
        conversationId,
        content,
        persona:
            '${_currentCharacter?.setting ?? ''} ${_currentCharacter?.description ?? ''}',
      ),
    );
    startStreaming(local: local, agent: agent);
    final streamToken = _streamToken;
    final model = responseModel;

    _messages = List.from(_messages)
      ..add(
        Message(
          id: '',
          role: MessageRole.user,
          content: content,
          model: model,
          timestamp: DateTime.now().millisecondsSinceEpoch,
          messageType: MessageType.say,
        ),
      );
    notifyListeners();

    try {
      if (usesAndroidOfflineProvider) {
        final saved = await rust_api.addUserMessage(
          conversationId: conversationId,
          content: content,
          model: model,
        );
        if (streamToken != _streamToken || _disposed) return;
        if (!saved) {
          throw StateError(AppStrings.current.saveUserMessageFailed);
        }
        await _generateOfflineAssistant(
          conversationId,
          agent: agent,
          spoken: spoken,
        );
        return;
      }

      final stream = rust_api.sendMessage(
        runtimeContext: _turnContext(spoken: spoken),
        persona: currentPersona,
        spoken: spoken,
        conversationId: conversationId,
        content: content,
        providerId: _selectedProviderId,
        model: _selectedModel,
        enableThinking: _enableThinking,
      );

      _listenToChatStream(stream, conversationId);
    } catch (e) {
      debugPrint('[ChatState] Failed to create stream: $e');
      if (streamToken != _streamToken || _disposed) return;
      endStreaming();
      final applied = await loadConversation(conversationId);
      if (!applied || streamToken != _streamToken || _disposed) return;
      _errorMessage = e.toString();
      notifyListeners();
    }
  }

  Future<bool> _localModelReady() async {
    final selection = _selectionToken;
    final local = OfflineLlmService.instance;
    await local.initialize();
    if (_disposed || selection != _selectionToken) return false;
    if (local.modelReady) return true;
    setError(AppStrings.current.qwenModelMissingHint);
    return false;
  }

  Future<bool> _ensureSelectedProviderReady() async {
    final provider = selectedProvider;
    if (provider != null && !provider.isLocal && provider.isConfigured) {
      return true;
    }

    await OfflineLlmService.instance.initialize();
    if (OfflineLlmService.instance.modelReady) {
      ProviderProfile? offline;
      for (final candidate in _providers) {
        if (candidate.isLocal) {
          offline = candidate;
          break;
        }
      }
      if (offline != null) {
        _selectedProviderId = offline.id;
        _selectedModel = offline.chatModel;
        _enableThinking = false;
        await _persistSelectedProvider(offline);
        notifyListeners();
        return true;
      }
    }

    final strings = AppStrings.current;
    _errorMessage = provider?.isLocal == true
        ? strings.qwenModelMissingHint
        : strings.apiKeyMissingHint(
            provider?.name ?? strings.currentOnlinePlatform,
          );
    notifyListeners();
    return false;
  }

  Future<List<String>> recallMemories(String query) async {
    final id = _currentConversationId;
    if (id == null || query.trim().isEmpty) return const [];
    final results = await rust_api.searchMemories(
      conversationId: id,
      query: query,
      topK: BigInt.from(3),
    );
    return results.map((item) => item.summary).toList(growable: false);
  }

  void _cancelAgent() {
    final cancellation = _agentCancellation;
    if (cancellation == null) return;
    _agentCancellation = null;
    cancellation.add(null);
    unawaited(cancellation.close());
  }

  Future<void> _generateOfflineAssistant(
    String conversationId, {
    String? avoidRepeat,
    CompanionAgentPlan? agent,
    bool spoken = false,
  }) async {
    final streamToken = _streamToken;
    final model = agent?.model ?? ProviderProfile.androidOffline.chatModel;
    bool isCurrent() =>
        !_disposed &&
        streamToken == _streamToken &&
        _currentConversationId == conversationId;
    try {
      final local = OfflineLlmService.instance;
      bool active() => isCurrent() && !_generationWasCancelled;
      if (!active()) return;
      final preferLocalModel =
          agent != null && local.modelReady && await _useLocalForTurn();
      if (!active()) return;
      AgentResult? toolResult;
      if (agent != null) {
        final cancellation = _agentCancellation =
            StreamController<void>.broadcast(sync: true);
        try {
          toolResult = await agent.execute(
            disconnected: () => local.deviceDisconnected,
            infer: preferLocalModel && !local.generating
                ? (instruction, user) => local.generate([
                    OfflineChatMessage(role: 'system', content: instruction),
                    OfflineChatMessage(role: 'user', content: user),
                  ], maxTokens: 64)
                : null,
            isCurrent: active,
            cancellation: cancellation.stream,
            onProgress: (progress) => _agentProgress.value = progress,
          );
        } finally {
          if (identical(_agentCancellation, cancellation)) {
            _agentCancellation = null;
            unawaited(cancellation.close());
          }
        }
        if (!active() || toolResult == null) return;
        _agentProgress.value = null;
      }
      var response = toolResult?.reply;
      final evidence = toolResult?.evidence;
      if (agent == null ||
          (evidence != null &&
              evidence.message == null &&
              preferLocalModel &&
              local.modelReady)) {
        final memories = agent == null
            ? await recallMemories(
                _messages.reversed
                        .where((m) => m.role == MessageRole.user)
                        .firstOrNull
                        ?.content ??
                    '',
              )
            : const <String>[];
        if (!active()) return;
        final prompt = buildOfflinePrompt(
          _messages,
          persona: currentPersona,
          runtimeContext:
              '${evidence == null ? '' : lookupResultPrompt}${_turnContext(spoken: spoken)}',
          lookupData: evidence?.data,
          avoidRepeat: avoidRepeat,
          memories: memories,
        );
        try {
          final answer = await local.generate(
            prompt.messages,
            maxTokens: prompt.maxOutputTokens,
            onText: (text) {
              if (active()) _applyOfflineStreamingText(text);
            },
          );
          response = evidence?.withSources(answer) ?? answer;
        } on Exception {
          if (response == null || !active()) rethrow;
        }
      }
      if (!active() || response == null) return;
      final saved = await _saveAssistant(
        conversationId: conversationId,
        content: response,
        model: model,
      );
      if (!saved) {
        throw StateError(AppStrings.current.saveOfflineReplyFailed);
      }

      if (active()) {
        _applyOfflineStreamingText(response);
        if (!_generationWasCancelled) {
          _emitResponseEvent(const ChatStreamEvent.done());
        }
        await _finishStream(conversationId, streamToken, summarize: false);
      }
    } catch (error) {
      if (error is OfflineGenerationCancelled) {
        if (isCurrent()) {
          final partial = currentStreamingContent.trim();
          _generationWasCancelled = true;
          _emitResponseEvent(const ChatStreamEvent.generationCancelled());
          endStreaming();
          if (partial.isNotEmpty) {
            await rust_api.addAssistantMessageWithModel(
              conversationId: conversationId,
              content: partial,
              model: model,
            );
          }
          if (isCurrent()) {
            await loadConversation(conversationId, preserveError: true);
          }
        }
        return;
      }
      debugPrint('[ChatState] Offline generation failed: $error');
      if (isCurrent()) {
        endStreaming();
        final applied = await loadConversation(
          conversationId,
          preserveError: true,
        );
        if (!applied || !isCurrent()) return;
        // OfflineLlmFailure already carries a complete sentence; wrapping it again
        // produced "generation failed: generation failed: ...".
        _errorMessage = error is OfflineLlmFailure
            ? '$error'
            : AppStrings.current.offlineGenerateFailed('$error');
        _emitResponseEvent(ChatStreamEvent.error(_errorMessage!));
        notifyListeners();
      }
    }
  }

  void _checkAndTriggerMemorySummarize(String conversationId) async {
    if (_messages.any((message) => message.model == PhotoDay.model)) return;
    try {
      final shouldSummarize = await rust_api.shouldSummarizeMemory(
        conversationId: conversationId,
      );
      if (shouldSummarize) {
        debugPrint('Triggering memory summarization for $conversationId');
        final stream = rust_api.triggerMemorySummarize(
          conversationId: conversationId,
        );
        stream.listen(
          (_) {},
          onDone: () {
            debugPrint('Memory summarization completed');
          },
          onError: (e) {
            debugPrint('Memory summarization error: $e');
          },
        );
      }
    } catch (e) {
      debugPrint('Failed to check memory summarization: $e');
    }
  }

  void setError(String message, {String? failedContent}) {
    _errorMessage = message;
    _isStreaming = false;
    _streamAgentModel = null;
    _resetStreamText();
    _regeneratingMessageId = null;
    _agentProgress.value = null;
    _streamFlushTimer?.cancel();
    _streamFlushTimer = null;
    if (failedContent != null) {
      _lastFailedContent = failedContent;
    }
    notifyListeners();
  }

  void clearError() {
    _errorMessage = null;
    _lastFailedContent = null;
    notifyListeners();
  }

  Future<void> retryLastMessage() async {
    if (_currentConversationId == null ||
        _isStreaming ||
        _preparingSend ||
        _disposed) {
      return;
    }
    final conversationId = _currentConversationId!;
    final selection = _selectionToken;
    _preparingSend = true;
    late final bool local;
    CompanionAgentPlan? agent;
    try {
      final request = _messages
          .where((message) => message.role == MessageRole.user)
          .lastOrNull;
      agent = CompanionAgentPlan.fromUser(request?.content ?? '');
      local = agent != null || await _useLocalForTurn();
      if (_disposed || selection != _selectionToken) return;
      if (local && agent == null && !await _localModelReady()) {
        return;
      }
      if (_disposed || selection != _selectionToken) return;
    } finally {
      _preparingSend = false;
    }

    _cancelExistingSubscription();

    _errorMessage = null;
    _lastFailedContent = null;
    startStreaming(local: local, agent: agent);

    try {
      if (usesAndroidOfflineProvider) {
        await _generateOfflineAssistant(conversationId, agent: agent);
        return;
      }

      final stream = rust_api.regenerateResponse(
        runtimeContext: runtimeContext,
        persona: currentPersona,
        conversationId: conversationId,
        providerId: _selectedProviderId,
        model: _selectedModel,
        enableThinking: _enableThinking,
      );

      _listenToChatStream(stream, conversationId);
    } catch (e) {
      setError(e.toString());
    }
  }

  Future<void> stopGeneration() async {
    cancelOpeningDraft();
    _selectionToken++;
    if (!_isStreaming) return;
    final streamToken = _streamToken;
    final conversationId = _currentConversationId;
    if (conversationId == null) return;

    _generationWasCancelled = true;
    _cancelAgent();
    try {
      if (usesAndroidOfflineProvider) {
        await OfflineLlmService.instance.stopGeneration();
      } else {
        await rust_api.cancelGeneration(conversationId: conversationId);
      }
    } catch (error) {
      debugPrint('[ChatState] Failed to stop generation: $error');
      if (!_disposed && streamToken == _streamToken) {
        _errorMessage = AppStrings.current.stopGenerationFailed('$error');
      }
    } finally {
      if (!_disposed &&
          streamToken == _streamToken &&
          _currentConversationId == conversationId &&
          _isStreaming) {
        endStreaming();
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    if (_observingLifecycle) {
      WidgetsBinding.instance.removeObserver(this);
      _observingLifecycle = false;
    }
    _abortActiveGeneration();
    _cancelExistingSubscription();
    _streamFlushTimer?.cancel();
    _retryDoneTimer?.cancel();
    unawaited(_responseEvents.close());
    _streamUpdates.dispose();
    _agentProgress.dispose();
    super.dispose();
  }

  @visibleForTesting
  void listenToChatStreamForTest(
    Stream<ChatStreamEvent> stream,
    String conversationId,
  ) {
    _currentConversationId = conversationId;
    _listenToChatStream(stream, conversationId);
  }

  @visibleForTesting
  void setCurrentConversationIdForTest(String? id) {
    _currentConversationId = id;
  }
}
