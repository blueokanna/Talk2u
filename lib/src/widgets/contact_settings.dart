import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:talk2u/l10n/generated/app_localizations.dart';
import 'package:talk2u/src/services/contact_schedule.dart';

Future<void> showContactSettings(
  BuildContext context,
  String id,
  String name,
  String conversation,
  String persona,
) async {
  final strings = AppLocalizations.of(context);
  final channel = ContactSchedule.channel;
  final config =
      await channel.invokeMapMethod<String, dynamic>('settings', {'id': id}) ??
      {};
  final directory = await getApplicationDocumentsDirectory();
  if (!context.mounted) return;
  var enabled = config['enabled'] == true,
      quiet = config['quiet'] != false,
      calls = config['calls'] == true;
  var timing = config['timing'] as String? ?? 'both';
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, update) => AlertDialog(
        icon: const Icon(Icons.notifications_active_outlined),
        title: Text(name),
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(strings.contactEnabled),
              value: enabled,
              onChanged: (v) => update(() => enabled = v),
            ),
            if (enabled) ...[
              Text(strings.contactTiming),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                children: [
                  for (final entry in {
                    'morning': strings.contactMorning,
                    'evening': strings.contactNight,
                    'both': strings.contactBoth,
                  }.entries)
                    ChoiceChip(
                      label: Text(entry.value),
                      selected: timing == entry.key,
                      onSelected: (_) => update(() => timing = entry.key),
                    ),
                ],
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(strings.contactQuiet),
                value: quiet,
                onChanged: (v) => update(() => quiet = v),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(strings.contactCalls),
                value: calls,
                onChanged: (v) => update(() => calls = v),
              ),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(MaterialLocalizations.of(context).saveButtonLabel),
          ),
        ],
      ),
    ),
  );
  if (confirmed != true || !context.mounted) return;
  if (enabled && await channel.invokeMethod<bool>('permission') != true) {
    if (context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(strings.contactPermission)));
    }
    return;
  }
  await channel.invokeMethod('configure', {
    'id': id,
    'name': name,
    'conversation': conversation,
    'directory': directory.path,
    'enabled': enabled,
    'quiet': quiet,
    'calls': calls,
    'timing': timing,
    'callLabel': strings.startContinuousCall,
    'language': strings.localeName,
    'persona': persona,
    'morning': strings.morningContact,
    'evening': strings.eveningContact,
    'meeting': strings.meetingContact,
    'break': strings.breakContact,
  });
}
