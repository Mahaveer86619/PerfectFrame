import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'package:google_mlkit_object_detection/google_mlkit_object_detection.dart';

import '../camera/coordinate_transform.dart';
import 'models.dart';
import 'subject_selector.dart';

class _DetectorRun<T> {
  _DetectorRun(this.results, this.millis, this.error);
  final List<T> results;
  final double millis;
  final String? error;
}

/// Runs the ML Kit detectors over one frame and maps their output into
/// normalised preview space.
///
/// The detectors run sequentially and are timed and caught independently. A
/// failure in one no longer hides the other, and a detector that returns
/// instantly is distinguishable from one that ran and found nothing — which a
/// combined `Future.wait` could not tell apart.
class FrameAnalyzer {
  FrameAnalyzer()
    : _objectDetector = ObjectDetector(
        options: ObjectDetectorOptions(
          mode: DetectionMode.stream,
          classifyObjects: true,
          multipleObjects: true,
        ),
      ),
      _faceDetector = FaceDetector(
        options: FaceDetectorOptions(
          performanceMode: FaceDetectorMode.fast,
          enableLandmarks: true,
          enableContours: false,
          enableClassification: false,
          // 0.1 made the detector search down to a tenth of the frame width,
          // costing extra scales on every call. A face that small belongs to a
          // subject the size rule would reject anyway.
          minFaceSize: 0.2,
        ),
      );

  final ObjectDetector _objectDetector;
  final FaceDetector _faceDetector;
  final SubjectSelector _subjectSelector = SubjectSelector();

  int _frameId = 0;
  int _framesSinceFaceRun = 1 << 20;
  List<FaceInfo> _cachedFaces = const [];

  void resetTracking() {
    _subjectSelector.reset();
    _cachedFaces = const [];
    _framesSinceFaceRun = 1 << 20;
  }

  Future<FrameAnalysis> analyze({
    required InputImage image,
    required CoordinateTransform transform,
    required Duration timestamp,
    required InputDiagnostics input,
    int faceInterval = 1,
  }) async {
    final started = DateTime.now();

    final objectRun = await _run<DetectedObject>(
      () => _objectDetector.processImage(image),
    );

    // Face detection measured 133-146ms at p50 against 13-14ms for object
    // detection, so it alone decides whether the frame budget is met. Faces
    // move slowly enough that reusing a result for a frame or two is invisible,
    // and it is the difference between meeting the budget and missing it by 3x.
    final runFaces = _framesSinceFaceRun >= faceInterval;
    final faceRun = runFaces
        ? await _run<Face>(() => _faceDetector.processImage(image))
        : null;
    _framesSinceFaceRun = runFaces ? 1 : _framesSinceFaceRun + 1;

    final objects = objectRun.results
        .map(
          (o) => DetectionInfo(
            bbox: transform.mapRect(o.boundingBox),
            confidence: o.labels.isEmpty ? 0.5 : o.labels.first.confidence,
            label: o.labels.isEmpty ? null : o.labels.first.text,
          ),
        )
        .toList(growable: false);

    final faces = faceRun == null
        ? _cachedFaces
        : faceRun.results.map((f) => _mapFace(f, transform)).toList(
            growable: false,
          );
    if (faceRun != null) _cachedFaces = faces;

    final subject = _subjectSelector.select(objects: objects, faces: faces);

    return FrameAnalysis(
      frameId: _frameId++,
      timestamp: timestamp,
      objects: objects,
      faces: faces,
      subject: subject,
      analysisDuration: DateTime.now().difference(started),
      diagnostics: AnalysisDiagnostics(
        input: input,
        objectMs: objectRun.millis,
        faceMs: faceRun?.millis ?? 0,
        faceReused: faceRun == null,
        objectError: objectRun.error,
        faceError: faceRun?.error,
      ),
    );
  }

  Future<_DetectorRun<T>> _run<T>(Future<List<T>> Function() detect) async {
    final started = DateTime.now();
    try {
      final results = await detect();
      return _DetectorRun<T>(
        results,
        DateTime.now().difference(started).inMicroseconds / 1000.0,
        null,
      );
    } catch (e) {
      return _DetectorRun<T>(
        const [],
        DateTime.now().difference(started).inMicroseconds / 1000.0,
        '$e',
      );
    }
  }

  FaceInfo _mapFace(Face face, CoordinateTransform transform) {
    final left = face.landmarks[FaceLandmarkType.leftEye]?.position;
    final right = face.landmarks[FaceLandmarkType.rightEye]?.position;
    final yaw = face.headEulerAngleY;

    return FaceInfo(
      bbox: transform.mapRect(face.boundingBox),
      leftEye: left == null
          ? null
          : transform.mapPoint(left.x.toDouble(), left.y.toDouble()),
      rightEye: right == null
          ? null
          : transform.mapPoint(right.x.toDouble(), right.y.toDouble()),
      yawDegrees: yaw == null ? null : transform.mapYawDegrees(yaw),
    );
  }

  Future<void> dispose() async {
    await _objectDetector.close();
    await _faceDetector.close();
  }
}
