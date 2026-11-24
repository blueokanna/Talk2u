import 'package:talk2u/src/prompts/persona_prompts.dart';
import 'package:talk2u/src/rust/api/data_models.dart';
import 'package:talk2u/src/services/offline_llm_service.dart';

/// Take a prefix for identity or a suffix for recent dialogue. Stop reading at
/// the budget, even if the original message spans millions of UTF-16 units.
({String text, int tokens}) _fit(String text, int budget, {bool tail = false}) {
  var edge = tail ? text.length : 0;
  final runes = RuneIterator.at(text, edge);
  var cjk = 0, other = 0, tokens = 4;
  while (tail ? runes.movePrevious() : runes.moveNext()) {
    final r = runes.current;
    if (r >= 0x3400 && r <= 0x9fff ||
        r >= 0x20000 && r <= 0x2fa1f ||
        r >= 0x3040 && r <= 0x30ff ||
        r >= 0xac00 && r <= 0xd7af) {
      cjk++;
    } else {
      other++;
    }
    final cost = (3 * cjk + 1) ~/ 2 + (other + 3) ~/ 4 + 4;
    if (cost > budget) break;
    tokens = cost;
    edge = tail ? runes.rawIndex : runes.rawIndex + runes.currentSize;
  }
  return (
    text: tail ? text.substring(edge) : text.substring(0, edge),
    tokens: tokens,
  );
}

({List<OfflineChatMessage> messages, int maxOutputTokens}) buildOfflinePrompt(
  List<Message> history, {
  String? avoidRepeat,
  String? runtimeContext,
  Iterable<String> memories = const [],
}) {
  const budget = OfflineLlmService.contextSize - 1024 - 128;
  final rejected = avoidRepeat?.trim() ?? '';
  final rewrite = rejected.isEmpty
      ? null
      : _fit(
          offlineRewriteDirective(
            String.fromCharCodes(rejected.runes.take(600)),
          ),
          budget,
        );
  var remaining = budget - (rewrite?.tokens ?? 0);
  final messages = <OfflineChatMessage>[];
  if (runtimeContext != null) {
    final context = _fit(runtimeContext, 320);
    messages.add(OfflineChatMessage(role: 'system', content: context.text));
    remaining -= context.tokens;
  }
  for (final message in history) {
    if (message.role != MessageRole.system) continue;
    // Leave room for the user's answer and the question that prompted it.
    final systemBudget = remaining - 384;
    if (systemBudget <= 4) break;
    final content = message.content.startsWith('你是 Talk2U 的毛毛，一个喜欢收集有趣歌词')
        ? defaultCompanionPrompt
        : message.content;
    final fit = _fit(content, systemBudget);
    messages.add(OfflineChatMessage(role: 'system', content: fit.text));
    remaining -= fit.tokens;
    if (fit.text.length != content.length) break;
  }
  final recent = <OfflineChatMessage>[];
  final recall = memories.take(3).join('\n').trim();
  if (recall.isNotEmpty && remaining > 896) {
    final record = _fit('Earlier conversation excerpts:\n$recall', 384);
    messages.add(OfflineChatMessage(role: 'system', content: record.text));
    remaining -= record.tokens;
  }
  for (final message in history.reversed) {
    if (message.role == MessageRole.system || message.content.isEmpty) continue;
    final fit = _fit(message.content, remaining, tail: true);
    if (fit.text.trim().isEmpty) continue;
    recent.add(
      OfflineChatMessage(
        role: message.role == MessageRole.user ? 'user' : 'assistant',
        content: fit.text,
      ),
    );
    remaining -= fit.tokens;
    if (remaining <= 64) break;
  }
  messages.addAll(recent.reversed);
  if (rewrite != null) {
    messages.add(OfflineChatMessage(role: 'system', content: rewrite.text));
  }
  final output = (OfflineLlmService.contextSize - (budget - remaining) - 128)
      .clamp(512, OfflineLlmService.maxOutputTokens);
  return (messages: messages, maxOutputTokens: output);
}
