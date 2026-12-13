import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:perfectframe_poc/src/core/geometry.dart';
import 'package:perfectframe_poc/src/sensors/attitude.dart';

const double g = 9.81;

/// Accelerometer reading for a device rolled [degrees] counter-clockwise while
/// held vertically. Derived from the measured specific force pointing "up".
List<double> rolledUpright(double degrees) {
  final t = degToRad(degrees);
  return [g * math.sin(t), g * math.cos(t), 0];
}

void main() {
  group('roll', () {
    test('upright portrait reads zero', () {
      final tracker = AttitudeTracker();
      tracker.onAccelerometer(0, g, 0);
      expect(tracker.current.rollDegrees, closeTo(0, 0.01));
      expect(tracker.current.hasData, isTrue);
    });

    test('is positive when the device is rolled counter-clockwise', () {
      final tracker = AttitudeTracker();
      final a = rolledUpright(20);
      tracker.onAccelerometer(a[0], a[1], a[2]);
      expect(tracker.current.rollDegrees, closeTo(20, 0.5));
    });

    test('is negative for a clockwise roll', () {
      final tracker = AttitudeTracker();
      final a = rolledUpright(-20);
      tracker.onAccelerometer(a[0], a[1], a[2]);
      expect(tracker.current.rollDegrees, closeTo(-20, 0.5));
    });
  });

  group('pitch', () {
    test('upright portrait reads zero', () {
      final tracker = AttitudeTracker();
      tracker.onAccelerometer(0, g, 0);
      expect(tracker.current.pitchDegrees, closeTo(0, 0.01));
    });

    test('flat on a table facing up reads -90, meaning pointing down', () {
      final tracker = AttitudeTracker();
      tracker.onAccelerometer(0, 0, g);
      expect(tracker.current.pitchDegrees, closeTo(-90, 0.5));
    });

    test('facing the ceiling reads +90', () {
      final tracker = AttitudeTracker();
      tracker.onAccelerometer(0, 0, -g);
      expect(tracker.current.pitchDegrees, closeTo(90, 0.5));
    });
  });

  group('robustness', () {
    test('ignores readings that are not plausibly gravity', () {
      final tracker = AttitudeTracker();
      tracker.onAccelerometer(0, g, 0);
      final before = tracker.current.rollDegrees;
      // A hard shake: magnitude far from g, so the tilt it implies is noise.
      tracker.onAccelerometer(40, 40, 40);
      expect(tracker.current.rollDegrees, closeTo(before, 0.01));
    });

    test('has no data before the first usable sample', () {
      final tracker = AttitudeTracker();
      expect(tracker.current.hasData, isFalse);
      tracker.onAccelerometer(0, 0, 0);
      expect(tracker.current.hasData, isFalse);
    });

    test('gyroscope integration moves roll between accelerometer samples', () {
      final tracker = AttitudeTracker(alpha: 1.0);
      tracker.onAccelerometer(0, g, 0);
      tracker.onGyroscope(0, 0, 0, Duration.zero);
      tracker.onGyroscope(
        0,
        0,
        degToRad(10),
        const Duration(milliseconds: 100),
      );
      expect(tracker.current.rollDegrees, closeTo(1.0, 0.05));
    });

    test('does not integrate across a stalled gyroscope stream', () {
      final tracker = AttitudeTracker(alpha: 1.0);
      tracker.onAccelerometer(0, g, 0);
      tracker.onGyroscope(0, 0, 0, Duration.zero);
      tracker.onGyroscope(0, 0, degToRad(90), const Duration(seconds: 5));
      expect(tracker.current.rollDegrees, closeTo(0, 0.01));
    });

    test('shake energy rises with gyroscope magnitude', () {
      final tracker = AttitudeTracker();
      tracker.onAccelerometer(0, g, 0);
      expect(tracker.current.shakeEnergy, 0);
      for (var i = 0; i < 10; i++) {
        tracker.onGyroscope(0.5, 0.5, 0.5, Duration(milliseconds: i * 20));
      }
      expect(tracker.current.shakeEnergy, greaterThan(0.5));
    });

    test('reset clears the estimate', () {
      final tracker = AttitudeTracker();
      tracker.onAccelerometer(g, 0, 0);
      expect(tracker.current.hasData, isTrue);
      tracker.reset();
      expect(tracker.current.hasData, isFalse);
      expect(tracker.current.rollDegrees, 0);
    });
  });

  group('angle helpers', () {
    test('wrapPi keeps angles in [-pi, pi)', () {
      expect(wrapPi(0), closeTo(0, 1e-9));
      expect(wrapPi(math.pi / 2), closeTo(math.pi / 2, 1e-9));
      expect(wrapPi(2 * math.pi), closeTo(0, 1e-9));
      // The half-open end: both odd multiples land on the lower bound.
      expect(wrapPi(3 * math.pi), closeTo(-math.pi, 1e-9));
      expect(wrapPi(-3 * math.pi), closeTo(-math.pi, 1e-9));
      for (final a in [-50.0, -7.3, -1.0, 0.0, 1.0, 7.3, 50.0]) {
        final w = wrapPi(a);
        expect(w, greaterThanOrEqualTo(-math.pi));
        expect(w, lessThan(math.pi));
      }
    });

    test('blendAngle takes the short way around the wrap point', () {
      // Blending 170 and -170 must pass through 180, not through zero.
      final result = blendAngle(degToRad(170), degToRad(-170), 0.5);
      expect(radToDeg(result).abs(), closeTo(180, 0.5));
    });
  });
}
