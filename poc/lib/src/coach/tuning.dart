/// Every constant the coach depends on, in one mutable place.
///
/// There is no ground truth for these values, so they have to be adjustable on
/// a real device in a real room. The debug tuning sheet edits this object live.
class CoachTuning {
  int entryFrames = 5;
  int exitFrames = 5;
  int minDwellMs = 1500;
  int postSatisfyGapMs = 800;

  /// How much more urgent a rival tip must be before it displaces the tip on
  /// screen. Without a margin, two rules of similar priority swap endlessly.
  double swapMargin = 1.4;

  /// Minimum priority before a verdict is worth saying out loud.
  double showThreshold = 0.15;

  /// Below this the displayed tip counts as satisfied.
  double satisfiedThreshold = 0.10;

  double scoreSmoothing = 0.25;
  double shutterGlowScore = 78;

  /// Analysis cadence. Frames arriving inside this interval are dropped.
  int targetAnalysisFps = 8;

  int get frameIntervalMs => (1000 / targetAnalysisFps).round();

  void resetToDefaults() {
    entryFrames = 5;
    exitFrames = 5;
    minDwellMs = 1500;
    postSatisfyGapMs = 800;
    swapMargin = 1.4;
    showThreshold = 0.15;
    satisfiedThreshold = 0.10;
    scoreSmoothing = 0.25;
    shutterGlowScore = 78;
    targetAnalysisFps = 8;
  }
}
