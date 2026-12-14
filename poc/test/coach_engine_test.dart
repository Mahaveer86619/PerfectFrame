import 'package:flutter_test/flutter_test.dart';
import 'package:perfectframe_poc/src/analysis/models.dart';
import 'package:perfectframe_poc/src/coach/coach_engine.dart';
import 'package:perfectframe_poc/src/coach/verdict.dart';
import 'package:perfectframe_poc/src/core/geometry.dart';
import 'package:perfectframe_poc/src/sensors/attitude.dart';

/// Replays a frame sequence through the engine, which is the only practical
/// way to tune constants that have no ground truth.
class _Replay {
  _Replay({CoachEngine? engine}) : engine = engine ?? CoachEngine();

  final CoachEngine engine;
  Duration _now = Duration.zero;
  final List<String?> tips = [];

  CoachState step({
    FrameAnalysis? analysis,
    DeviceAttitude attitude = DeviceAttitude.zero,
    int advanceMs = 125,
  }) {
    _now += Duration(milliseconds: advanceMs);
    final state = engine.update(
      analysis: analysis,
      attitude: attitude,
      now: _now,
    );
    tips.add(state.tip?.tip);
    return state;
  }

  int get tipChanges {
    var changes = 0;
    for (var i = 1; i < tips.length; i++) {
      if (tips[i] != tips[i - 1]) changes++;
    }
    return changes;
  }
}

DeviceAttitude tilted(double rollDegrees) => DeviceAttitude(
  rollRad: degToRad(rollDegrees),
  pitchRad: 0,
  shakeEnergy: 0,
  hasData: true,
);

FrameAnalysis analysisWith(NormRect box, {double confidence = 1.0}) =>
    FrameAnalysis(
      frameId: 0,
      timestamp: Duration.zero,
      objects: const [],
      faces: const [],
      analysisDuration: Duration.zero,
      subject: Subject(
        bbox: box,
        confidence: confidence,
        source: SubjectSource.detector,
      ),
    );

void main() {
  group('entry hysteresis', () {
    test('stays silent until a tip has held for entryHoldMs', () {
      final replay = _Replay();
      final attitude = tilted(20);

      // 400ms is inside the 600ms hold, so nothing should be shown yet.
      for (var i = 0; i < 4; i++) {
        final state = replay.step(attitude: attitude, advanceMs: 100);
        expect(state.tip, isNull, reason: 'at ${(i + 1) * 100}ms');
      }
      final state = replay.step(attitude: attitude, advanceMs: 300);
      expect(state.tip, isNotNull);
      expect(state.tip!.id, RuleId.horizonLevel);
    });

    test('the hold is a duration, so it does not depend on frame rate', () {
      // The same 900ms of a steady violation, delivered at 4fps and at 12fps.
      for (final interval in [250, 83]) {
        final replay = _Replay();
        var elapsed = 0;
        while (elapsed < 900) {
          replay.step(attitude: tilted(20), advanceMs: interval);
          elapsed += interval;
        }
        expect(
          replay.engine.displayedTip,
          isNotNull,
          reason: 'should have shown a tip at ${1000 ~/ interval}fps',
        );
      }
    });

    test('a violation that does not persist is never shown', () {
      final replay = _Replay();
      for (var i = 0; i < 20; i++) {
        // Alternating frames never build a streak.
        replay.step(attitude: tilted(i.isEven ? 12 : 0));
      }
      expect(replay.tips.every((t) => t == null), isTrue);
    });
  });

  group('exit hysteresis', () {
    test('a satisfied tip clears and fires justSatisfied exactly once', () {
      final replay = _Replay();
      for (var i = 0; i < 6; i++) {
        replay.step(attitude: tilted(12));
      }
      expect(replay.engine.displayedTip, isNotNull);

      var satisfiedCount = 0;
      for (var i = 0; i < 8; i++) {
        final state = replay.step(attitude: tilted(0));
        if (state.justSatisfied) satisfiedCount++;
      }
      expect(satisfiedCount, 1);
      expect(replay.engine.displayedTip, isNull);
    });

    test('post-satisfy gap keeps the next tip from chaining immediately', () {
      final tuning = CoachEngine().tuning
        ..entryHoldMs = 250
        ..exitHoldMs = 250
        ..postSatisfyGapMs = 1000;
      final replay = _Replay(engine: CoachEngine(tuning: tuning));

      for (var i = 0; i < 4; i++) {
        replay.step(attitude: tilted(12));
      }
      expect(replay.engine.displayedTip, isNotNull);

      for (var i = 0; i < 3; i++) {
        replay.step(attitude: tilted(0));
      }
      expect(replay.engine.displayedTip, isNull);

      // A new violation inside the gap must not be displayed yet.
      final inGap = replay.step(attitude: tilted(15), advanceMs: 100);
      expect(inGap.tip, isNull);
    });
  });

  group('tip stability', () {
    test('a steady scene produces very few tip changes', () {
      final replay = _Replay();
      // Two minutes at 8fps with a mildly tilted camera and a small subject.
      for (var i = 0; i < 960; i++) {
        replay.step(
          analysis: analysisWith(const NormRect(0.46, 0.46, 0.54, 0.54)),
          attitude: tilted(7),
        );
      }
      expect(
        replay.tipChanges,
        lessThanOrEqualTo(12),
        reason: 'PoC success criterion Q3: <= ~12 tip changes in 2 minutes',
      );
    });

    test('rules of similar priority do not trade places', () {
      final replay = _Replay();
      // Horizon and size are both violated, at close to equal priority.
      for (var i = 0; i < 400; i++) {
        replay.step(
          analysis: analysisWith(const NormRect(0.3, 0.3, 0.36, 0.36)),
          attitude: tilted(6),
        );
      }
      final distinct = replay.tips.whereType<String>().toSet();
      expect(distinct.length, lessThanOrEqualTo(2));
      expect(replay.tipChanges, lessThanOrEqualTo(4));
    });
  });

  group('scene change', () {
    test('flushes hysteresis when the subject jumps away', () {
      final replay = _Replay();
      for (var i = 0; i < 8; i++) {
        replay.step(
          analysis: analysisWith(const NormRect(0.05, 0.05, 0.11, 0.11)),
          attitude: tilted(0),
        );
      }
      expect(replay.engine.displayedTip, isNotNull);

      for (var i = 0; i < 3; i++) {
        replay.step(
          analysis: analysisWith(const NormRect(0.80, 0.80, 0.98, 0.98)),
          attitude: tilted(0),
        );
      }
      expect(replay.engine.displayedTip, isNull);
    });
  });

  group('score', () {
    // Centred on the upper-left third intersection, and sized inside the ideal
    // band so that thirds, size and horizon are all satisfied at once.
    const wellFramed = NormRect(0.1433, 0.1433, 0.5233, 0.5233);

    test('is 100 when every rule is satisfied', () {
      final replay = _Replay();
      late CoachState state;
      for (var i = 0; i < 40; i++) {
        state = replay.step(
          analysis: analysisWith(wellFramed),
          attitude: tilted(0),
        );
      }
      expect(state.score, closeTo(100, 1.0));
    });

    test('drops when a heavily weighted rule is violated', () {
      final replay = _Replay();
      late CoachState state;
      for (var i = 0; i < 40; i++) {
        state = replay.step(
          analysis: analysisWith(wellFramed),
          attitude: tilted(20),
        );
      }
      expect(state.score, lessThan(70));
    });

    test('ignores abstaining rules rather than counting them as satisfied', () {
      final replay = _Replay();
      late CoachState state;
      // No subject at all, camera level: only the horizon rule has an opinion.
      for (var i = 0; i < 40; i++) {
        state = replay.step(attitude: tilted(0));
      }
      expect(state.verdicts.where((v) => v.isAbstaining).length, 2);
      expect(state.score, closeTo(100, 0.5));
    });
  });
}
