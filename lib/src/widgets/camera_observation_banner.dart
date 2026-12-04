import 'package:flutter/material.dart';
import 'package:talk2u/l10n/generated/app_localizations.dart';
import 'package:talk2u/src/services/camera_observation_service.dart';
import 'package:talk2u/src/theme/app_shapes.dart';

/// Status strip for the opt-in camera observation feature.
///
/// The mapping from observation state to text lives here so the chat page does
/// not carry privacy-sensitive wording inline. Unknown/idle states collapse.
class CameraObservationBanner extends StatelessWidget {
  const CameraObservationBanner({
    super.key,
    required this.state,
    this.listeningLabel,
    required this.onClose,
  });

  final CameraObservationState state;
  final String? listeningLabel;
  final VoidCallback onClose;

  static String? statusLabel(
    AppLocalizations strings,
    CameraObservationState state,
  ) => switch (state.status) {
    'starting' || 'requestingPermission' => strings.cameraObservationStarting,
    'observing' =>
      state.faceDetected
          ? strings.cameraObservationDetected
          : strings.cameraObservationSearching,
    'permissionDenied' => strings.cameraObservationDenied,
    'unsupported' when state.reason == 'ferplus_missing' => strings.ferHint,
    'unsupported' => strings.cameraObservationUnsupported,
    'error' when state.reason == 'ferplus_unavailable' =>
      strings.ferUnavailable,
    'error' => strings.cameraObservationFailed,
    'stopped'
        when state.reason == 'background' ||
            state.reason == 'permission_granted_tap_to_start' =>
      strings.cameraObservationRestart,
    _ => null,
  };

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final label = statusLabel(strings, state);
    if (label == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
      child: Material(
        color: theme.colorScheme.secondaryContainer,
        shape: AppShapes.field,
        clipBehavior: Clip.antiAlias,
        child: Row(
          children: [
            const SizedBox(width: 12),
            Icon(
              Icons.videocam_outlined,
              size: 18,
              color: theme.colorScheme.onSecondaryContainer,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                listeningLabel ?? label,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSecondaryContainer,
                ),
              ),
            ),
            IconButton(
              tooltip: state.isObserving || state.isStarting
                  ? strings.cameraObservationStop
                  : strings.cameraObservationClose,
              onPressed: onClose,
              icon: const Icon(Icons.close, size: 18),
              color: theme.colorScheme.onSecondaryContainer,
            ),
          ],
        ),
      ),
    );
  }
}
