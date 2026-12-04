import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:talk2u/l10n/generated/app_localizations.dart';
import 'package:talk2u/src/services/contact_schedule.dart';

String? _nextContact(BuildContext context, Map<String, dynamic> config) {
  final timestamp = config['next'];
  if (timestamp is! int) return null;
  final due = DateTime.fromMillisecondsSinceEpoch(timestamp);
  final format = MaterialLocalizations.of(context);
  final time = format.formatTimeOfDay(
    TimeOfDay.fromDateTime(due),
    alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
  );
  return '${format.formatShortDate(due)} $time';
}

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
  final next = _nextContact(context, config);
  final notificationsOff = config['notifications'] == false;
  final allowExactAlarms = config['exactAlarms'] == false;
  final action = await showDialog<String>(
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
              Text(strings.contactBackground),
              if (next != null && config['conversation'] == conversation) ...[
                const SizedBox(height: 8),
                Text(strings.contactNext(next)),
              ],
              if (notificationsOff) ...[
                const SizedBox(height: 8),
                Text(strings.contactPermission),
                TextButton(
                  onPressed: () =>
                      Navigator.pop(context, 'notificationSettings'),
                  child: Text(strings.contactOpenNotifications),
                ),
              ],
              const SizedBox(height: 12),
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
              if (allowExactAlarms && config['enabled'] == true)
                TextButton(
                  onPressed: () => Navigator.pop(context, 'exactAlarmSettings'),
                  child: Text(strings.contactExactAlarms),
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
            onPressed: () => Navigator.pop(context, 'save'),
            child: Text(MaterialLocalizations.of(context).saveButtonLabel),
          ),
        ],
      ),
    ),
  );
  if (action == null || !context.mounted) return;
  if (action != 'save') {
    await channel.invokeMethod<void>(action);
    return;
  }
  if (enabled && await channel.invokeMethod<bool>('permission') != true) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(strings.contactPermission),
          action: SnackBarAction(
            label: strings.contactOpenNotifications,
            onPressed: () => channel.invokeMethod<void>('notificationSettings'),
          ),
        ),
      );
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
    'morningAlternatives': [
      strings.morningContactNote,
      strings.morningContactWarm,
    ],
    'eveningAlternatives': [
      strings.eveningContactNote,
      strings.eveningContactWarm,
    ],
    'meeting': strings.meetingContact,
    'break': strings.breakContact,
  });
  if (!enabled || !context.mounted) return;
  final updated = await channel.invokeMapMethod<String, dynamic>('settings', {
    'id': id,
  });
  if (!context.mounted || updated == null) return;
  final planned = _nextContact(context, updated);
  if (planned != null) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(strings.contactNext(planned))));
  }
}
