/// Every constant the coach depends on, in one mutable place.
///
/// There is no ground truth for these values, so they have to be adjustable on
/// a real device in a real room. The debug tuning sheet edits this object live.
class CoachTuning {
  /// How long a candidate must keep winning before it is shown.
  ///
  /// Expressed in time rather than frames: measured analysis rates ranged from
  /// 4.4 to 8 fps depending on resolution and scene, so a fixed frame count
  /// meant the hold varied between 0.6 and 1.4 seconds without anyone asking
  /// for that.
  int entryHoldMs = 600;

  /// How long a shown tip must stay satisfied before it clears.
  int exitHoldMs = 600;

  int minDwellMs = 1500;
  int postSatisfyGapMs = 800;

  /// How much more urgent a rival tip must be before it displaces the tip on
  /// screen. Without a margin, two rules of similar priority swap endlessly.
  double swapMargin = 1.4;

  /// Minimum priority before a verdict is worth saying out loud.
  ///
  /// Raised from 0.15: at that level the coach spoke about compositions that
  /// were already acceptable, so it was almost never quiet. A tip the user
  /// could reasonably ignore should not be shown at all.
  double showThreshold = 0.28;

  /// Below this the displayed tip counts as satisfied. Deliberately well under
  /// [showThreshold]: equal values let a rule hover on the boundary and flicker.
  double satisfiedThreshold = 0.08;

  double scoreSmoothing = 0.25;
  double shutterGlowScore = 78;

  /// Analysis cadence. Frames arriving inside this interval are dropped.
  int targetAnalysisFps = 8;

  /// Run face detection on one in every N analysed frames.
  ///
  /// Face detection measured 133-146ms at p50 against 13-14ms for object
  /// detection, so it alone decides whether the frame budget is met. Faces move
  /// slowly enough to reuse for a few hundred milliseconds.
  int faceDetectionInterval = 2;

  int get frameIntervalMs => (1000 / targetAnalysisFps).round();

  void resetToDefaults() {
    entryHoldMs = 600;
    exitHoldMs = 600;
    minDwellMs = 1500;
    postSatisfyGapMs = 800;
    swapMargin = 1.4;
    showThreshold = 0.15;
    satisfiedThreshold = 0.08;
    scoreSmoothing = 0.25;
    shutterGlowScore = 78;
    targetAnalysisFps = 8;
    faceDetectionInterval = 2;
  }
}
