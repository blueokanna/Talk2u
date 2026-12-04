import 'dart:async';

import 'package:talk2u/src/l10n/app_strings.dart';
import 'package:talk2u/src/lexicon/lookup_phrases.dart';
import 'package:talk2u/src/services/companion_lookup.dart';
import 'package:talk2u/src/services/photo_day.dart';

enum AgentAction { web, apps, photos, clarify, readOnly }

typedef AgentProgress = ({AgentAction action, int step, int total});
typedef AgentResult = ({String reply, LookupEvidence? evidence});

class CompanionAgentPlan {
  const CompanionAgentPlan._(this._steps);

  final List<_AgentStep> _steps;
  static const lookupModel = 'companion-lookup';

  static bool isConversationExport(String text) =>
      exportConversation.hasMatch(text.trim());

  String get model => _steps.any((step) => step.action == AgentAction.photos)
      ? PhotoDay.model
      : lookupModel;

  static CompanionAgentPlan? fromUser(String text) {
    if (text.length > 600) return null;
    text = text.trim();
    final quotedSearch = CompanionLookup.quotedWebQuery(text);
    if (quotedSearch != null) {
      return CompanionAgentPlan._([
        _AgentStep(AgentAction.web, lookup: quotedSearch),
      ]);
    }
    final parts = text
        .split(agentStepSeparator)
        .map((part) => part.trim().replaceFirst(agentStepPrefix, ''))
        .where((part) => part.isNotEmpty)
        .toList();
    if (parts.length == 1) {
      final step = _AgentStep.fromUser(parts.single);
      return step == null ? null : CompanionAgentPlan._([step]);
    }
    final steps = parts.map(_AgentStep.fromUser).toList();
    if (steps.every((step) => step == null)) return null;
    // Never merge an unrecognized clause into a search query. A batch must
    // state each action explicitly so its arguments stay within that clause.
    if (steps.length > 3 || steps.contains(null)) {
      return const CompanionAgentPlan._([_AgentStep(AgentAction.clarify)]);
    }
    return CompanionAgentPlan._(steps.cast<_AgentStep>());
  }

  Future<AgentResult?> execute({
    required Future<bool> Function() disconnected,
    required Future<String> Function(String, String)? infer,
    required bool Function() isCurrent,
    required Stream<void> cancellation,
    required void Function(AgentProgress) onProgress,
  }) async {
    final replies = <String>[];
    for (var index = 0; index < _steps.length; index++) {
      if (!isCurrent()) return null;
      final step = _steps[index];
      onProgress((action: step.action, step: index + 1, total: _steps.length));
      if (!isCurrent()) return null;
      final strings = AppStrings.current;
      switch (step.action) {
        case AgentAction.clarify:
          replies.add(strings.agentClarify);
        case AgentAction.readOnly:
          replies.add(strings.lookupReadOnly);
        case AgentAction.photos:
          final cancel = cancellation.listen((_) => PhotoDay.cancel().ignore());
          try {
            replies.add(await PhotoDay.summarize(step.daysAgo!));
          } finally {
            await cancel.cancel();
          }
        case AgentAction.web:
        case AgentAction.apps:
          final lookup =
              step.lookup ?? await CompanionLookup.resolve(step.text!, infer);
          if (!isCurrent()) return null;
          if (lookup == null) {
            replies.add(strings.lookupTopic);
            continue;
          }
          final offline = lookup.kind == LookupKind.web && await disconnected();
          if (!isCurrent()) return null;
          final evidence = await lookup.run(
            disconnected: offline,
            cancellation: cancellation,
          );
          if (!isCurrent()) return null;
          if (_steps.length == 1) {
            // An inventory request needs the actual list and matching count.
            // The model can turn that list into a generic summary.
            return (
              reply: evidence.reply,
              evidence: lookup.kind == LookupKind.apps && lookup.query.isEmpty
                  ? null
                  : evidence,
            );
          }
          replies.add(evidence.reply);
      }
    }
    if (!isCurrent()) return null;
    return (reply: replies.join('\n\n'), evidence: null);
  }
}

class _AgentStep {
  const _AgentStep(this.action, {this.lookup, this.daysAgo, this.text});

  final AgentAction action;
  final CompanionLookup? lookup;
  final int? daysAgo;
  final String? text;

  static _AgentStep? fromUser(String text) {
    if (CompanionLookup.requestsWrite(text)) {
      return const _AgentStep(AgentAction.readOnly);
    }
    final day = PhotoDay.daysAgo(text);
    if (day != null) return _AgentStep(AgentAction.photos, daysAgo: day);
    final lookup = CompanionLookup.fromUser(text);
    if (lookup != null) {
      return _AgentStep(
        lookup.kind == LookupKind.apps ? AgentAction.apps : AgentAction.web,
        lookup: lookup,
      );
    }
    final kind = CompanionLookup.candidateKind(text);
    if (kind == null) return null;
    return _AgentStep(
      kind == LookupKind.apps ? AgentAction.apps : AgentAction.web,
      text: text,
    );
  }
}
