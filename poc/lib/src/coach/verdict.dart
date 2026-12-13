enum RuleId { horizonLevel, thirds, subjectSize }

enum FixDirection {
  panLeft,
  panRight,
  tiltUp,
  tiltDown,
  stepCloser,
  stepBack,
  rotateCw,
  rotateCcw,
}

/// Rule weights from the design docs. The PoC implements three of the fourteen
/// rules; the weights are kept at their documented values so the score means
/// the same thing it will later.
const Map<RuleId, double> kRuleWeights = {
  RuleId.horizonLevel: 1.0,
  RuleId.subjectSize: 0.9,
  RuleId.thirds: 0.7,
};

const Map<RuleId, String> kRuleNames = {
  RuleId.horizonLevel: 'horizon',
  RuleId.thirds: 'thirds',
  RuleId.subjectSize: 'size',
};

class RuleVerdict {
  const RuleVerdict({
    required this.id,
    required this.severity,
    required this.confidence,
    required this.tip,
    this.fix,
  });

  /// A rule with no opinion on this frame. Abstaining rules are excluded from
  /// the score entirely rather than counted as satisfied.
  const RuleVerdict.abstain(this.id)
    : severity = 0,
      confidence = 0,
      tip = '',
      fix = null;

  final RuleId id;
  final double severity;
  final double confidence;
  final String tip;
  final FixDirection? fix;

  bool get isAbstaining => confidence <= 0;
  double get weight => kRuleWeights[id] ?? 0.5;
  double get priority => severity * confidence * weight;

  @override
  String toString() =>
      '${kRuleNames[id]} sev=${severity.toStringAsFixed(2)} '
      'conf=${confidence.toStringAsFixed(2)}';
}
