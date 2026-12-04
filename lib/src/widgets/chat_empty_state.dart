import 'package:flutter/material.dart';
import 'package:talk2u/l10n/generated/app_localizations.dart';
import 'package:talk2u/src/theme/app_shapes.dart';

/// Empty transcript placeholder shown before the first message.
class ChatEmptyState extends StatelessWidget {
  const ChatEmptyState({super.key, required this.onChooseCharacter});

  final VoidCallback onChooseCharacter;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final strings = AppLocalizations.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact =
            constraints.maxHeight < 300 || constraints.maxWidth < 240;
        final verticalPadding = constraints.maxHeight < 96 ? 4.0 : 16.0;
        final minimumHeight = (constraints.maxHeight - verticalPadding * 2)
            .clamp(0.0, double.infinity)
            .toDouble();
        return SingleChildScrollView(
          padding: EdgeInsets.symmetric(
            horizontal: 16,
            vertical: verticalPadding,
          ),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: minimumHeight),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 400),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (!compact) ...[
                      ExcludeSemantics(
                        child: Container(
                          width: 104,
                          height: 104,
                          decoration: ShapeDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [
                                theme.colorScheme.primaryContainer,
                                theme.colorScheme.secondaryContainer,
                              ],
                            ),
                            shape: AppShapes.surface.copyWith(
                              side: BorderSide(
                                color: theme.colorScheme.outlineVariant,
                              ),
                            ),
                          ),
                          child: Icon(
                            Icons.forum_rounded,
                            size: 44,
                            color: theme.colorScheme.onPrimaryContainer,
                          ),
                        ),
                      ),
                      const SizedBox(height: 24),
                    ],
                    Text(
                      strings.startNewConversation,
                      style:
                          (compact
                                  ? theme.textTheme.titleMedium
                                  : theme.textTheme.headlineSmall)
                              ?.copyWith(fontWeight: FontWeight.w500),
                      textAlign: TextAlign.center,
                    ),
                    if (!compact) ...[
                      const SizedBox(height: 8),
                      Text(
                        strings.startNewConversationHint,
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodyLarge?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                          height: 1.5,
                        ),
                      ),
                    ],
                    SizedBox(height: compact ? 8 : 24),
                    if (constraints.maxWidth < 200)
                      IconButton.filledTonal(
                        onPressed: onChooseCharacter,
                        tooltip: strings.chooseCharacter,
                        icon: const Icon(Icons.person_add_rounded),
                      )
                    else
                      FilledButton.tonalIcon(
                        onPressed: onChooseCharacter,
                        icon: const Icon(Icons.person_add_rounded),
                        label: Text(strings.chooseCharacter),
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
