import '../core/geometry.dart';
import 'models.dart';

/// Class priors for ML Kit's base object detector.
///
/// The base model classifies into five coarse categories only — there is no
/// person or animal class, contrary to what the design doc assumed. The person
/// signal therefore comes entirely from [_faceBonus], and these priors only
/// break ties between scenery objects.
const Map<String, double> kClassPriors = {
  'food': 0.70,
  'plant': 0.60,
  'home good': 0.50,
  'fashion good': 0.50,
  'place': 0.40,
};
const double kUnknownClassPrior = 0.35;

const double _areaWeight = 0.30;
const double _centreWeight = 0.25;
const double _classWeight = 0.25;
const double _faceBonus = 0.25;
const double _stickyBonus = 0.30;

const double _stickyIouThreshold = 0.4;
const double _confidenceSmoothing = 0.2;
const double _areaSaturation = 0.25;
const double _marginNormaliser = 0.15;

/// Picks one primary subject per frame and keeps it stable across frames.
///
/// Stability matters more than picking the theoretically best candidate: a
/// subject that alternates between two faces makes every geometry rule flip,
/// and no amount of tip hysteresis downstream can repair that. Hence the
/// deliberately large [_stickyBonus].
class SubjectSelector {
  Subject? _previous;
  double _smoothedConfidence = 0;

  Subject? get previous => _previous;

  void reset() {
    _previous = null;
    _smoothedConfidence = 0;
  }

  Subject? select({
    required List<DetectionInfo> objects,
    required List<FaceInfo> faces,
  }) {
    final candidates = <_Candidate>[];

    for (final object in objects) {
      final face = _faceInside(object.bbox, faces);
      candidates.add(
        _Candidate(
          bbox: object.bbox,
          label: object.label,
          face: face,
          detectorConfidence: object.confidence,
          source: SubjectSource.detector,
        ),
      );
    }

    // A face with no object box around it is still a subject, and on the base
    // model that is the common case for portraits.
    for (final face in faces) {
      final alreadyCovered = candidates.any((c) => c.face == face);
      if (alreadyCovered) continue;
      candidates.add(
        _Candidate(
          bbox: face.bbox.inflated(2.2),
          label: null,
          face: face,
          detectorConfidence: 0.9,
          source: SubjectSource.facePromoted,
        ),
      );
    }

    if (candidates.isEmpty) {
      _previous = null;
      return null;
    }

    for (final candidate in candidates) {
      candidate.score = _score(candidate);
    }
    candidates.sort((a, b) => b.score.compareTo(a.score));

    final winner = candidates.first;
    final runnerUp = candidates.length > 1 ? candidates[1].score : 0.0;
    final margin = saturate((winner.score - runnerUp) / _marginNormaliser);
    final rawConfidence = winner.detectorConfidence * margin;

    // The base detector returns up to five candidates, so the gap between the
    // winner and the runner-up — and with it the confidence — swings hard from
    // frame to frame. Measured values jumped between 0.07 and 0.81 on a static
    // scene, which propagated straight into rule priority and churned the
    // displayed tip. Smoothing while the subject is the same object keeps
    // confidence meaningful without making it sticky across a real change.
    final prev = _previous;
    final continuous = prev != null &&
        winner.bbox.intersectionOverUnion(prev.bbox) > _stickyIouThreshold;
    if (continuous) {
      _smoothedConfidence +=
          (rawConfidence - _smoothedConfidence) * _confidenceSmoothing;
    } else {
      _smoothedConfidence = rawConfidence;
    }

    final subject = Subject(
      bbox: winner.bbox.clamped(),
      label: winner.label,
      face: winner.face,
      confidence: _smoothedConfidence,
      source: winner.source,
    );
    _previous = subject;
    return subject;
  }

  double _score(_Candidate candidate) {
    final areaScore = saturate(candidate.bbox.area / _areaSaturation);
    final centreDistance = candidate.bbox.center.distanceTo(
      const NormOffset(0.5, 0.5),
    );
    final centreScore = saturate(1.0 - centreDistance / (kNormDiagonal / 2));
    final classScore = _classPrior(candidate.label);

    var total =
        _areaWeight * areaScore +
        _centreWeight * centreScore +
        _classWeight * classScore;

    if (candidate.face != null) total += _faceBonus;

    final prev = _previous;
    if (prev != null &&
        candidate.bbox.intersectionOverUnion(prev.bbox) > _stickyIouThreshold) {
      total += _stickyBonus;
    }
    return total;
  }

  double _classPrior(String? label) {
    if (label == null) return kUnknownClassPrior;
    return kClassPriors[label.toLowerCase()] ?? kUnknownClassPrior;
  }

  FaceInfo? _faceInside(NormRect box, List<FaceInfo> faces) {
    for (final face in faces) {
      if (box.contains(face.bbox.center)) return face;
    }
    return null;
  }
}

class _Candidate {
  _Candidate({
    required this.bbox,
    required this.label,
    required this.face,
    required this.detectorConfidence,
    required this.source,
  });

  final NormRect bbox;
  final String? label;
  final FaceInfo? face;
  final double detectorConfidence;
  final SubjectSource source;
  double score = 0;
}
