import '../core/geometry.dart';

enum SubjectSource { detector, facePromoted }

class FaceInfo {
  const FaceInfo({
    required this.bbox,
    this.leftEye,
    this.rightEye,
    this.yawDegrees,
  });

  final NormRect bbox;
  final NormOffset? leftEye;
  final NormOffset? rightEye;
  final double? yawDegrees;

  double get area => bbox.area;

  /// Mean eye height, the anchor the headroom rule works from. Falls back to
  /// the upper third of the face box when landmarks are unavailable, which is
  /// roughly where eyes sit on a detected face.
  double get eyeLine {
    final l = leftEye;
    final r = rightEye;
    if (l != null && r != null) return (l.y + r.y) / 2;
    if (l != null) return l.y;
    if (r != null) return r.y;
    return bbox.top + bbox.height * 0.38;
  }
}

class DetectionInfo {
  const DetectionInfo({
    required this.bbox,
    required this.confidence,
    this.label,
  });

  final NormRect bbox;
  final double confidence;
  final String? label;
}

class Subject {
  const Subject({
    required this.bbox,
    required this.confidence,
    required this.source,
    this.label,
    this.face,
  });

  final NormRect bbox;
  final double confidence;
  final SubjectSource source;
  final String? label;
  final FaceInfo? face;

  double get area => bbox.area;

  /// The PoC's only reliable "this is a person" signal. ML Kit's base object
  /// detector classifies into five coarse categories that do not include people
  /// or animals, so a contained face is what distinguishes a subject whose
  /// clipping matters from scenery where clipping is usually intentional.
  bool get isPerson => face != null;
}

class FrameAnalysis {
  const FrameAnalysis({
    required this.frameId,
    required this.timestamp,
    required this.objects,
    required this.faces,
    required this.analysisDuration,
    this.subject,
  });

  final int frameId;
  final Duration timestamp;
  final List<DetectionInfo> objects;
  final List<FaceInfo> faces;
  final Subject? subject;
  final Duration analysisDuration;
}
