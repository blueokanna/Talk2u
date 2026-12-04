import 'dart:convert';

import 'package:talk2u/src/lexicon/companion_lexicon.dart';
import 'package:talk2u/src/prompts/companion_tool_prompt.dart';
import 'package:talk2u/src/services/companion_agent.dart';

// Avoid a second generation on unrelated conversation. Unambiguous invitations
// can also run before a model is installed or a remote provider is configured.
Future<CompanionPerformance?> resolveCompanionTool(
  String text,
  Future<String> Function(String instructions, String user) infer,
) async {
  if (CompanionAgentPlan.fromUser(text) != null ||
      declinesPerformance.hasMatch(text)) {
    return null;
  }
  final direct = performanceRequest(text);
  if (direct != null ||
      text.length > 500 ||
      !companionToolTopic.hasMatch(text)) {
    return direct;
  }
  try {
    final raw = (await infer(companionToolPrompt, text)).trim();
    final object = jsonDecode(
      raw
          .replaceFirst(RegExp(r'^```(?:json)?\s*'), '')
          .replaceFirst(RegExp(r'\s*```$'), ''),
    );
    if (object is! Map) return null;
    if (object['tool'] == 'play') {
      final artist = (object['artist'] as String? ?? '').trim();
      final title = (object['title'] as String? ?? '').trim();
      if (artist.length > 100 || title.length > 160) return null;
      if (artist.isEmpty && title.isEmpty) {
        return const CompanionPerformance.recording();
      }
      return CompanionPerformance.recording(
        artist.isEmpty
            ? title
            : '${title.isEmpty ? 'music' : title} by $artist',
      );
    }
    return switch (object['tool']) {
      'next' => CompanionPerformance.next,
      'replay' => CompanionPerformance.replay,
      'stop' => CompanionPerformance.stop,
      'dance' => CompanionPerformance.dance,
      'observe' => CompanionPerformance.observe,
      _ => null,
    };
  } on Object {
    return null;
  }
}
