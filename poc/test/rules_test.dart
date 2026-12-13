import 'package:flutter_test/flutter_test.dart';
import 'package:perfectframe_poc/src/analysis/models.dart';
import 'package:perfectframe_poc/src/coach/rules.dart';
import 'package:perfectframe_poc/src/coach/verdict.dart';
import 'package:perfectframe_poc/src/core/geometry.dart';
import 'package:perfectframe_poc/src/sensors/attitude.dart';

DeviceAttitude attitude({double roll = 0, double pitch = 0}) => DeviceAttitude(
  rollRad: degToRad(roll),
  pitchRad: degToRad(pitch),
  shakeEnergy: 0,
  hasData: true,
);

Subject subjectAt(NormRect box, {double confidence = 1.0}) =>
    Subject(bbox: box, confidence: confidence, source: SubjectSource.detector);

void main() {
  group('horizon level', () {
    test('abstains without sensor data', () {
      expect(horizonLevelRule(DeviceAttitude.zero).isAbstaining, isTrue);
    });

    test('is silent inside the dead zone', () {
      expect(horizonLevelRule(attitude(roll: 0.5)).severity, 0);
    });

    test('positive roll means the top tilted left, so correct to the right', () {
      // Derived from roll = atan2(ax, ay): positive is counter-clockwise, which
      // puts the top of the phone to the left, so the fix is clockwise.
      final verdict = horizonLevelRule(attitude(roll: 6));
      expect(verdict.tip, 'Tilt right 6°');
      expect(verdict.fix, FixDirection.rotateCw);
    });

    test('negative roll corrects to the left', () {
      final verdict = horizonLevelRule(attitude(roll: -6));
      expect(verdict.tip, 'Tilt left 6°');
      expect(verdict.fix, FixDirection.rotateCcw);
    });

    test('severity grows with tilt and saturates', () {
      final small = horizonLevelRule(attitude(roll: 3)).severity;
      final large = horizonLevelRule(attitude(roll: 9)).severity;
      expect(large, greaterThan(small));
      expect(horizonLevelRule(attitude(roll: 45)).severity, 1.0);
    });

    test('abstains when the phone points too far down for roll to mean '
        'anything', () {
      expect(
        horizonLevelRule(attitude(roll: 20, pitch: -85)).isAbstaining,
        isTrue,
      );
      expect(
        horizonLevelRule(attitude(roll: 20, pitch: 85)).isAbstaining,
        isTrue,
      );
      expect(
        horizonLevelRule(attitude(roll: 20, pitch: -30)).isAbstaining,
        isFalse,
      );
    });
  });

  group('thirds', () {
    test('abstains without a subject', () {
      expect(thirdsRule(null).isAbstaining, isTrue);
    });

    test('abstains on a close-up, where thirds is meaningless', () {
      final verdict = thirdsRule(subjectAt(const NormRect(0.1, 0.1, 0.9, 0.9)));
      expect(verdict.isAbstaining, isTrue);
    });

    test('is satisfied on a third intersection', () {
      final verdict = thirdsRule(
        subjectAt(const NormRect(0.28, 0.28, 0.39, 0.39)),
      );
      expect(verdict.severity, 0);
    });

    test('a centred subject is nudged toward the nearest intersection', () {
      final verdict = thirdsRule(
        subjectAt(const NormRect(0.47, 0.47, 0.53, 0.53)),
      );
      expect(verdict.severity, greaterThan(0));
      expect(verdict.fix, isNotNull);
    });

    test('a subject left of the nearest intersection is panned right', () {
      final verdict = thirdsRule(
        subjectAt(const NormRect(0.02, 0.30, 0.10, 0.38)),
      );
      expect(verdict.fix, FixDirection.panRight);
    });

    test('confidence is inherited from the subject', () {
      final verdict = thirdsRule(
        subjectAt(const NormRect(0.47, 0.47, 0.53, 0.53), confidence: 0.4),
      );
      expect(verdict.confidence, 0.4);
    });
  });

  group('subject size', () {
    test('abstains without a subject', () {
      expect(subjectSizeRule(null).isAbstaining, isTrue);
    });

    test('a tiny subject is told to step closer', () {
      final verdict = subjectSizeRule(
        subjectAt(const NormRect(0.48, 0.48, 0.52, 0.52)),
      );
      expect(verdict.tip, 'Step closer');
      expect(verdict.severity, greaterThan(0.5));
    });

    test('an oversized subject is told to step back', () {
      final verdict = subjectSizeRule(
        subjectAt(const NormRect(0.02, 0.02, 0.98, 0.98)),
      );
      expect(verdict.tip, 'Step back');
    });

    test('is satisfied inside the ideal band', () {
      final verdict = subjectSizeRule(
        subjectAt(const NormRect(0.25, 0.25, 0.75, 0.75)),
      );
      expect(verdict.severity, 0);
    });
  });

  group('composition score', () {
    test('abstaining rules are excluded from the weighted mean', () {
      final score = compositionScore([
        const RuleVerdict(
          id: RuleId.horizonLevel,
          severity: 0,
          confidence: 1,
          tip: '',
        ),
        const RuleVerdict.abstain(RuleId.thirds),
        const RuleVerdict.abstain(RuleId.subjectSize),
      ]);
      expect(score, 100);
    });

    test('returns zero when nothing has an opinion', () {
      expect(
        compositionScore(const [
          RuleVerdict.abstain(RuleId.horizonLevel),
          RuleVerdict.abstain(RuleId.thirds),
          RuleVerdict.abstain(RuleId.subjectSize),
        ]),
        0,
      );
    });

    test('a violated heavy rule costs more than a violated light one', () {
      final heavy = compositionScore([
        const RuleVerdict(
          id: RuleId.horizonLevel,
          severity: 1,
          confidence: 1,
          tip: '',
        ),
        const RuleVerdict(
          id: RuleId.thirds,
          severity: 0,
          confidence: 1,
          tip: '',
        ),
      ]);
      final light = compositionScore([
        const RuleVerdict(
          id: RuleId.horizonLevel,
          severity: 0,
          confidence: 1,
          tip: '',
        ),
        const RuleVerdict(
          id: RuleId.thirds,
          severity: 1,
          confidence: 1,
          tip: '',
        ),
      ]);
      expect(heavy, lessThan(light));
    });
  });
}
