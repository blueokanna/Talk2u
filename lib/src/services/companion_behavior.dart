import 'package:talk2u/l10n/generated/app_localizations.dart';
import 'package:talk2u/src/lexicon/companion_lexicon.dart';
import 'package:talk2u/src/services/camera_observation_service.dart';

export 'package:talk2u/src/lexicon/companion_lexicon.dart'
    show CompanionPerformance, performanceRequest;

enum AvatarTouch { head, body, chest, pelvis, hand, leg, foot }

enum CompanionSignal { arrival, smile, closer, dim, concern }

/// Latch sustained changes. A missed detection between frames is common on a
/// moving phone and should never turn into a second greeting.
class CompanionAttention {
  int? _firstSeen, _absentSince, _lastReaction;
  bool _present = false, _smiling = false, _near = false, _dark = false;
  bool _concerned = false;
  CompanionSignal? _candidate;
  int _candidateSince = 0;
  int? _lastSample;

  CompanionSignal? observe(CameraObservationState state) {
    if (!state.isObserving || state.faceCount > 1) {
      _firstSeen = _absentSince = _lastReaction = null;
      _present = _near = _smiling = _dark = _concerned = false;
      _candidate = null;
      _lastSample = null;
      return null;
    }
    final now = state.timestampMillis;
    final last = _lastSample;
    if (last != null && now <= last) return null;
    if (last != null && now - last > 2000) {
      _candidate = null;
      _firstSeen = null;
    }
    _lastSample = now;
    final face = state.primaryFace;
    final light = state.luma;
    if (light != null && light > .23) _dark = false;
    CompanionSignal? signal;
    if (face == null) {
      _firstSeen = null;
      _absentSince ??= now;
      if (now - _absentSince! >= 2400) {
        _present = _near = _smiling = _concerned = false;
      }
    } else {
      _absentSince = null;
      _firstSeen ??= now;
      if (face.smile != null && face.smile! < .45) _smiling = false;
      if (face.sadness != null && face.sadness! < .45) _concerned = false;
      if ((face.area ?? 0) < .16) _near = false;
      if (!_present) {
        if (now - _firstSeen! >= 500) signal = CompanionSignal.arrival;
      } else if (!_smiling && (face.smile ?? 0) >= .82) {
        signal = CompanionSignal.smile;
      } else if (!_concerned && (face.sadness ?? 0) >= .85) {
        signal = CompanionSignal.concern;
      } else if (!_near && (face.area ?? 0) >= .25) {
        signal = CompanionSignal.closer;
      }
    }
    if (signal == null && !_dark && light != null && light <= .13) {
      signal = CompanionSignal.dim;
    }
    if (signal != _candidate) {
      _candidate = signal;
      _candidateSince = now;
    }
    if (signal == null ||
        (signal != CompanionSignal.arrival &&
            now - _candidateSince <
                (signal == CompanionSignal.concern ? 1800 : 500))) {
      return null;
    }
    switch (signal) {
      case CompanionSignal.arrival:
        _present = true;
        _near = (face?.area ?? 0) >= .25;
      case CompanionSignal.smile:
        _smiling = true;
      case CompanionSignal.concern:
        _concerned = true;
      case CompanionSignal.closer:
        _near = true;
      case CompanionSignal.dim:
        _dark = true;
    }
    _candidate = null;
    // Keep a smile that follows a greeting visible, but rate-limit repeated
    // transitions caused by exposure and detector jitter.
    if (_lastReaction != null &&
        now - _lastReaction! < 1400 &&
        signal != CompanionSignal.smile) {
      return null;
    }
    _lastReaction = now;
    return signal;
  }
}

typedef CompanionReaction = ({String cue, String line});

String? companionFeeling(
  AppLocalizations strings,
  String recent,
  String? persona,
) {
  final quiet = gentlePersona.hasMatch(persona ?? '');
  if (mentionsFatigue.hasMatch(recent)) {
    return quiet ? strings.companionRestQuiet : strings.companionRest;
  }
  if (sharesSuccess.hasMatch(recent)) {
    return quiet ? strings.companionCelebrateQuiet : strings.companionCelebrate;
  }
  return null;
}

String companionOpening(
  AppLocalizations strings, {
  String? persona,
  String? song,
  bool smile = false,
  String? previous,
  String? lastUserLine,
  String? greeting,
}) {
  final recent = lastUserLine ?? '';
  final topic =
      companionFeeling(strings, recent, persona) ??
      switch ((song, smile, persona)) {
        (final title?, _, _) => strings.companionAskSong(title),
        (_, true, _) => strings.companionAskSmile,
        _ when recent.isEmpty && greeting?.trim().isNotEmpty == true =>
          greeting!.trim(),
        (_, _, null) => strings.companionAskMusic,
        (_, _, final card?) when gentlePersona.hasMatch(card) =>
          strings.companionAskQuiet,
        _ => strings.companionAskDay,
      };
  if (topic != previous) return topic;
  return topic == strings.companionAskDay
      ? strings.companionAskQuiet
      : strings.companionAskDay;
}

class TouchResponses {
  int _sensitiveCount = 0, _headCount = 0, _bodyCount = 0;
  int? _lastTouch;
  final _limbTouches = <AvatarTouch, int>{};

  CompanionReaction? react(
    AvatarTouch area, {
    required String persona,
    required AppLocalizations strings,
    required int now,
  }) {
    if (_lastTouch != null && now - _lastTouch! < 1500) return null;
    _lastTouch = now;
    final gentle = gentlePersona.hasMatch(persona);
    if (area == AvatarTouch.hand ||
        area == AvatarTouch.leg ||
        area == AvatarTouch.foot) {
      final count = _limbTouches.update(area, (n) => n + 1, ifAbsent: () => 0);
      return switch ((area, count.isEven)) {
        (AvatarTouch.hand, true) => (cue: 'wave', line: strings.handTouchOne),
        (AvatarTouch.hand, false) => (cue: 'hug', line: strings.handTouchTwo),
        (AvatarTouch.leg, true) => (
          cue: 'thinkingSoft',
          line: strings.legTouchOne,
        ),
        (AvatarTouch.leg, false) => (cue: 'dance', line: strings.legTouchTwo),
        (_, true) => (cue: 'playful', line: strings.footTouchOne),
        _ => (cue: 'dance', line: strings.footTouchTwo),
      };
    }
    if (area == AvatarTouch.head) {
      final again = (_headCount++).isOdd;
      return (
        cue: again ? 'nod' : 'happySoft',
        line: again ? strings.touchListening : strings.touchHair,
      );
    }
    if (area == AvatarTouch.body) {
      final again = (_bodyCount++).isOdd;
      return (
        cue: again ? 'wave' : 'listening',
        line: again ? strings.touchHere : strings.touchHello,
      );
    }
    final again = (_sensitiveCount++).isOdd;
    if (area == AvatarTouch.pelvis) {
      return (
        cue: again ? 'angrySoft' : 'shySoft',
        line: gentle ? strings.touchStepBackGentle : strings.touchStepBackBlunt,
      );
    }
    return (
      cue: again ? 'shySoft' : 'shy',
      line: gentle
          ? (again ? strings.touchGentleRepeat : strings.touchGentle)
          : (again ? strings.touchBluntRepeat : strings.touchBlunt),
    );
  }
}
