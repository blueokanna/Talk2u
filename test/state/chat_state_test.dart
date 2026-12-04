import 'dart:async';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:talk2u/src/rust/api/data_models.dart';
import 'package:talk2u/src/state/chat_state.dart';
import 'package:talk2u/src/prompts/offline_prompt.dart';
import 'package:talk2u/src/prompts/persona_prompts.dart';

void main() {
  late ChatState state;

  setUp(() {
    state = ChatState();
  });

  tearDown(() {
    state.dispose();
  });

  Message reply(String id, String content) => Message(
    id: id,
    role: MessageRole.assistant,
    content: content,
    model: 'test',
    timestamp: 0,
    messageType: MessageType.say,
  );

  Conversation conversation(String id, [List<Message> messages = const []]) =>
      Conversation(
        id: id,
        title: id,
        messages: messages,
        model: 'test',
        createdAt: 0,
        updatedAt: 0,
        dialogueStyle: DialogueStyle.mixed,
        turnCount: 0,
        memorySummaries: const [],
      );

  group('asynchronous turn ownership', () {
    test(
      'default rename preserves historic speech and saved character identities',
      () async {
        expect(state.currentPersona, defaultCompanionPrompt);
        for (final system in [
          '你是 Talk2U 的毛毛，一个喜欢收集有趣歌词的伙伴。',
          '你是"DeepSeek"，一个AI角色。',
          '你是"毛毛"，一个AI角色。',
        ]) {
          final history = [
            Message(
              id: 's',
              role: MessageRole.system,
              content: system,
              model: 'system',
              timestamp: 0,
              messageType: MessageType.say,
            ),
            reply('r', '我小时候的小名叫毛毛。'),
          ];
          state.dispose();
          state = ChatState(
            readConversation: (id) async => conversation(id, history),
          );
          expect(await state.loadConversation('saved'), isTrue);
          final context = state.runtimeContext;
          final turns = buildOfflinePrompt(
            state.messages,
            persona: state.currentPersona,
            runtimeContext: context,
          ).messages;
          final isLegacyDefault = system.startsWith('你是 Talk2U');
          expect(context, isNot(contains(defaultCompanionName)));
          expect(
            turns.first.content,
            isLegacyDefault ? defaultCompanionPrompt : system,
          );
          expect(turns.last.content, '我小时候的小名叫毛毛。');
          expect(state.messages.first.content, system);
        }
      },
    );

    test(
      'a live persona replaces the saved card while preserving the dialogue',
      () {
        Message system(String text) => Message(
          id: '',
          role: MessageRole.system,
          content: text,
          model: '',
          timestamp: 0,
          messageType: MessageType.say,
        );
        final savedCard = system('You are Mira. Call the user Sam.');
        final prompt = buildOfflinePrompt(
          [
            savedCard,
            system('Setting-specific instruction'),
            reply('answer', 'Hi, Sam.'),
          ],
          persona: 'You are Mira. Call the user Jo.',
          runtimeContext: companionSpokenStyle,
        );
        expect(prompt.messages.map((m) => m.content), [
          'You are Mira. Call the user Jo.',
          'Setting-specific instruction',
          companionSpokenStyle,
          'Hi, Sam.',
        ]);
        expect(savedCard.content, 'You are Mira. Call the user Sam.');
      },
    );
    test(
      'an earlier empty history cannot replace a newer saved chat',
      () async {
        final reads = <Completer<List<ConversationSummary>>>[];
        state.dispose();
        state = ChatState(
          listConversations: () {
            final read = Completer<List<ConversationSummary>>();
            reads.add(read);
            return read.future;
          },
        );
        final earlier = state.refreshConversationList();
        final later = state.refreshConversationList();
        const saved = ConversationSummary(
          id: 'one',
          title: 'Saved',
          lastMessagePreview: 'Hello',
          model: 'test',
          updatedAt: 1,
        );
        reads.last.complete([saved]);
        await later;
        reads.first.complete([]);
        await earlier;
        expect(state.conversations, [saved]);
      },
    );
    test(
      'an opening survives reload, can be answered, and never crosses chats',
      () async {
        final write = Completer<bool>();
        final history = <Message>[];
        state.dispose();
        state = ChatState(
          readConversation: (id) async =>
              conversation(id, id == 'mao' ? history : []),
          saveAssistant:
              ({
                required conversationId,
                required content,
                required model,
              }) async {
                history.add(
                  Message(
                    id: 'q',
                    role: MessageRole.assistant,
                    content: content,
                    model: model,
                    timestamp: 0,
                    messageType: MessageType.say,
                  ),
                );
                return write.future;
              },
        );
        await state.loadConversation('mao');
        const question = 'Which part of That Girl do you like?';
        final asking = state.askCompanionQuestion(question);
        expect(await state.askCompanionQuestion('Another question?'), isFalse);
        await state.loadConversation('other');
        write.complete(true);
        expect(await asking, isFalse);
        expect(state.messages, isEmpty);
        await state.loadConversation('mao');
        expect(state.canAskCompanionQuestion, isFalse);
        history.add(
          const Message(
            id: 'a',
            role: MessageRole.user,
            content: 'The chorus!',
            model: 'test',
            timestamp: 1,
            messageType: MessageType.say,
          ),
        );
        await state.loadConversation('mao');
        expect(state.canAskCompanionQuestion, isTrue);
        expect(
          buildOfflinePrompt(state.messages).messages.map((m) => m.content),
          [question, 'The chorus!'],
        );
      },
    );

    test(
      'a long character card leaves room for the question and answer on device',
      () {
        final card = Message(
          id: 's',
          role: MessageRole.system,
          content: '毛毛${'🎵' * 50000}',
          model: 'system',
          timestamp: 0,
          messageType: MessageType.say,
        );
        final answer = const Message(
          id: 'a',
          role: MessageRole.user,
          content: '鼓声。',
          model: 'test',
          timestamp: 1,
          messageType: MessageType.say,
        );
        final prompt = buildOfflinePrompt([
          card,
          reply('q', '哪一段？'),
          answer,
        ], avoidRepeat: '旧回答');
        expect(prompt.messages.map((m) => m.role), [
          'system',
          'assistant',
          'user',
          'system',
        ]);
        expect(prompt.messages.first.content, startsWith('毛毛'));
        expect(prompt.messages.first.content, endsWith('🎵'));
        expect(
          prompt.messages.first.content.length,
          lessThan(card.content.length),
        );
        expect(prompt.messages[1].content, '哪一段？');
        expect(prompt.messages[2].content, '鼓声。');
        expect(prompt.messages.last.content, contains('旧回答'));
      },
    );

    test('late load cannot replace a newer conversation', () async {
      final oldRead = Completer<Conversation?>();
      state.dispose();
      state = ChatState(
        readConversation: (id) async =>
            id == 'old' ? oldRead.future : conversation(id),
      );
      final pending = state.loadConversation('old');
      expect(await state.loadConversation('new'), isTrue);
      oldRead.complete(conversation('old'));
      expect(await pending, isFalse);
      expect(state.currentConversationId, 'new');
    });

    test('late completed-turn read cannot clear the next stream', () async {
      final completedRead = Completer<Conversation?>();
      state.dispose();
      state = ChatState(readConversation: (_) => completedRead.future);
      final events = StreamController<ChatStreamEvent>();
      state.startStreaming();
      state.listenToChatStreamForTest(events.stream, 'same');
      events.add(const ChatStreamEvent.done());
      await Future<void>.delayed(Duration.zero);
      state.startStreaming();
      state.appendStreamingContent('next turn');
      completedRead.complete(conversation('same'));
      await Future<void>.delayed(Duration.zero);
      expect(state.isStreaming, isTrue);
      expect(state.currentStreamingContent, 'next turn');
      expect(state.completedResponseRevision, 0);
      await events.close();
    });

    test(
      'events after Done are ignored even while the saved turn loads',
      () async {
        final read = Completer<Conversation?>();
        state.dispose();
        state = ChatState(readConversation: (_) => read.future);
        final events = StreamController<ChatStreamEvent>();
        state.startStreaming();
        state.listenToChatStreamForTest(events.stream, 'same');
        events.add(const ChatStreamEvent.contentDelta('final'));
        events.add(const ChatStreamEvent.done());
        events.add(const ChatStreamEvent.contentDelta('late'));
        events.add(const ChatStreamEvent.error('late failure'));
        await Future<void>.delayed(Duration.zero);
        expect(state.currentStreamingContent, 'final');
        expect(state.errorMessage, isNull);
        read.complete(null);
        await events.close();
      },
    );

    test('disposed state rejects an in-flight conversation read', () async {
      final read = Completer<Conversation?>();
      final disposable = ChatState(readConversation: (_) => read.future);
      final pending = disposable.loadConversation('old');
      disposable.dispose();
      read.complete(conversation('old'));
      expect(await pending, isFalse);
    });
  });

  test(
    'responseEvents exposes the exact deltas the call TTS consumes',
    () async {
      state.startStreaming();
      final received = <ChatStreamEvent>[];
      final subscription = state.responseEvents.listen(received.add);
      final events = StreamController<ChatStreamEvent>();
      state.listenToChatStreamForTest(events.stream, 'same');
      events.add(const ChatStreamEvent.contentDelta('第一句。'));
      events.add(const ChatStreamEvent.contentDelta('第二句'));
      events.add(const ChatStreamEvent.retryReset());
      events.add(const ChatStreamEvent.contentDelta('重来。'));
      events.add(const ChatStreamEvent.done());
      await Future<void>.delayed(Duration.zero);
      await subscription.cancel();
      await events.close();
      expect(received.length, 5);
      expect(
        received.whereType<ChatStreamEvent_ContentDelta>().map((e) => e.field0),
        ['第一句。', '第二句', '重来。'],
      );
      expect(received[2], isA<ChatStreamEvent_RetryReset>());
      expect(received.last, isA<ChatStreamEvent_Done>());
    },
  );

  group('terminal stream recovery', () {
    test('Done retains visible text until the saved reply arrives', () async {
      final read = Completer<Conversation?>();
      state.dispose();
      state = ChatState(readConversation: (_) => read.future);
      final events = StreamController<ChatStreamEvent>();
      state.startStreaming();
      state.listenToChatStreamForTest(events.stream, 'same');
      final visible = <String>[];
      state.addListener(() {
        visible.add(
          state.isStreaming
              ? state.currentStreamingContent
              : state.displayMessages.map((message) => message.content).join(),
        );
      });
      events.add(const ChatStreamEvent.contentDelta('final'));
      events.add(const ChatStreamEvent.done());
      await Future<void>.delayed(Duration.zero);
      expect(state.isStreaming, isTrue);
      expect(state.currentStreamingContent, 'final');
      read.complete(conversation('same', [reply('new', 'final')]));
      await Future<void>.delayed(Duration.zero);
      expect(state.isStreaming, isFalse);
      expect(state.completedResponseRevision, 1);
      expect(visible, isNotEmpty);
      expect(visible.every((text) => text == 'final'), isTrue);
      await events.close();
    });

    test(
      'transport error after Done cannot supersede its pending read',
      () async {
        final read = Completer<Conversation?>();
        var reads = 0;
        state.dispose();
        state = ChatState(
          readConversation: (_) {
            reads++;
            return read.future;
          },
        );
        final events = StreamController<ChatStreamEvent>();
        state.startStreaming();
        state.listenToChatStreamForTest(events.stream, 'same');
        events.add(const ChatStreamEvent.done());
        events.addError('late transport error');
        await Future<void>.delayed(Duration.zero);
        expect(reads, 1);
        expect(state.errorMessage, isNull);
        read.complete(conversation('same', [reply('new', 'saved')]));
        await events.close();
        expect(state.completedResponseRevision, 1);
        expect(state.errorMessage, isNull);
      },
    );

    for (final throwsRead in [false, true]) {
      test(
        'failed terminal read preserves partial text (throws=$throwsRead)',
        () async {
          state.dispose();
          state = ChatState(
            readConversation: (_) async {
              if (throwsRead) throw StateError('storage unavailable');
              return null;
            },
          );
          final events = StreamController<ChatStreamEvent>();
          state.startStreaming();
          state.listenToChatStreamForTest(events.stream, 'same');
          events.add(const ChatStreamEvent.contentDelta('partial'));
          events.add(const ChatStreamEvent.done());
          await events.close();
          expect(state.isStreaming, isFalse);
          expect(state.displayMessages.single.content, 'partial');
          expect(state.errorMessage, isNotNull);
          expect(state.completedResponseRevision, 0);
        },
      );
    }

    for (final savedNewReply in [false, true]) {
      testWidgets('missing Done requires a new reply (saved=$savedNewReply)', (
        tester,
      ) async {
        var saved = conversation('same', [reply('old', 'old reply')]);
        state.dispose();
        state = ChatState(readConversation: (_) async => saved);
        await state.loadConversation('same');
        state.startStreaming();
        final events = StreamController<ChatStreamEvent>();
        state.listenToChatStreamForTest(events.stream, 'same');
        if (savedNewReply) {
          saved = conversation('same', [reply('new', 'new reply')]);
        }
        unawaited(events.close());
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(milliseconds: 700));
        await tester.pump(const Duration(milliseconds: 1000));
        expect(state.isStreaming, isFalse);
        expect(state.completedResponseRevision, savedNewReply ? 1 : 0);
        expect(state.errorMessage, savedNewReply ? isNull : isNotNull);
      });
    }

    test('synchronous response consumer can replace the active turn', () async {
      final events = StreamController<ChatStreamEvent>();
      state.startStreaming();
      state.listenToChatStreamForTest(events.stream, 'same');
      final subscription = state.responseEvents.listen((_) {
        state.startStreaming();
        state.appendStreamingContent('next');
      });
      events.add(const ChatStreamEvent.contentDelta('old'));
      await Future<void>.delayed(Duration.zero);
      expect(state.currentStreamingContent, 'next');
      await subscription.cancel();
      await events.close();
    });

    test('late error recovery read cannot overwrite the next turn', () async {
      final read = Completer<Conversation?>();
      state.dispose();
      state = ChatState(readConversation: (_) => read.future);
      final events = StreamController<ChatStreamEvent>();
      state.startStreaming();
      state.listenToChatStreamForTest(events.stream, 'same');
      events.addError('network failure');
      await Future<void>.delayed(Duration.zero);
      state.startStreaming();
      state.appendStreamingContent('next');
      read.complete(conversation('same', [reply('old', 'old')]));
      await events.close();
      expect(state.isStreaming, isTrue);
      expect(state.currentStreamingContent, 'next');
      expect(state.errorMessage, isNull);
      expect(state.completedResponseRevision, 0);
    });
  });

  group('mobile memory behaviour', () {
    test(
      'summary snapshots stay immutable across reads and refreshes',
      () async {
        const summary = ConversationSummary(
          id: 'c',
          title: 'old',
          lastMessagePreview: '',
          model: '',
          updatedAt: 0,
        );
        final rows = [summary];
        state.dispose();
        state = ChatState(listConversations: () async => rows);
        await state.refreshConversationList();
        final snapshot = state.conversations;
        expect(state.conversations, same(snapshot));
        expect(snapshot.clear, throwsUnsupportedError);
        rows.clear();
        await state.refreshConversationList();
        expect(state.conversations, isEmpty);
        expect(snapshot, [summary]);
      },
    );

    test('streaming deltas keep message views stable', () async {
      state.startStreaming();
      final firstView = state.messages;
      final firstList = state.displayMessages;
      expect(state.displayMessagesBuildCount, 1);
      var stateNotifications = 0;
      var tailNotifications = 0;
      state.addListener(() => stateNotifications++);
      state.streamUpdates.addListener(() => tailNotifications++);

      state.appendStreamingContent('delta');
      await Future<void>.delayed(const Duration(milliseconds: 120));

      // Content-only notifications must not rebuild the message list.
      expect(identical(firstView, state.messages), isTrue);
      expect(identical(firstList, state.displayMessages), isTrue);
      expect(state.displayMessagesBuildCount, 1);
      expect(stateNotifications, 0);
      expect(tailNotifications, 1);

      state.endStreaming();
      expect(identical(firstList, state.displayMessages), isFalse);
      expect(state.displayMessagesBuildCount, 2);
    });

    test('background pauses repaint timer and resume flushes once', () async {
      state.startStreaming();
      var notifications = 0;
      state.addListener(() => notifications++);

      state.appendStreamingContent('hello');
      expect(state.hasScheduledStreamFlush, isTrue);

      state.didChangeAppLifecycleState(AppLifecycleState.paused);
      expect(state.hasScheduledStreamFlush, isFalse);

      state.appendStreamingContent(' world');
      await Future<void>.delayed(const Duration(milliseconds: 120));
      // Deltas are buffered without waking the UI while backgrounded.
      expect(notifications, 0);
      expect(state.currentStreamingContent, 'hello world');

      state.didChangeAppLifecycleState(AppLifecycleState.resumed);
      expect(notifications, 1);
    });

    test('many deltas accumulate without losing content', () {
      state.startStreaming();
      for (var index = 0; index < 4000; index++) {
        state.appendStreamingContent('a');
      }
      expect(state.currentStreamingContent.length, 4000);
      // Repeated reads while idle must not rebuild the string.
      expect(
        identical(state.currentStreamingContent, state.currentStreamingContent),
        isTrue,
      );
    });

    test('reset clears both buffers for a new turn', () {
      state.startStreaming();
      state.appendStreamingContent('old');
      state.appendThinkingContent('old thought');
      state.startStreaming();
      expect(state.currentStreamingContent, '');
      expect(state.currentThinkingContent, '');
      state.appendThinkingContent('fresh');
      expect(state.currentThinkingContent, 'fresh');
    });

    test('retry reset discards only the partial reply', () async {
      final events = StreamController<ChatStreamEvent>();
      state.startStreaming();
      state.listenToChatStreamForTest(events.stream, 'conv-reset');
      state.appendStreamingContent('discarded');
      events.add(const ChatStreamEvent.retryReset());
      await Future<void>.delayed(Duration.zero);
      expect(state.currentStreamingContent, '');
      state.appendStreamingContent('kept');
      expect(state.currentStreamingContent, 'kept');
      await events.close();
    });

    test('displayMessages is cached between notifications', () {
      final first = state.displayMessages;
      expect(identical(first, state.displayMessages), isTrue);
      state.startStreaming();
      expect(identical(first, state.displayMessages), isFalse);
    });

    test('the exposed message list is unmodifiable', () {
      expect(
        () => state.messages.add(
          Message(
            id: 'x',
            role: MessageRole.user,
            content: 'x',
            model: 'test',
            timestamp: 0,
            messageType: MessageType.say,
          ),
        ),
        throwsUnsupportedError,
      );
    });
  });

  group('ChatState defaults', () {
    test('initial enableThinking is true', () {
      expect(state.enableThinking, true);
    });

    test('initial isStreaming is false', () {
      expect(state.isStreaming, false);
    });

    test('initial currentConversationId is null', () {
      expect(state.currentConversationId, isNull);
    });

    test('initial messages is empty', () {
      expect(state.messages, isEmpty);
    });

    test('initial streaming content is empty', () {
      expect(state.currentStreamingContent, '');
      expect(state.currentThinkingContent, '');
    });

    test('initial currentCharacter is null', () {
      expect(state.currentCharacter, isNull);
    });

    test('initial displayMessages is empty', () {
      expect(state.displayMessages, isEmpty);
    });
  });

  group('enableThinking', () {
    test('setEnableThinking updates value', () {
      state.setEnableThinking(false);
      expect(state.enableThinking, false);
      state.setEnableThinking(true);
      expect(state.enableThinking, true);
    });
  });

  group('streaming lifecycle', () {
    test('startStreaming sets isStreaming and resets content', () {
      state.appendStreamingContent('leftover');
      state.appendThinkingContent('leftover');
      state.startStreaming();

      expect(state.isStreaming, true);
      expect(state.currentStreamingContent, '');
      expect(state.currentThinkingContent, '');
    });

    test('appendStreamingContent accumulates deltas', () {
      state.startStreaming();
      state.appendStreamingContent('Hello');
      state.appendStreamingContent(' World');
      expect(state.currentStreamingContent, 'Hello World');
    });

    test('appendThinkingContent accumulates deltas', () {
      state.startStreaming();
      state.appendThinkingContent('Step 1');
      state.appendThinkingContent(' → Step 2');
      expect(state.currentThinkingContent, 'Step 1 → Step 2');
    });

    test('endStreaming sets isStreaming to false', () {
      state.startStreaming();
      state.endStreaming();
      expect(state.isStreaming, false);
    });
  });

  group('error handling', () {
    test('setError sets error message and stops streaming', () {
      state.startStreaming();
      state.setError('Something went wrong', failedContent: 'test message');
      expect(state.errorMessage, 'Something went wrong');
      expect(state.lastFailedContent, 'test message');
      expect(state.isStreaming, false);
    });

    test('clearError clears error state', () {
      state.setError('error', failedContent: 'content');
      state.clearError();
      expect(state.errorMessage, isNull);
      expect(state.lastFailedContent, isNull);
    });
  });

  group('notifyListeners', () {
    test('setEnableThinking notifies', () {
      var notified = false;
      state.addListener(() => notified = true);
      state.setEnableThinking(false);
      expect(notified, true);
    });

    test('startStreaming notifies', () {
      var notified = false;
      state.addListener(() => notified = true);
      state.startStreaming();
      expect(notified, true);
    });

    test('endStreaming notifies', () {
      var count = 0;
      state.addListener(() => count++);
      state.startStreaming();
      state.endStreaming();
      expect(count, 2);
    });
  });

  group('stream event handling', () {
    test('Done path sets _doneEventReceived and ends streaming', () async {
      final controller = StreamController<ChatStreamEvent>();

      state.startStreaming();
      state.listenToChatStreamForTest(controller.stream, 'conv-1');

      controller.add(const ChatStreamEvent.contentDelta('Hello'));
      controller.add(const ChatStreamEvent.done());
      await Future.delayed(const Duration(milliseconds: 50));

      expect(state.isStreaming, false);
      expect(state.currentStreamingContent, 'Hello');

      await controller.close();
    });

    test('onDone without Done event triggers grace window fallback', () async {
      final controller = StreamController<ChatStreamEvent>();

      state.startStreaming();
      state.listenToChatStreamForTest(controller.stream, 'conv-2');

      controller.add(const ChatStreamEvent.contentDelta('Partial'));
      await controller.close();
      await Future.delayed(const Duration(milliseconds: 2500));

      expect(state.isStreaming, false);
    });

    test(
      'stale conversation ID does not update error/streaming state',
      () async {
        final controller = StreamController<ChatStreamEvent>();

        state.startStreaming();
        state.listenToChatStreamForTest(controller.stream, 'conv-old');

        state.setCurrentConversationIdForTest('conv-new');

        controller.add(const ChatStreamEvent.error('old error'));
        await Future.delayed(const Duration(milliseconds: 50));

        expect(state.errorMessage, isNull);

        await controller.close();
        state.endStreaming();
      },
    );

    test('onError with stale conversation ID is ignored', () async {
      final controller = StreamController<ChatStreamEvent>();

      state.startStreaming();
      state.listenToChatStreamForTest(controller.stream, 'conv-old');

      state.setCurrentConversationIdForTest('conv-new');

      controller.addError('network failure');
      await Future.delayed(const Duration(milliseconds: 50));

      expect(state.errorMessage, isNull);
      expect(state.isStreaming, true);

      await controller.close();
      state.endStreaming();
    });

    test('error event sets _errorMessage and notifies', () async {
      final controller = StreamController<ChatStreamEvent>();
      var notified = false;

      state.startStreaming();
      state.listenToChatStreamForTest(controller.stream, 'conv-3');
      state.addListener(() => notified = true);

      controller.add(const ChatStreamEvent.error('API error'));
      await Future.delayed(const Duration(milliseconds: 50));

      expect(state.errorMessage, 'API error');
      expect(notified, true);

      await controller.close();
      state.endStreaming();
    });

    test('catch block in event handler sets _errorMessage', () async {
      final controller = StreamController<ChatStreamEvent>();

      state.startStreaming();
      state.listenToChatStreamForTest(controller.stream, 'conv-4');

      controller.add(const ChatStreamEvent.contentDelta('Hi'));
      controller.add(const ChatStreamEvent.error('server error'));
      await Future.delayed(const Duration(milliseconds: 50));

      expect(state.errorMessage, 'server error');
      expect(state.currentStreamingContent, 'Hi');

      await controller.close();
      state.endStreaming();
    });

    test(
      'retry reset clears streaming content without setting error',
      () async {
        final controller = StreamController<ChatStreamEvent>();

        state.startStreaming();
        state.listenToChatStreamForTest(controller.stream, 'conv-5');

        controller.add(const ChatStreamEvent.contentDelta('old content'));
        await Future.delayed(const Duration(milliseconds: 50));
        expect(state.currentStreamingContent, 'old content');

        controller.add(const ChatStreamEvent.retryReset());
        await Future.delayed(const Duration(milliseconds: 50));

        expect(state.currentStreamingContent, '');
        expect(state.currentThinkingContent, '');
        expect(state.errorMessage, isNull);

        await controller.close();
        state.endStreaming();
      },
    );

    test('cancel event does not turn partial text into an error', () async {
      final controller = StreamController<ChatStreamEvent>();

      state.startStreaming();
      state.listenToChatStreamForTest(controller.stream, 'conv-cancel');

      controller.add(const ChatStreamEvent.contentDelta('Partial'));
      controller.add(const ChatStreamEvent.generationCancelled());
      controller.add(const ChatStreamEvent.done());
      await Future.delayed(const Duration(milliseconds: 50));

      expect(state.isStreaming, false);
      expect(state.currentStreamingContent, 'Partial');
      expect(state.errorMessage, isNull);

      await controller.close();
    });
  });
}
