import 'dart:async';

import 'package:talk2u/l10n/generated/app_localizations.dart';
import 'package:talk2u/src/lexicon/companion_lexicon.dart';
import 'package:talk2u/src/prompts/offline_prompt.dart';
import 'package:talk2u/src/rust/api/data_models.dart';
import 'package:talk2u/src/services/companion_behavior.dart';
import 'package:talk2u/src/services/offline_llm_service.dart';

enum ObservationMode { camera, listen }

/// Lives for one consented session. Its only model capability is local text
/// generation. Temporary turns never enter the persisted conversation.
class ObservationDialogue {
  ObservationDialogue({
    required this.generate,
    required this.cancelGeneration,
    this.turnTimeout = const Duration(seconds: 24),
    this.cancelTimeout = const Duration(milliseconds: 750),
  });

  final Future<String?> Function(List<OfflineChatMessage>) generate;
  final Future<void> Function() cancelGeneration;
  final Duration turnTimeout;
  final Duration cancelTimeout;
  final _turns = <Message>[];
  int _revision = 0;
  bool _drafting = false, _awaitingUser = false;
  bool _quietRequested = false;
  int? _lastOffer;
  static final _silence = RegExp(
    r'^SILENCE[.!。！]?[ \t]*(?:\r?\n|$)',
    caseSensitive: false,
  );
  bool get hasUserTurn => _turns.any((m) => m.role == MessageRole.user);

  static Message _message(MessageRole role, String text) => Message(
    id: '',
    role: role,
    content: text,
    model: '',
    timestamp: 0,
    messageType: MessageType.say,
  );

  Future<void> cancel() async {
    ++_revision;
    if (!_drafting) return;
    _drafting = false;
    // Sensor controls must remain usable while a native inference call unwinds.
    await cancelGeneration().timeout(cancelTimeout, onTimeout: () {});
  }

  void _remember(MessageRole role, String text) {
    if (_turns.length >= 8) _turns.removeAt(0);
    _turns.add(_message(role, text));
  }

  void userTurn(String text) {
    _awaitingUser = false;
    _quietRequested = false;
    _remember(MessageRole.user, text);
  }

  void delivered(String line, {required bool proactive}) {
    _awaitingUser = proactive;
    _quietRequested = false;
    _remember(MessageRole.assistant, line);
  }

  Future<String?> respond({
    required List<Message> history,
    required String persona,
    required AppLocalizations strings,
    required int now,
    required bool Function() welcome,
    Future<List<String>> Function(String)? recall,
    CompanionSignal? signal,
    ({int faces, bool dim})? scene,
    String? transcript,
    bool typed = false,
  }) async {
    if (_drafting || !welcome()) return null;
    final proactive = transcript == null;
    final recent =
        _turns.reversed
            .followedBy(history.reversed)
            .where((m) => m.role == MessageRole.user)
            .firstOrNull
            ?.content ??
        '';
    if (proactive) {
      if (signal == null ||
          _awaitingUser ||
          _quietRequested ||
          (_lastOffer != null && now - _lastOffer! < 60000)) {
        return null;
      }
      _lastOffer = now;
    } else if (requestsQuiet.hasMatch(transcript)) {
      _quietRequested = true;
      return null;
    }
    final visual = switch (signal) {
      CompanionSignal.arrival => 'One face remained in view.',
      CompanionSignal.smile =>
        'The detector repeatedly saw a smile-like shape.',
      CompanionSignal.concern =>
        'A subtle change in face shape persisted. Avoid describing or interpreting it. Offer company only if the conversation warrants it.',
      CompanionSignal.closer => 'The face occupies more of the frame.',
      CompanionSignal.dim => 'The frame grew darker.',
      null => '',
    };
    final visible = switch (scene) {
      (faces: 0, :final dim) =>
        'The front camera currently detects no face.${dim ? ' The frame is dim.' : ''}',
      (faces: 1, :final dim) =>
        'The front camera currently detects one face.${dim ? ' The frame is dim.' : ''}',
      (:final dim, faces: _) =>
        'The front camera currently detects multiple faces.${dim ? ' The frame is dim.' : ''}',
      null => '',
    };
    final addressed =
        transcript != null &&
        (typed || addressesCompanion.hasMatch(transcript.trim()));
    final instruction =
        'Speak in the language of the current exchange (otherwise ${strings.localeName}). '
        'Use the character’s voice and recent dialogue. A useful reply can be one short sentence. '
        'Return only speech without narration or markup. '
        'Face and light cues are uncertain. Do not infer feelings or describe unseen surroundings. '
        '${proactive
            ? 'Speak only if you have a timely reason to talk. Otherwise return SILENCE.'
            : addressed
            ? 'The last message addresses you. Answer it directly.'
            : 'Reply when addressed. Return SILENCE for self-talk, unfinished sentences, side conversations or requests for quiet.'} '
        '${_quietRequested ? 'They asked for quiet earlier. Resume only when addressed.' : ''} '
        '$visible $visual';
    final ticket = ++_revision;
    _drafting = true;
    try {
      final query = transcript ?? recent;
      final memories = recall == null || query.isEmpty
          ? const <String>[]
          : await recall(query);
      if (_revision != ticket || !welcome()) return null;
      final messages = buildOfflinePrompt(
        [
          ...history.reversed
              .where((m) => m.role != MessageRole.system)
              .take(6)
              .toList()
              .reversed,
          ..._turns,
          if (transcript != null) _message(MessageRole.user, transcript),
        ],
        persona: persona,
        runtimeContext: instruction,
        memories: memories,
      ).messages;
      // The final turn cues generation even when recent chat ended with the assistant.
      if (proactive) {
        messages.add(
          const OfflineChatMessage(
            role: 'user',
            content: 'Choose whether to speak now.',
          ),
        );
      }
      final result = await generate(messages).timeout(
        turnTimeout,
        onTimeout: () {
          if (_revision == ticket) {
            unawaited(cancel().catchError((Object _) {}));
          }
          if (proactive) return null;
          throw TimeoutException(strings.observationReplyTimeout);
        },
      );
      if (_revision != ticket || !welcome()) return null;
      final line = result?.trim() ?? '';
      if (line.isEmpty ||
          line.length > 400 ||
          _silence.hasMatch(line) ||
          line.toLowerCase().contains('<think>') ||
          line.startsWith('{') ||
          line.startsWith('```') ||
          proactive &&
              _turns.any(
                (m) => m.role == MessageRole.assistant && m.content == line,
              )) {
        return null;
      }
      if (transcript != null) userTurn(transcript);
      return line;
    } finally {
      if (_revision == ticket) _drafting = false;
    }
  }
}
