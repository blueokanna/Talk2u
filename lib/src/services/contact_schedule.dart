import 'dart:io';
import 'package:flutter/services.dart';
import 'package:talk2u/src/lexicon/contact_topics.dart';

class ContactSchedule {
  static const channel = MethodChannel('talk2u/contacts');
  static Future<void> observe(
    String character,
    String conversation,
    String text,
  ) async {
    if (!Platform.isAndroid) return;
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
