import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:talk2u/src/l10n/app_strings.dart';
import 'package:talk2u/src/lexicon/photo_day_phrases.dart';
import 'package:talk2u/src/services/photo_day.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'distinguishes an empty day, unreadable photos and unrecognized subjects',
    () async {
      const channel = MethodChannel('talk2u/photo_day');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final strings = AppStrings.current;
      for (final (total, analyzed, detail) in [
        (0, 0, ''),
        (1, 0, strings.photoDayUnavailable),
        (1, 1, strings.photoDayUnclear),
      ]) {
        messenger.setMockMethodCallHandler(
          channel,
          (call) async => {
            'date': '2026-11-24',
            'partial': true,
            'total': total,
            'analyzed': analyzed,
            'labels': <String, int>{},
          },
        );
        expect(
          await PhotoDay.summarize(1),
          [
            strings.photoDayPartial,
            strings.photoDaySummary('2026-11-24', total, analyzed),
            if (detail.isNotEmpty) detail,
          ].join('\n'),
        );
      }
    },
  );

  test(
    'photo lookup requires a dated read request and a valid calendar day',
    () {
      final today = DateTime(2024, 3, 1, 23, 30);
      for (final query in [
        '我昨天都拍了什么照片？',
        '打开我的相册，看看昨天拍了什么',
        '帮我看看昨天的照片里都有什么内容',
        '我2024年2月29日都拍了哪些照片',
        'What photos did I take on 2024-02-29?',
      ]) {
        expect(photoQueryDaysAgo(query, today: today), 1);
      }
      for (final query in [
        'What photos did I take on 2023-02-29?',
        '别查我昨天都拍了什么照片',
        '删除我昨天拍的照片',
        '告诉别人我昨天都拍了什么照片',
      ]) {
        expect(photoQueryDaysAgo(query, today: today), isNull);
      }
    },
  );
}
