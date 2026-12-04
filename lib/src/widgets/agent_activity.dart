import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:talk2u/l10n/generated/app_localizations.dart';
import 'package:talk2u/src/services/companion_agent.dart';
import 'package:talk2u/src/widgets/fluid_switcher.dart';

class AgentActivity extends StatelessWidget {
  const AgentActivity({super.key, required this.progress});

  final ValueListenable<AgentProgress?> progress;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: progress,
    builder: (context, event, _) {
      if (event == null) return const SizedBox.shrink();
      final strings = AppLocalizations.of(context);
      final (icon, action) = switch (event.action) {
        AgentAction.web => (Icons.travel_explore, strings.agentSearching),
        AgentAction.apps => (Icons.apps_outlined, strings.agentReadingApps),
        AgentAction.photos => (
          Icons.photo_library_outlined,
          strings.agentReadingPhotos,
        ),
        AgentAction.clarify ||
        AgentAction.readOnly => (Icons.rule, strings.agentChecking),
      };
      final text = event.total > 1
          ? strings.agentStep(action, event.step, event.total)
          : action;
      final theme = Theme.of(context);
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 2),
        child: Semantics(
          liveRegion: true,
          child: FluidSwitcher(
            child: Row(
              key: ValueKey(event),
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 16, color: theme.colorScheme.primary),
                const SizedBox(width: 8),
                Flexible(child: Text(text, style: theme.textTheme.labelMedium)),
              ],
            ),
          ),
        ),
      );
    },
  );
}
