import 'package:flutter_test/flutter_test.dart';
import 'package:talk2u/src/lexicon/companion_lexicon.dart';
import 'package:talk2u/l10n/generated/app_localizations_zh.dart';
import 'package:talk2u/src/services/camera_observation_service.dart';
import 'package:talk2u/src/services/companion_behavior.dart';
import 'package:talk2u/src/services/companion_tools.dart';

void main() {
  test(
    'artist requests and model-selected playback use the same recording query',
    () async {
      final direct = await resolveCompanionTool(
        '我想要听许巍的歌曲',
        (_, _) => throw StateError('unexpected inference'),
      );
      expect(recordingQuery(direct!.title!), (artist: '许巍', title: ''));
      final inferred = await resolveCompanionTool(
        '今天想来点许巍',
        (_, _) async => '{"tool":"play","artist":"许巍"}',
      );
      expect(recordingQuery(inferred!.title!), (artist: '许巍', title: ''));
      expect(
        await resolveCompanionTool(
          '聊聊许巍的音乐',
          (_, _) async => '{"tool":"none"}',
        ),
        isNull,
      );
      expect(
        await resolveCompanionTool(
          '聊聊许巍的音乐',
          (_, _) async => '{"tool":"play","title":12}',
        ),
        isNull,
      );
    },
  );
  test(
    'the companion follows the song or smile, and varies a repeated opening',
    () {
      final strings = AppLocalizationsZh();
      expect(
        companionOpening(strings, lastUserLine: '我今天好累'),
        strings.companionRest,
      );
      expect(
        companionOpening(strings, lastUserLine: '我今天好累', persona: '说话安静'),
        strings.companionRestQuiet,
      );
      expect(
        companionOpening(strings, lastUserLine: '我终于做到了！', persona: '说话安静'),
        strings.companionCelebrateQuiet,
      );
      expect(
        companionOpening(strings, song: 'That Girl'),
        strings.companionAskSong('That Girl'),
      );
      expect(companionOpening(strings, smile: true), strings.companionAskSmile);
      expect(
        companionOpening(strings, persona: '害羞'),
        strings.companionAskQuiet,
      );
      expect(
        companionOpening(strings, previous: strings.companionAskMusic),
        strings.companionAskDay,
      );
    },
  );
  test('performance commands distinguish an invitation from discussion', () {
    for (final text in [
      '我这里希望可以给我播放一首The weekend歌曲',
      '给我播放一首 The Weekend 的歌曲好吗？',
    ]) {
      final title = performanceRequest(text)?.title;
      expect(title, isNotNull, reason: text);
      final query = recordingQuery(title!);
      expect(artistKey(query.artist), 'theweeknd');
      expect(query.title, isEmpty);
    }
    expect(performanceRequest('给我跳一支舞'), CompanionPerformance.dance);
    expect(performanceRequest('可以给我唱首歌吗？'), CompanionPerformance.song);
    expect(
      performanceRequest('Could you dance for me?'),
      CompanionPerformance.dance,
    );
    for (final text in [
      '她叫我给你跳支舞',
      '不要唱歌',
      '我昨天听你唱歌',
      'Sing a song about Saturn',
    ]) {
      expect(performanceRequest(text), isNull);
    }
  });

  test(
    'attention latches sustained changes and survives a single missed face',
    () {
      final attention = CompanionAttention();
      CompanionSignal? frame(
        int ms, {
        double smile = 0,
        double area = .11,
        bool visible = true,
        double light = .5,
      }) => attention.observe(
        CameraObservationState(
          status: 'observing',
          timestampMillis: ms,
          luma: light,
          faceCount: visible ? 1 : 0,
          primaryFace: visible
              ? CameraFacePosition(
                  centerX: .5,
                  centerY: .5,
                  area: area,
                  smile: smile,
                )
              : null,
        ),
      );
      expect(frame(100), isNull);
      expect(frame(700), CompanionSignal.arrival);
      expect(frame(950, smile: .9), isNull);
      expect(frame(1500, smile: .9), CompanionSignal.smile);
      expect(frame(1800, smile: .9), isNull);
      expect(frame(2100, visible: false), isNull);
      expect(frame(2300, area: .3), isNull);
      expect(frame(3000, area: .3), CompanionSignal.closer);
      expect(frame(4200, visible: false, light: .08), isNull);
      expect(frame(4800, visible: false, light: .08), CompanionSignal.dim);
      expect(frame(6000, light: .08), isNull);
    },
  );

  test(
    'missing scores, sample gaps and multiple faces break an expression candidate',
    () {
      final attention = CompanionAttention();
      CompanionSignal? frame(int time, {double? score, int faces = 1}) =>
          attention.observe(
            CameraObservationState(
              status: 'observing',
              timestampMillis: time,
              faceCount: faces,
              primaryFace: CameraFacePosition(
                centerX: .5,
                centerY: .5,
                sadness: score,
              ),
            ),
          );
      expect(frame(10), isNull);
      expect(frame(600), CompanionSignal.arrival);
      expect(frame(1100, score: .95), isNull);
      expect(frame(2000), isNull);
      expect(frame(3000, score: .95), isNull);
      expect(frame(6000, score: .95), isNull);
      expect(frame(7000, score: .95, faces: 2), isNull);
      expect(frame(8100, score: .95), isNull);
      expect(frame(8800, score: .95), CompanionSignal.arrival);
    },
  );

  test(
    'sensitive touch uses the character setting and debounces repeat taps',
    () {
      final reactions = TouchResponses();
      final first = reactions.react(
        AvatarTouch.chest,
        persona: '温柔',
        strings: AppLocalizationsZh(),
        now: 100,
      );
      expect(first?.cue, 'shy');
      expect(first?.line, contains('不可以'));
      expect(
        reactions.react(
          AvatarTouch.pelvis,
          persona: '',
          strings: AppLocalizationsZh(),
          now: 300,
        ),
        isNull,
      );
      expect(
        reactions
            .react(
              AvatarTouch.pelvis,
              persona: '',
              strings: AppLocalizationsZh(),
              now: 2000,
            )
            ?.cue,
        'angrySoft',
      );
    },
  );
}
