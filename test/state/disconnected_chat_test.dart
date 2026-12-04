import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:talk2u/src/models/provider_profile.dart';
import 'package:talk2u/src/rust/api/data_models.dart';
import 'package:talk2u/src/rust/frb_generated.dart';
import 'package:talk2u/src/services/companion_agent.dart';
import 'package:talk2u/src/services/offline_llm_service.dart';
import 'package:talk2u/src/services/photo_day.dart';
import 'package:talk2u/src/state/chat_state.dart';

class _Memory extends Fake implements RustLibApi {
  final queries = <(String, String)>[];
  final history = <Message>[];
  final remoteRetries = <String>[];
  final remoteDrafts = <String>[];
  Completer<void>? pendingLookup;
  final lookupStarted = Completer<void>();

  void append(MessageRole role, String text, [String model = '']) =>
      history.add(
        Message(
          id: 'm${history.length}',
          role: role,
          content: text,
          model: model,
          timestamp: 1,
          messageType: MessageType.say,
        ),
      );

  @override
  Future<List<Message>> crateApiChatApiCompanionPrompt({
    String? conversationId,
    required String persona,
    required String occasion,
    required String language,
  }) async => List.of(history);

  @override
  Future<String> crateApiChatApiDraftCompanionLine({
    required List<Message> messages,
    required String providerId,
  }) async {
    remoteDrafts.add(providerId);
    return 'Online draft';
  }

  @override
  Future<AppSettings> crateApiChatApiGetSettings() async => const AppSettings(
    defaultModel: 'glm-4.7',
    chatModel: 'glm-4.7',
    selectedProvider: 'zhipu',
    providersJson:
        '[{"id":"zhipu","api_url":"https://test.invalid","chat_model":"glm-4.7"}]',
    thinkingModel: '',
    enableThinkingByDefault: false,
    apiKey: 'test',
  );

  @override
  Future<bool> crateApiChatApiAddUserMessage({
    required String conversationId,
    required String content,
    required String model,
  }) async {
    append(MessageRole.user, content, model);
    return true;
  }

  @override
  Future<List<String>> crateApiChatApiRollbackToMessage({
    required String conversationId,
    required String messageId,
  }) async {
    final i = history.indexWhere((m) => m.id == messageId);
    final removed = history.skip(i).map((m) => m.id).toList();
    history.removeRange(i, history.length);
    return removed;
  }

  @override
  Stream<ChatStreamEvent> crateApiChatApiRegenerateResponse({
    required String conversationId,
    required String providerId,
    String? runtimeContext,
    String? persona,
    required String model,
    required bool enableThinking,
  }) {
    remoteRetries.add(providerId);
    return Stream.fromIterable(const [
      ChatStreamEvent.generationCancelled(),
      ChatStreamEvent.done(),
    ]);
  }

  @override
  Future<List<MemorySearchResult>> crateApiChatApiSearchMemories({
    required String conversationId,
    required String query,
    required BigInt topK,
  }) async {
    queries.add((conversationId, query));
    if (pendingLookup != null) {
      lookupStarted.complete();
      await pendingLookup!.future;
    }
    return [
      const MemorySearchResult(
        summary: '排练时喜欢蓝调',
        coreFacts: [],
        relevanceScore: 1,
      ),
    ];
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'disconnect, cancel and reconnect keep the role, saved model and selected provider for each turn',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      final backend = _Memory();
      RustLib.initMock(api: backend);
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const channel = MethodChannel('talk2u/llm_runtime');
      const paths = MethodChannel('plugins.flutter.io/path_provider');
      final docs = await Directory.systemTemp.createTemp('talk2u-offline-');
      messenger.setMockMethodCallHandler(paths, (_) async => docs.path);
      var connected = false;
      final messages = <Map>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'hasActiveNetwork') return connected;
        if (call.method == 'generate') {
          messages.addAll((call.arguments['messages'] as List).cast<Map>());
          return '那就从蓝调开始吧。';
        }
        return {'modelReady': true, 'activeBackend': 'geniex-qairt-npu'};
      });
      final saved = <(String, String)>[];
      backend.append(MessageRole.system, '你是排练伙伴阿梨，喜欢夜跑。');
      backend.append(MessageRole.user, '还记得排练的曲风吗？');
      final state = ChatState(
        readConversation: (id) async => Conversation(
          id: id,
          title: '排练',
          messages: List.of(backend.history),
          model: '',
          createdAt: 1,
          updatedAt: 1,
          dialogueStyle: DialogueStyle.mixed,
          turnCount: 1,
          memorySummaries: [],
        ),
        listConversations: () async => [],
        saveAssistant:
            ({
              required conversationId,
              required content,
              required model,
            }) async {
              saved.add((conversationId, model));
              backend.append(MessageRole.assistant, content, model);
              return true;
            },
      );
      try {
        await state.reloadProviderSettings();
        final provider = state.selectedProviderId;
        expect(provider, 'zhipu');
        expect(state.selectedProvider?.isConfigured, isTrue);
        expect(await state.loadConversation('rehearsal'), isTrue);
        await state.retryLastMessage();
        expect(backend.queries, [('rehearsal', '还记得排练的曲风吗？')]);
        expect(
          messages.map((m) => m['content']).join('\n'),
          contains('排练时喜欢蓝调'),
        );
        expect(
          messages.where((m) => m['role'] == 'system').map((m) => m['content']),
          contains(state.currentPersona),
        );
        expect(messages.last, {'role': 'user', 'content': '还记得排练的曲风吗？'});
        expect(saved, [
          ('rehearsal', ProviderProfile.androidOffline.chatModel),
        ]);
        expect(state.selectedProviderId, provider);
        expect(state.errorMessage, isNull);

        final local = OfflineLlmService.instance;
        local.modelReady = false;
        final count = backend.history.length;
        await state.regenerateResponse(backend.history.last.id);
        expect(backend.history, hasLength(count));
        expect(state.errorMessage, isNotEmpty);
        local.modelReady = true;
        await state.regenerateResponse(backend.history.last.id);
        expect(backend.history, hasLength(count));
        expect(saved, hasLength(2));
        await state.sendMessage('再排练一次');
        expect(
          backend.history[backend.history.length - 2].model,
          ProviderProfile.androidOffline.chatModel,
        );
        expect(saved, hasLength(3));

        const apps = MethodChannel('talk2u/app_lookup');
        final appQueries = <String>[];
        final readingApps = Completer<void>();
        final pendingApps = Completer<void>();
        messenger.setMockMethodCallHandler(apps, (call) async {
          final query = call.arguments['query'] as String;
          appQueries.add(query);
          if (query == 'Pending' && !readingApps.isCompleted) {
            readingApps.complete();
            await pendingApps.future;
          }
          return {
            'matched': 1,
            'apps': [
              {'name': query.isEmpty ? 'Talk2U' : query, 'version': '1.0.6'},
            ],
          };
        });
        addTearDown(() => messenger.setMockMethodCallHandler(apps, null));
        await state.sendMessage('手机上有没有Talk2U');
        expect(messages.last['content'], contains('<lookup_data>'));
        expect(messages.last['content'], contains('1.0.6'));
        await state.regenerateResponse(backend.history.last.id);
        final generating = state.sendMessage('手机上有没有Pending');
        await readingApps.future.timeout(const Duration(seconds: 3));
        await state.stopGeneration();
        expect(saved, hasLength(5));
        expect(state.isStreaming, isFalse);
        await state.retryLastMessage();
        pendingApps.complete();
        await generating;
        expect(appQueries, ['Talk2U', 'Talk2U', 'Pending', 'Pending']);
        expect(saved, hasLength(6));
        expect(state.agentProgress.value, isNull);
        final priorGenerations = messages.length;
        await state.sendMessage('帮我卸载游戏');
        expect(messages, hasLength(priorGenerations));
        expect(backend.history.last.content, contains('with your approval'));
        await state.sendMessage('搜索 Cubism');
        expect(backend.history.last.content, contains('offline'));
        expect(messages, hasLength(priorGenerations));
        expect(state.isStreaming, isFalse);

        backend.pendingLookup = Completer<void>();
        final pending = state.sendMessage('临时打断');
        await backend.lookupStarted.future.timeout(const Duration(seconds: 3));
        expect(state.responseModel, ProviderProfile.androidOffline.chatModel);
        await state.stopGeneration();
        backend.pendingLookup!.complete();
        await pending;
        expect(saved, hasLength(8));
        expect(state.isStreaming, isFalse);

        connected = true;
        await state.retryLastMessage();
        expect(backend.remoteRetries, [provider]);
        expect(state.selectedProviderId, provider);
        expect(saved, hasLength(8));

        await Future<void>.delayed(Duration.zero);
        backend.pendingLookup = null;
        const album = MethodChannel('talk2u/photo_day');
        var reads = 0;
        messenger.setMockMethodCallHandler(album, (call) async {
          expect(call.arguments['daysAgo'], 1);
          reads++;
          return {
            'date': '2026-11-24',
            'total': 1,
            'analyzed': 1,
            'partial': true,
            'labels': {'Cat': 1},
          };
        });
        addTearDown(() => messenger.setMockMethodCallHandler(album, null));
        local.modelReady = false;
        expect(state.isStreaming, isFalse);
        await state.sendMessage('我昨天都拍了什么照片？');
        expect(state.errorMessage, isNull);
        expect(backend.history.last.model, PhotoDay.model);
        expect(backend.history.last.content, contains('Cat (1)'));
        expect(backend.history.last.content, contains('selected photos only'));
        await state.regenerateResponse(backend.history.last.id);
        expect(reads, 2);
        expect(await state.loadConversation('rehearsal'), isTrue);
        await state.retryLastMessage();
        expect(reads, 3);
        local.modelReady = true;
        await state.sendMessage('Tell me more about the photo.');
        expect(
          messages.any((m) => '${m['content']}'.contains('Cat (1)')),
          isTrue,
        );
        expect(backend.remoteRetries, [provider]);
        expect(state.selectedProviderId, provider);
        final priorDraft = messages.length;
        final opening = await state.openAsCompanion(
          occasion: 'follow up',
          language: 'en',
          fallback: 'Any more photos?',
          stillWelcome: () => true,
        );
        expect(opening, isNotNull);
        expect(
          messages
              .skip(priorDraft)
              .any((m) => '${m['content']}'.contains('Cat (1)')),
          isTrue,
        );
        expect(backend.remoteDrafts, isEmpty);

        // A configured online provider and an absent local model should not
        // block the on-device tools or the transcript produced by a batch.
        local.modelReady = false;
        backend.history.removeWhere(
          (message) => message.model == PhotoDay.model,
        );
        await state.loadConversation('rehearsal');
        final steps = <AgentProgress>[];
        state.agentProgress.addListener(() {
          final progress = state.agentProgress.value;
          if (progress != null) steps.add(progress);
        });
        final priorOnlineBatch = messages.length;
        await state.sendMessage('手机上有没有Talk2U；我昨天都拍了什么照片？');
        expect(steps, [
          (action: AgentAction.apps, step: 1, total: 2),
          (action: AgentAction.photos, step: 2, total: 2),
        ]);
        expect(state.agentProgress.value, isNull);
        expect(backend.history.last.model, PhotoDay.model);
        expect(backend.history.last.content, contains('Talk2U (1.0.6)'));
        expect(backend.history.last.content, contains('Cat (1)'));
        expect(messages, hasLength(priorOnlineBatch));
        expect(state.selectedProviderId, provider);

        connected = false;
        local.modelReady = true;
        await state.sendMessage('列出手机上安装了哪些应用');
        expect(appQueries.last, isEmpty);
        expect(backend.history.last.content, contains('Talk2U (1.0.6)'));
        expect(messages, hasLength(priorOnlineBatch));
      } finally {
        state.dispose();
        messenger.setMockMethodCallHandler(channel, null);
        messenger.setMockMethodCallHandler(paths, null);
        await docs.delete(recursive: true);
        debugDefaultTargetPlatformOverride = null;
        RustLib.dispose();
      }
    },
  );
}
