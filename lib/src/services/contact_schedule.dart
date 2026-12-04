import 'dart:io';
import 'package:flutter/services.dart';
import 'package:talk2u/src/lexicon/companion_lexicon.dart';
import 'package:talk2u/src/lexicon/contact_topics.dart';
import 'package:talk2u/src/l10n/app_strings.dart';
import 'package:talk2u/src/services/companion_behavior.dart';

class ContactSchedule {
  static const channel = MethodChannel('talk2u/contacts');
  static Future<void> observe(
    String character,
    String conversation,
    String text, {
    String? persona,
  }) async {
    if (!Platform.isAndroid) return;
    final quiet = requestsQuiet.hasMatch(text.trim());
    try {
      await channel.invokeMethod('context', {
        'id': character,
        'conversation': conversation,
        'quiet': quiet,
        'line': quiet
            ? null
            : companionFeeling(AppStrings.current, text, persona),
      });
    } on PlatformException {
      /* Topic scheduling can still proceed. */
    }
    if (quiet) return;
    for (final entry in contactTopics.entries) {
      final resolved = entry.value.$2.hasMatch(text);
      if (!resolved && !entry.value.$1.hasMatch(text)) continue;
      try {
        await channel.invokeMethod('observe', {
          'id': character,
          'conversation': conversation,
          'topic': entry.key,
          'resolved': resolved,
        });
      } on PlatformException {
        /* A reminder failure must not discard a chat turn. */
      }
    }
  }
}
