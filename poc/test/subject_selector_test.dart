import 'package:flutter_test/flutter_test.dart';
import 'package:perfectframe_poc/src/analysis/models.dart';
import 'package:perfectframe_poc/src/analysis/subject_selector.dart';
import 'package:perfectframe_poc/src/core/geometry.dart';

DetectionInfo detection(
  NormRect box, {
  String? label,
  double confidence = 0.9,
}) => DetectionInfo(bbox: box, confidence: confidence, label: label);

FaceInfo face(NormRect box) => FaceInfo(bbox: box);

void main() {
  test('returns null when nothing was detected', () {
    final selector = SubjectSelector();
    expect(selector.select(objects: const [], faces: const []), isNull);
  });

  test('promotes a bare face into a subject', () {
    final selector = SubjectSelector();
    final subject = selector.select(
      objects: const [],
      faces: [face(const NormRect(0.4, 0.3, 0.6, 0.5))],
    );
    expect(subject, isNotNull);
    expect(subject!.source, SubjectSource.facePromoted);
    expect(subject.isPerson, isTrue);
  });

  test('a face inside an object box marks that object as a person', () {
    final selector = SubjectSelector();
    final subject = selector.select(
      objects: [detection(const NormRect(0.3, 0.2, 0.7, 0.9))],
      faces: [face(const NormRect(0.45, 0.25, 0.55, 0.4))],
    );
    expect(subject!.source, SubjectSource.detector);
    expect(subject.isPerson, isTrue);
  });

  test('prefers the more central of two equal candidates', () {
    final selector = SubjectSelector();
    final subject = selector.select(
      objects: [
        detection(const NormRect(0.02, 0.02, 0.22, 0.22)),
        detection(const NormRect(0.40, 0.40, 0.60, 0.60)),
      ],
      faces: const [],
    );
    expect(subject!.bbox.centerX, closeTo(0.5, 1e-9));
  });

  group('temporal stickiness', () {
    test('keeps the same subject when a rival briefly scores higher', () {
      final selector = SubjectSelector();
      const incumbent = NormRect(0.10, 0.40, 0.34, 0.64);
      const rival = NormRect(0.44, 0.40, 0.70, 0.66);

      final first = selector.select(
        objects: [detection(incumbent)],
        faces: const [],
      );
      expect(first!.bbox, incumbent);

      // The rival is bigger and more central, so without the sticky bonus it
      // would take over immediately and the tips would flip with it.
      for (var i = 0; i < 5; i++) {
        final next = selector.select(
          objects: [detection(incumbent), detection(rival)],
          faces: const [],
        );
        expect(next!.bbox, incumbent, reason: 'frame $i should not flap');
      }
    });

    test('hands over when the incumbent disappears', () {
      final selector = SubjectSelector();
      const incumbent = NormRect(0.10, 0.40, 0.34, 0.64);
      const rival = NormRect(0.44, 0.40, 0.70, 0.66);

      selector.select(objects: [detection(incumbent)], faces: const []);
      final next = selector.select(
        objects: [detection(rival)],
        faces: const [],
      );
      expect(next!.bbox, rival);
    });

    test('reset drops the incumbent', () {
      final selector = SubjectSelector();
      selector.select(
        objects: [detection(const NormRect(0.1, 0.1, 0.3, 0.3))],
        faces: const [],
      );
      expect(selector.previous, isNotNull);
      selector.reset();
      expect(selector.previous, isNull);
    });
  });

  group('confidence', () {
    test('a clear winner keeps most of its detector confidence', () {
      final selector = SubjectSelector();
      final subject = selector.select(
        objects: [
          detection(const NormRect(0.35, 0.35, 0.65, 0.65), confidence: 0.9),
          detection(const NormRect(0.90, 0.90, 0.96, 0.96), confidence: 0.9),
        ],
        faces: const [],
      );
      expect(subject!.confidence, greaterThan(0.5));
    });

    test('two near-identical candidates yield a low-confidence subject', () {
      final selector = SubjectSelector();
      final subject = selector.select(
        objects: [
          detection(const NormRect(0.30, 0.40, 0.46, 0.60), confidence: 0.9),
          detection(const NormRect(0.54, 0.40, 0.70, 0.60), confidence: 0.9),
        ],
        faces: const [],
      );
      expect(subject!.confidence, lessThan(0.5));
    });
  });

  test('known class priors outrank unknown ones', () {
    expect(kClassPriors['food'], greaterThan(kUnknownClassPrior));
    expect(kClassPriors['place'], greaterThan(kUnknownClassPrior));
  });
}
