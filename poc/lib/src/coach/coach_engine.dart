import '../analysis/models.dart';
import '../core/geometry.dart';
import '../sensors/attitude.dart';
import 'rules.dart';
import 'tuning.dart';
import 'verdict.dart';

class CoachState {
  const CoachState({
    required this.score,
    required this.verdicts,
    this.tip,
    this.justSatisfied = false,
  });

  static const CoachState initial = CoachState(score: 0, verdicts: []);

  /// Smoothed 0..100. The raw value jitters enough to make the ring vibrate.
  final double score;
  final List<RuleVerdict> verdicts;
  final RuleVerdict? tip;

  /// True on the single frame a displayed tip became satisfied. Drives the
  /// haptic tick and the green flash.
  final bool justSatisfied;

  bool get isSilent => tip == null;
}

/// Turns per-frame verdicts into the one thing worth saying.
///
/// Holds no Flutter, camera or wall-clock dependency so a recorded sequence of
/// frames can be replayed in a test and asserted on — the only practical way to
/// tune constants that have no ground truth.
class CoachEngine {
  CoachEngine({CoachTuning? tuning}) : tuning = tuning ?? CoachTuning();

  final CoachTuning tuning;

  RuleVerdict? _displayed;
  Duration _displayedSince = Duration.zero;
  Duration _gapUntil = Duration.zero;

  RuleId? _streakId;
  Duration? _streakSince;
  Duration? _satisfiedSince;

  RuleId? _swapId;
  Duration? _swapSince;

  NormRect? _lastSubjectBox;

  double _smoothedScore = 0;
  bool _scoreSeeded = false;

  RuleVerdict? get displayedTip => _displayed;

  void reset() {
    _displayed = null;
    _displayedSince = Duration.zero;
    _gapUntil = Duration.zero;
    _streakId = null;
    _streakSince = null;
    _satisfiedSince = null;
    _swapId = null;
    _swapSince = null;
    _lastSubjectBox = null;
    _smoothedScore = 0;
    _scoreSeeded = false;
  }

  CoachState update({
    required FrameAnalysis? analysis,
    required DeviceAttitude attitude,
    required Duration now,
  }) {
    final verdicts = evaluateRules(analysis: analysis, attitude: attitude);

    final raw = compositionScore(verdicts);
    if (!_scoreSeeded) {
      _smoothedScore = raw;
      _scoreSeeded = true;
    } else {
      _smoothedScore += (raw - _smoothedScore) * tuning.scoreSmoothing;
    }

    if (_detectSceneChange(analysis?.subject)) {
      _clearHysteresis();
    }

    RuleVerdict? candidate;
    for (final v in verdicts) {
      if (v.isAbstaining) continue;
      if (v.priority < tuning.showThreshold) continue;
      if (candidate == null || v.priority > candidate.priority) candidate = v;
    }

    var justSatisfied = false;
    final displayed = _displayed;

    if (displayed != null) {
      final current = _currentVerdictFor(displayed.id, verdicts);
      final effective = current == null
          ? 0.0
          : current.severity * current.confidence;

      if (effective < tuning.satisfiedThreshold) {
        _satisfiedSince ??= now;
      } else {
        _satisfiedSince = null;
      }

      final satisfiedSince = _satisfiedSince;
      if (satisfiedSince != null &&
          now - satisfiedSince >=
              Duration(milliseconds: tuning.exitHoldMs)) {
        justSatisfied = true;
        _displayed = null;
        _satisfiedSince = null;
        _swapId = null;
        _swapSince = null;
        _streakId = null;
        _streakSince = null;
        _gapUntil = now + Duration(milliseconds: tuning.postSatisfyGapMs);
      } else {
        _considerSwap(candidate, current, now);
      }
    } else if (now >= _gapUntil) {
      if (candidate != null) {
        if (_streakId != candidate.id) {
          _streakId = candidate.id;
          _streakSince = now;
        }
        final since = _streakSince ?? now;
        if (now - since >= Duration(milliseconds: tuning.entryHoldMs)) {
          _displayed = candidate;
          _displayedSince = now;
          _satisfiedSince = null;
          _streakId = null;
          _streakSince = null;
        }
      } else {
        _streakId = null;
        _streakSince = null;
      }
    }

    // Keep the displayed tip's text current as the user acts on it, so the
    // degrees in "tilt right 4" count down rather than freezing.
    final shown = _displayed == null
        ? null
        : _currentVerdictFor(_displayed!.id, verdicts) ?? _displayed;

    return CoachState(
      score: _smoothedScore,
      verdicts: verdicts,
      tip: shown,
      justSatisfied: justSatisfied,
    );
  }

  void _considerSwap(
    RuleVerdict? candidate,
    RuleVerdict? current,
    Duration now,
  ) {
    final displayed = _displayed;
    if (displayed == null || candidate == null) {
      _swapId = null;
      _swapSince = null;
      return;
    }
    if (candidate.id == displayed.id) {
      _swapId = null;
      _swapSince = null;
      return;
    }
    if (now - _displayedSince < Duration(milliseconds: tuning.minDwellMs)) {
      return;
    }

    final currentPriority = current?.priority ?? 0;
    if (candidate.priority <= currentPriority * tuning.swapMargin) {
      _swapId = null;
      _swapSince = null;
      return;
    }

    if (_swapId != candidate.id) {
      _swapId = candidate.id;
      _swapSince = now;
    }
    if (now - (_swapSince ?? now) >=
        Duration(milliseconds: tuning.entryHoldMs)) {
      _displayed = candidate;
      _displayedSince = now;
      _satisfiedSince = null;
      _swapId = null;
      _swapSince = null;
    }
  }

  /// A tip computed for a scene the user has turned away from is always wrong,
  /// so the hysteresis state is discarded rather than allowed to ride.
  ///
  /// One jump is enough. Waiting for several consecutive low-overlap frames
  /// would detect a flickering subject rather than a changed scene: after a
  /// clean jump the box is stable again from the very next frame, so a
  /// consecutive counter resets and never fires. False positives here are
  /// cheap — flushing only costs the entry window's worth of silence — whereas
  /// a stale tip is actively wrong.
  bool _detectSceneChange(Subject? subject) {
    final previous = _lastSubjectBox;
    _lastSubjectBox = subject?.bbox;

    if (previous == null || subject == null) return false;
    return subject.bbox.intersectionOverUnion(previous) < 0.1;
  }

  void _clearHysteresis() {
    _displayed = null;
    _streakId = null;
    _streakSince = null;
    _satisfiedSince = null;
    _swapId = null;
    _swapSince = null;
  }

  RuleVerdict? _currentVerdictFor(RuleId id, List<RuleVerdict> verdicts) {
    for (final v in verdicts) {
      if (v.id == id) return v.isAbstaining ? null : v;
    }
    return null;
  }
}
