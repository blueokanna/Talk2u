import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:talk2u/l10n/generated/app_localizations_zh.dart';
import 'package:talk2u/src/prompts/persona_prompts.dart';
import 'package:talk2u/src/rust/api/data_models.dart';
import 'package:talk2u/src/services/companion_behavior.dart';
import 'package:talk2u/src/services/observation_dialogue.dart';
import 'package:talk2u/src/services/offline_llm_service.dart';

void main() {
  final strings = AppLocalizationsZh();
  final prompts = <List<OfflineChatMessage>>[];
  final replies = <Completer<String?>>[];
  late ObservationDialogue dialogue;
  var welcome = true, cancellations = 0;
  setUp(() {
    prompts.clear();
    replies.clear();
    welcome = true;
    cancellations = 0;
    dialogue = ObservationDialogue(
      generate: (messages) {
        prompts.add(messages);
        final draft = Completer<String?>();
        replies.add(draft);
        return draft.future;
      },
      cancelGeneration: () async {
        cancellations++;
      },
    );
  });

  Future<String?> respond({
    String? text,
    CompanionSignal? signal,
    ({int faces, bool dim})? scene,
    int now = 0,
    bool typed = false,
    String persona = defaultCompanionPrompt,
    List<Message> history = const [],
    Future<List<String>> Function(String)? recall,
  }) => dialogue.respond(
    history: history,
    persona: persona,
    strings: strings,
    now: now,
    welcome: () => welcome,
    signal: signal,
    scene: scene,
    transcript: text,
    typed: typed,
    recall: recall,
  );

  test(
    'keeps the selected persona and recent chat, with camera cues outside the transcript',
    () async {
      final history = [
        Message(
          id: 'u',
          role: MessageRole.user,
          content: '明天排练',
          model: '',
          timestamp: 0,
          messageType: MessageType.say,
        ),
      ];
      final answer = respond(
        text: '那首歌呢',
        signal: CompanionSignal.concern,
        scene: (faces: 1, dim: true),
        persona: deepSeekDescription,
        history: history,
      );
      final prompt = prompts.single;
      expect(
        prompt.where((m) => m.role == 'system').map((m) => m.content),
        contains(deepSeekDescription),
      );
      expect(prompt.where((m) => m.role == 'user').map((m) => m.content), [
        '明天排练',
        '那首歌呢',
      ]);
      expect(prompt[1].content, contains('Avoid describing or interpreting'));
      expect(prompt.first.content, deepSeekDescription);
      expect(prompt[1].content, contains('currently detects one face'));
      expect(prompt[1].content, contains('The frame is dim'));
      expect(prompt[1].content, contains('language of the current exchange'));
      expect(
        prompt.map((m) => m.content),
        isNot(contains(defaultCompanionPrompt)),
      );
      replies.single.complete('用排练那首？');
      expect(await answer, '用排练那首？');
      expect(history, hasLength(1));
    },
  );

  test(
    'reads matching local memories using the user words and drops a lookup that outlives consent',
    () async {
      final lookup = Completer<List<String>>();
      final queries = <String>[];
      final stale = respond(
        text: '昨天的排练',
        recall: (q) {
          queries.add(q);
          return lookup.future;
        },
      );
      await dialogue.cancel();
      lookup.complete(['旧稿']);
      expect(await stale, isNull);
      expect(prompts, isEmpty);
      final reply = respond(
        text: '还记得曲风吗？',
        signal: CompanionSignal.smile,
        recall: (q) async {
          queries.add(q);
          return ['排练时喜欢蓝调'];
        },
      );
      await Future<void>.delayed(Duration.zero);
      expect(queries, ['昨天的排练', '还记得曲风吗？']);
      expect(
        prompts.single
            .where((m) => m.role == 'system')
            .map((m) => m.content)
            .join('\n'),
        contains('排练时喜欢蓝调'),
      );
      expect(prompts.single.last.content, '还记得曲风吗？');
      replies.single.complete('蓝调。');
      expect(await reply, '蓝调。');
    },
  );

  test(
    'no unanswered follow-up even after hours, explicit quiet wins over a new cue',
    () async {
      final first = respond(signal: CompanionSignal.smile);
      replies.last.complete('这句唱得真痛快。');
      dialogue.delivered((await first)!, proactive: true);
      expect(
        await respond(signal: CompanionSignal.arrival, now: 18000000),
        isNull,
      );
      expect(await respond(text: '我想静一静'), isNull);
      expect(
        await respond(signal: CompanionSignal.concern, now: 18001000),
        isNull,
      );
      expect(prompts, hasLength(1));
    },
  );

  test('local model can stay silent, and no timer initiates a turn', () async {
    expect(await respond(now: 86400000), isNull);
    final offer = respond(signal: CompanionSignal.arrival);
    expect(
      prompts.single.any((m) => m.content == defaultCompanionPrompt),
      isTrue,
    );
    replies.last.complete('SILENCE');
    expect(await offer, isNull);
    expect(await respond(signal: CompanionSignal.smile, now: 1200), isNull);
    expect(prompts, hasLength(1));
  });

  test('self-talk does not count as a reply to a proactive line', () async {
    final offer = respond(signal: CompanionSignal.arrival);
    replies.last.complete('我在这儿。');
    dialogue.delivered((await offer)!, proactive: true);

    final thinking = respond(text: '钥匙放哪了……');
    replies.last.complete('silence\r\n');
    expect(await thinking, isNull);
    expect(dialogue.hasUserTurn, isFalse);
    expect(await respond(signal: CompanionSignal.smile, now: 120000), isNull);

    final question = respond(text: '你能帮我想一想吗？');
    expect(prompts.last.map((m) => m.content), isNot(contains('钥匙放哪了……')));
    replies.last.complete('想想你进门之后去了哪里。');
    final answer = (await question)!;
    dialogue.delivered(answer, proactive: false);
    expect(dialogue.hasUserTurn, isTrue);
    final next = respond(signal: CompanionSignal.smile, now: 120000);
    replies.last.complete('SILENCE');
    expect(await next, isNull);
    expect(prompts, hasLength(4));
  });

  test(
    'speech can stay silent and a direct question resumes the dialogue',
    () async {
      final thinking = respond(text: '钥匙放哪了……');
      expect(prompts.last[1].content, contains('unfinished sentences'));
      replies.last.complete('SILENCE');
      expect(await thinking, isNull);

      expect(await respond(text: '请别说话'), isNull);
      final question = respond(text: '你记得排练几点开始吗？', typed: true);
      expect(prompts.last[1].content, contains('Answer it directly'));
      replies.last.complete('十点。');
      expect(await question, '十点。');
    },
  );

  test(
    'an explicit spoken request gets the direct reply instruction',
    () async {
      final answer = respond(text: '请你用一句话告诉我，海水为什么是咸的？');
      expect(prompts.last[1].content, contains('Answer it directly'));
      expect(prompts.last[1].content, isNot(contains('Return SILENCE')));
      replies.last.complete('因为溶解的盐分在海里累积。');
      expect(await answer, '因为溶解的盐分在海里累积。');
    },
  );

  test(
    'a stalled native turn does not keep observation controls waiting',
    () async {
      final draft = Completer<String?>();
      final nativeStop = Completer<void>();
      dialogue = ObservationDialogue(
        generate: (_) => draft.future,
        cancelGeneration: () => nativeStop.future,
        cancelTimeout: Duration.zero,
      );
      final stale = respond(text: '先说说排练');
      await dialogue.cancel();
      expect(nativeStop.isCompleted, isFalse);
      draft.complete('迟到的回复');
      expect(await stale, isNull);
      nativeStop.complete();
    },
  );

  test(
    'direct requests time out while an expired proactive turn stays quiet',
    () async {
      final drafts = <Completer<String?>>[];
      dialogue = ObservationDialogue(
        generate: (_) {
          final draft = Completer<String?>();
          drafts.add(draft);
          return draft.future;
        },
        cancelGeneration: () async => cancellations++,
        turnTimeout: Duration.zero,
      );
      await expectLater(
        respond(text: '讲讲排练', typed: true),
        throwsA(
          isA<TimeoutException>().having(
            (error) => error.message,
            'message',
            strings.observationReplyTimeout,
          ),
        ),
      );
      expect(await respond(signal: CompanionSignal.arrival), isNull);
      expect(cancellations, 2);
      for (final draft in drafts) {
        draft.complete('迟到的回复');
      }
      expect(dialogue.hasUserTurn, isFalse);
    },
  );

  test(
    'stopping or speaking during generation discards the old line',
    () async {
      final first = respond(signal: CompanionSignal.arrival);
      await dialogue.cancel();
      final second = respond(text: '说说昨天那次排练');
      replies.first.complete('过时的开场白');
      expect(await first, isNull);
      welcome = false;
      replies.last.complete('已经离开了');
      expect(await second, isNull);
      expect(cancellations, 1);
    },
  );
}
