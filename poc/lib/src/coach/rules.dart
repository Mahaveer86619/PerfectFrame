import 'dart:math' as math;

import '../analysis/models.dart';
import '../core/geometry.dart';
import '../sensors/attitude.dart';
import 'verdict.dart';

/// Handheld roll wanders by two to three degrees even when the user is holding
/// still — measured mean |roll| was 2.4 degrees across a two minute session. A
/// one degree dead zone put the rule permanently on its own display threshold,
/// which was the single largest source of tip churn.
const double _horizonDeadZoneDeg = 3.0;
const double _horizonFullDeg = 12.0;

/// Beyond this pitch the phone is pointing far enough up or down that roll
/// stops describing anything the user can act on.
const double _horizonPitchLimitDeg = 60.0;

// The bands below are deliberately generous. The rules exist to point the user
// in a direction, not to hold out for a composition that satisfies a formula:
// earlier values were tight enough that a reasonable shot almost never read as
// good, which makes the coach feel like it is never happy and trains people to
// ignore it. Anything inside these bands is "fine, carry on".
const double _thirdsNear = 0.10;
const double _thirdsFar = 0.30;
const double _thirdsMaxSubjectArea = 0.45;

const double _sizeMin = 0.07;
const double _sizeMax = 0.70;

/// How far the device is from the nearest upright orientation, in degrees.
///
/// Raw roll is measured against portrait, so a phone held level in landscape
/// reads as 90 degrees and the rule would demand a 90 degree correction for a
/// perfectly level shot. Folding into the nearest quadrant makes the rule mean
/// "how far from square", which is what a level indicator is for and what every
/// phone camera does.
double horizonErrorDegrees(double rollDegrees) =>
    rollDegrees - (rollDegrees / 90.0).roundToDouble() * 90.0;

/// Roll is positive counter-clockwise, meaning the top of the phone has tilted
/// to the left, so the correction is a clockwise rotation — "tilt right".
RuleVerdict horizonLevelRule(DeviceAttitude attitude) {
  if (!attitude.hasData) {
    return const RuleVerdict.abstain(RuleId.horizonLevel);
  }
  if (attitude.pitchDegrees.abs() > _horizonPitchLimitDeg) {
    return const RuleVerdict.abstain(RuleId.horizonLevel);
  }

  final rollDeg = horizonErrorDegrees(attitude.rollDegrees);
  final magnitude = rollDeg.abs();
  final severity = sstep(_horizonDeadZoneDeg, _horizonFullDeg, magnitude);

  if (severity <= 0) {
    return const RuleVerdict(
      id: RuleId.horizonLevel,
      severity: 0,
      confidence: 1,
      tip: 'Level',
    );
  }

  final rounded = magnitude.round();
  return RuleVerdict(
    id: RuleId.horizonLevel,
    severity: severity,
    confidence: 1,
    tip: rollDeg > 0 ? 'Tilt right $rounded°' : 'Tilt left $rounded°',
    fix: rollDeg > 0 ? FixDirection.rotateCw : FixDirection.rotateCcw,
  );
}

RuleVerdict thirdsRule(Subject? subject) {
  if (subject == null) return const RuleVerdict.abstain(RuleId.thirds);
  if (subject.area > _thirdsMaxSubjectArea) {
    return const RuleVerdict.abstain(RuleId.thirds);
  }

  final centre = subject.bbox.center;
  var nearest = kThirdIntersections.first;
  var nearestDistance = double.infinity;
  for (final intersection in kThirdIntersections) {
    final d = centre.distanceTo(intersection);
    if (d < nearestDistance) {
      nearestDistance = d;
      nearest = intersection;
    }
  }

  final severity = sstep(
    _thirdsNear,
    _thirdsFar,
    nearestDistance / kNormDiagonal,
  );
  if (severity <= 0) {
    return RuleVerdict(
      id: RuleId.thirds,
      severity: 0,
      confidence: subject.confidence,
      tip: 'Framing looks good',
    );
  }

  final dx = nearest.x - centre.x;
  final dy = nearest.y - centre.y;
  final FixDirection fix;
  final String tip;
  if (dx.abs() >= dy.abs()) {
    fix = dx > 0 ? FixDirection.panRight : FixDirection.panLeft;
    tip = dx > 0 ? 'Pan right a little' : 'Pan left a little';
  } else {
    fix = dy > 0 ? FixDirection.tiltDown : FixDirection.tiltUp;
    tip = dy > 0 ? 'Tilt down a little' : 'Tilt up a little';
  }

  return RuleVerdict(
    id: RuleId.thirds,
    severity: severity,
    confidence: subject.confidence,
    tip: tip,
    fix: fix,
  );
}

RuleVerdict subjectSizeRule(Subject? subject) {
  if (subject == null) return const RuleVerdict.abstain(RuleId.subjectSize);

  final area = subject.area;
  if (area < _sizeMin) {
    return RuleVerdict(
      id: RuleId.subjectSize,
      severity: saturate((_sizeMin - area) / _sizeMin),
      confidence: subject.confidence,
      tip: 'Step closer',
      fix: FixDirection.stepCloser,
    );
  }
  if (area > _sizeMax) {
    return RuleVerdict(
      id: RuleId.subjectSize,
      severity: saturate((area - _sizeMax) / (1.0 - _sizeMax)),
      confidence: subject.confidence,
      tip: 'Step back',
      fix: FixDirection.stepBack,
    );
  }
  return RuleVerdict(
    id: RuleId.subjectSize,
    severity: 0,
    confidence: subject.confidence,
    tip: 'Good distance',
  );
}

List<RuleVerdict> evaluateRules({
  required FrameAnalysis? analysis,
  required DeviceAttitude attitude,
}) {
  final subject = analysis?.subject;
  return [
    horizonLevelRule(attitude),
    thirdsRule(subject),
    subjectSizeRule(subject),
  ];
}

/// Weighted mean over the rules that expressed an opinion, scaled to 0..100.
double compositionScore(List<RuleVerdict> verdicts) {
  var weighted = 0.0;
  var total = 0.0;
  for (final v in verdicts) {
    if (v.isAbstaining) continue;
    weighted += v.weight * (1 - v.severity * v.confidence);
    total += v.weight;
  }
  if (total <= 0) return 0;
  return 100 * math.max(0.0, weighted / total);
}
