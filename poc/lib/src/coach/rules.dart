import 'dart:math' as math;

import '../analysis/models.dart';
import '../core/geometry.dart';
import '../sensors/attitude.dart';
import 'verdict.dart';

const double _horizonDeadZoneDeg = 1.0;
const double _horizonFullDeg = 10.0;

/// Beyond this pitch the phone is pointing far enough up or down that roll
/// stops describing anything the user can act on.
const double _horizonPitchLimitDeg = 60.0;

const double _thirdsNear = 0.04;
const double _thirdsFar = 0.18;
const double _thirdsMaxSubjectArea = 0.40;

const double _sizeMin = 0.12;
const double _sizeMax = 0.55;

/// Roll is positive counter-clockwise, meaning the top of the phone has tilted
/// to the left, so the correction is a clockwise rotation — "tilt right".
RuleVerdict horizonLevelRule(DeviceAttitude attitude) {
  if (!attitude.hasData) {
    return const RuleVerdict.abstain(RuleId.horizonLevel);
  }
  if (attitude.pitchDegrees.abs() > _horizonPitchLimitDeg) {
    return const RuleVerdict.abstain(RuleId.horizonLevel);
  }

  final rollDeg = attitude.rollDegrees;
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
