import 'package:flutter_test/flutter_test.dart';
import 'package:talk2u/src/services/turn_taking.dart';

void main() {
  group('ReferenceAnchoredEchoGate', () {
    test('treats playback leakage as echo, never as barge-in', () {
      final gate = ReferenceAnchoredEchoGate();

      TurnTakingDecision? last;
      for (var frame = 0; frame < 60; frame++) {
        last = gate
            .evaluate(
              observedRms: 0.30,
              referenceAmplitude: 0.95,
              playbackActive: true,
            )
            .decision;
      }

      expect(last, isNot(TurnTakingDecision.bargeIn));
    });

    test('detects double talk above the residual echo floor', () {
      final gate = ReferenceAnchoredEchoGate();

      TurnTakingSnapshot? snapshot;
      for (var frame = 0; frame < 20; frame++) {
        snapshot = gate.evaluate(
          observedRms: 0.42,
          referenceAmplitude: 0.2,
          playbackActive: true,
        );
      }

      expect(snapshot!.decision, TurnTakingDecision.bargeIn);
      expect(snapshot.voicedMilliseconds, greaterThanOrEqualTo(140));
    });

    test('hardware cancellation tightens the leak estimate', () {
      final gate = ReferenceAnchoredEchoGate()
        ..bindHardwareEchoCancellation(true);
      final withoutCanceller = ReferenceAnchoredEchoGate();

      final cancelled = gate.evaluate(
        observedRms: 0.02,
        referenceAmplitude: 1,
        playbackActive: true,
      );
      final raw = withoutCanceller.evaluate(
        observedRms: 0.02,
        referenceAmplitude: 1,
        playbackActive: true,
      );

      expect(cancelled.threshold, lessThan(raw.threshold));
    });

    test('separated short bursts do not accumulate into interruption', () {
      final gate = ReferenceAnchoredEchoGate();
      for (var burst = 0; burst < 10; burst++) {
        for (var frame = 0; frame < 4; frame++) {
          expect(
            gate
                .evaluate(
                  observedRms: 0.4,
                  referenceAmplitude: 0,
                  playbackActive: false,
                )
                .decision,
            isNot(TurnTakingDecision.bargeIn),
          );
        }
        gate.evaluate(
          observedRms: 0,
          referenceAmplitude: 0,
          playbackActive: false,
        );
      }
      expect(gate.last.voicedMilliseconds, 0);
    });

    test('a quiet command above calibrated AEC leakage can interrupt', () {
      final gate = ReferenceAnchoredEchoGate()
        ..bindHardwareEchoCancellation(true);
      TurnTakingSnapshot frame(double rms) => gate.evaluate(
        observedRms: rms,
        referenceAmplitude: .23,
        playbackActive: true,
      );
      for (var i = 0; i < 75; i++) {
        expect(
          frame(i % 6 == 0 ? .021 : .005).decision,
          isNot(TurnTakingDecision.bargeIn),
        );
      }
      for (final rms in [.033, .031, .035, .015, .032, .034, .031]) {
        expect(frame(rms).decision, isNot(TurnTakingDecision.bargeIn));
      }
      expect(frame(.033).decision, TurnTakingDecision.bargeIn);
    });

    test('silence keeps the noise floor low and stays quiet', () {
      final gate = ReferenceAnchoredEchoGate();
      TurnTakingSnapshot? snapshot;
      for (var frame = 0; frame < 40; frame++) {
        snapshot = gate.evaluate(
          observedRms: 0.003,
          referenceAmplitude: 0,
          playbackActive: false,
        );
      }
      expect(snapshot!.decision, TurnTakingDecision.quiet);
      expect(gate.last.threshold, lessThan(0.05));
    });
  });

  group('SelfEchoTranscriptFilter', () {
    test('delayed decode follows capture time across two spoken chunks', () {
      var now = DateTime(2026);
      final filter = SelfEchoTranscriptFilter(clock: () => now);
      final finish = filter.beginPlayback('我们准备出发');
      now = now.add(const Duration(seconds: 12));
      final start = now;
      finish();
      final finishNext = filter.beginPlayback('去海边散步');
      now = now.add(const Duration(seconds: 1));
      final end = now;
      finishNext();
      now = now.add(const Duration(seconds: 20));
      expect(
        filter.isSelfEcho('准备出发去海边', captureStart: start, captureEnd: end),
        isTrue,
      );
      expect(
        filter.isSelfEcho('出发', captureStart: start, captureEnd: end),
        isTrue,
      );
      expect(
        filter.isSelfEcho('出发', captureStart: now, captureEnd: now),
        isFalse,
      );
    });
    test('rejects the recognizer echoing the agent own sentence', () {
      final filter = SelfEchoTranscriptFilter()
        ..rememberSpoken('今天外面下着小雨，我们改天再去海边吧。');

      expect(filter.isSelfEcho('今天外面下着小雨，我们改天再去海边吧'), isTrue);
      // A truncated capture of our own line is still self echo.
      expect(filter.isSelfEcho('今天外面下着小雨'), isTrue);
    });

    test('accepts an unrelated user utterance', () {
      final filter = SelfEchoTranscriptFilter()
        ..rememberSpoken('今天外面下着小雨，我们改天再去海边吧。');

      expect(filter.isSelfEcho('帮我把明天的会议推迟到下午三点'), isFalse);
    });

    test('ignores very short fragments to avoid dropping real answers', () {
      final filter = SelfEchoTranscriptFilter()..rememberSpoken('好的');
      expect(filter.isSelfEcho('好的'), isFalse);
    });

    test('expired history no longer suppresses speech', () {
      var now = DateTime(2026, 1, 1, 12);
      final filter = SelfEchoTranscriptFilter(clock: () => now)
        ..rememberSpoken('这是一段会被遗忘的语音内容');

      now = now.add(const Duration(seconds: 30));

      expect(filter.isSelfEcho('这是一段会被遗忘的语音内容'), isFalse);
    });
  });
}
