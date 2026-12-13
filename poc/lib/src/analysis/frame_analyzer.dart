import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'package:google_mlkit_object_detection/google_mlkit_object_detection.dart';

import '../camera/coordinate_transform.dart';
import 'models.dart';
import 'subject_selector.dart';

/// Runs the ML Kit detectors over one frame and maps their output into
/// normalised preview space.
///
/// Both detectors execute on their own native threads, so issuing them together
/// costs roughly the slower of the two rather than their sum.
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
          minFaceSize: 0.1,
        ),
      );

  final ObjectDetector _objectDetector;
  final FaceDetector _faceDetector;
  final SubjectSelector _subjectSelector = SubjectSelector();

  int _frameId = 0;

  void resetTracking() => _subjectSelector.reset();

  Future<FrameAnalysis> analyze({
    required InputImage image,
    required CoordinateTransform transform,
    required Duration timestamp,
  }) async {
    final started = DateTime.now();

    final results = await Future.wait([
      _objectDetector.processImage(image),
      _faceDetector.processImage(image),
    ]);

    final detectedObjects = results[0] as List<DetectedObject>;
    final detectedFaces = results[1] as List<Face>;

    final objects = detectedObjects
        .map(
          (o) => DetectionInfo(
            bbox: transform.mapRect(o.boundingBox),
            confidence: o.labels.isEmpty ? 0.5 : o.labels.first.confidence,
            label: o.labels.isEmpty ? null : o.labels.first.text,
          ),
        )
        .toList(growable: false);

    final faces = detectedFaces
        .map((f) => _mapFace(f, transform))
        .toList(growable: false);

    final subject = _subjectSelector.select(objects: objects, faces: faces);

    return FrameAnalysis(
      frameId: _frameId++,
      timestamp: timestamp,
      objects: objects,
      faces: faces,
      subject: subject,
      analysisDuration: DateTime.now().difference(started),
    );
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
