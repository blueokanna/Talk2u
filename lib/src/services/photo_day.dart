import 'package:flutter/services.dart';
import 'package:talk2u/src/l10n/app_strings.dart';
import 'package:talk2u/src/lexicon/photo_day_phrases.dart';

abstract final class PhotoDay {
  static const model = 'android-photo-day';
  static const _channel = MethodChannel('talk2u/photo_day');
  static int? daysAgo(String text) => photoQueryDaysAgo(text);

  static Future<String> summarize(int daysAgo) async {
    final strings = AppStrings.current;
    try {
      final data = await _channel.invokeMapMethod<Object?, Object?>(
        'summarize',
        {'daysAgo': daysAgo},
      );
      if (data case {
        'date': String date,
        'partial': bool partial,
        'total': int total,
        'analyzed': int analyzed,
        'labels': Map labels,
      }) {
        final chinese = AppStrings.locale.languageCode == 'zh';
        final counts = labels.entries
            .where((e) => e.key is String && e.value is int)
            .map((e) {
              final name = e.key as String;
              return strings.photoDayLabel(
                chinese ? chinesePhotoLabels[name.toLowerCase()] ?? name : name,
                e.value as int,
              );
            })
            .join(chinese ? '、' : ', ');
        return [
          if (partial) strings.photoDayPartial,
          strings.photoDaySummary(date, total, analyzed),
          if (counts.isNotEmpty)
            strings.photoDaySubjects(counts)
          else if (total > 0 && analyzed == 0)
            strings.photoDayUnavailable
          else if (analyzed > 0)
            strings.photoDayUnclear,
        ].join('\n');
      }
    } on PlatformException catch (e) {
      if (e.code == 'permission') return strings.photoDayDenied;
    } on MissingPluginException {
      return strings.photoDayUnavailable;
    }
    return strings.photoDayUnavailable;
  }

  static Future<void> cancel() async {
    await _channel.invokeMethod<void>('cancel');
  }
}
