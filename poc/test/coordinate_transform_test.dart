import 'dart:ui';

import 'package:flutter/services.dart' show DeviceOrientation;
import 'package:flutter_test/flutter_test.dart';
import 'package:perfectframe_poc/src/camera/coordinate_transform.dart';

void main() {
  group('rotationFor', () {
    test('back camera subtracts the device rotation', () {
      expect(
        CoordinateTransform.rotationFor(
          sensorOrientation: 90,
          deviceOrientationDegrees: 0,
          isFrontFacing: false,
        ),
        90,
      );
      expect(
        CoordinateTransform.rotationFor(
          sensorOrientation: 90,
          deviceOrientationDegrees: 90,
          isFrontFacing: false,
        ),
        0,
      );
      expect(
        CoordinateTransform.rotationFor(
          sensorOrientation: 90,
          deviceOrientationDegrees: 270,
          isFrontFacing: false,
        ),
        180,
      );
    });

    test('front camera adds the device rotation', () {
      expect(
        CoordinateTransform.rotationFor(
          sensorOrientation: 270,
          deviceOrientationDegrees: 0,
          isFrontFacing: true,
        ),
        270,
      );
      expect(
        CoordinateTransform.rotationFor(
          sensorOrientation: 270,
          deviceOrientationDegrees: 90,
          isFrontFacing: true,
        ),
        0,
      );
      expect(
        CoordinateTransform.rotationFor(
          sensorOrientation: 270,
          deviceOrientationDegrees: 180,
          isFrontFacing: true,
        ),
        90,
      );
    });

    test('always lands on a value ML Kit accepts', () {
      for (final sensor in [0, 90, 180, 270]) {
        for (final device in kDeviceOrientationDegrees.values) {
          for (final front in [true, false]) {
            final r = CoordinateTransform.rotationFor(
              sensorOrientation: sensor,
              deviceOrientationDegrees: device,
              isFrontFacing: front,
            );
            expect([0, 90, 180, 270], contains(r));
          }
        }
      }
    });

    test('portraitUp maps to zero degrees of device rotation', () {
      expect(kDeviceOrientationDegrees[DeviceOrientation.portraitUp], 0);
      expect(kDeviceOrientationDegrees[DeviceOrientation.landscapeLeft], 90);
      expect(kDeviceOrientationDegrees[DeviceOrientation.portraitDown], 180);
      expect(kDeviceOrientationDegrees[DeviceOrientation.landscapeRight], 270);
    });
  });

  group('uprightSize', () {
    const raw = Size(640, 480);

    test('is unchanged for 0 and 180 degrees', () {
      for (final rotation in [0, 180]) {
        final t = CoordinateTransform(
          rawImageSize: raw,
          rotationDegrees: rotation,
          mirrorHorizontally: false,
        );
        expect(t.uprightSize, const Size(640, 480));
      }
    });

    test('swaps axes for 90 and 270 degrees', () {
      for (final rotation in [90, 270]) {
        final t = CoordinateTransform(
          rawImageSize: raw,
          rotationDegrees: rotation,
          mirrorHorizontally: false,
        );
        expect(t.uprightSize, const Size(480, 640));
      }
    });
  });

  group('mapRect', () {
    test('normalises against the upright frame, not the raw frame', () {
      // The common Android case: 640x480 sensor frames, portrait UI. ML Kit
      // reports against the rotated 480x640 frame. Normalising against the raw
      // size instead stretches every box, which looks plausible and is wrong.
      const t = CoordinateTransform(
        rawImageSize: Size(640, 480),
        rotationDegrees: 90,
        mirrorHorizontally: false,
      );
      final mapped = t.mapRect(const Rect.fromLTRB(120, 160, 360, 480));

      expect(mapped.left, closeTo(0.25, 1e-9));
      expect(mapped.right, closeTo(0.75, 1e-9));
      expect(mapped.top, closeTo(0.25, 1e-9));
      expect(mapped.bottom, closeTo(0.75, 1e-9));
    });

    test('mirroring reflects horizontally and preserves width', () {
      const unmirrored = CoordinateTransform(
        rawImageSize: Size(480, 640),
        rotationDegrees: 0,
        mirrorHorizontally: false,
      );
      const mirrored = CoordinateTransform(
        rawImageSize: Size(480, 640),
        rotationDegrees: 0,
        mirrorHorizontally: true,
      );
      const box = Rect.fromLTRB(48, 64, 192, 320);

      final a = unmirrored.mapRect(box);
      final b = mirrored.mapRect(box);

      expect(a.left, closeTo(0.1, 1e-9));
      expect(a.right, closeTo(0.4, 1e-9));
      expect(b.left, closeTo(0.6, 1e-9));
      expect(b.right, closeTo(0.9, 1e-9));
      expect(b.width, closeTo(a.width, 1e-9));
      expect(b.top, closeTo(a.top, 1e-9));
      expect(b.bottom, closeTo(a.bottom, 1e-9));
    });

    test('mirroring twice is the identity', () {
      const box = Rect.fromLTRB(10, 20, 100, 200);
      const plain = CoordinateTransform(
        rawImageSize: Size(480, 640),
        rotationDegrees: 0,
        mirrorHorizontally: false,
      );
      const mirrored = CoordinateTransform(
        rawImageSize: Size(480, 640),
        rotationDegrees: 0,
        mirrorHorizontally: true,
      );
      final once = mirrored.mapRect(box);
      final back = NormRectReflector.reflect(once);
      final direct = plain.mapRect(box);

      expect(back.left, closeTo(direct.left, 1e-9));
      expect(back.right, closeTo(direct.right, 1e-9));
    });

    test('clamps boxes that spill outside the frame', () {
      const t = CoordinateTransform(
        rawImageSize: Size(480, 640),
        rotationDegrees: 0,
        mirrorHorizontally: false,
      );
      final mapped = t.mapRect(const Rect.fromLTRB(-40, -20, 600, 900));
      expect(mapped.left, 0);
      expect(mapped.top, 0);
      expect(mapped.right, 1);
      expect(mapped.bottom, 1);
    });

    test('a centred box stays centred under every rotation and mirror', () {
      for (final rotation in [0, 90, 180, 270]) {
        for (final mirror in [false, true]) {
          final t = CoordinateTransform(
            rawImageSize: const Size(640, 480),
            rotationDegrees: rotation,
            mirrorHorizontally: mirror,
          );
          final upright = t.uprightSize;
          final box = Rect.fromCenter(
            center: Offset(upright.width / 2, upright.height / 2),
            width: upright.width / 4,
            height: upright.height / 4,
          );
          final mapped = t.mapRect(box);
          expect(
            mapped.centerX,
            closeTo(0.5, 1e-9),
            reason: 'rotation=$rotation mirror=$mirror',
          );
          expect(
            mapped.centerY,
            closeTo(0.5, 1e-9),
            reason: 'rotation=$rotation mirror=$mirror',
          );
        }
      }
    });
  });

  group('mapPoint and yaw', () {
    test('point mirroring matches rect mirroring', () {
      const t = CoordinateTransform(
        rawImageSize: Size(480, 640),
        rotationDegrees: 0,
        mirrorHorizontally: true,
      );
      final p = t.mapPoint(120, 320);
      expect(p.x, closeTo(0.75, 1e-9));
      expect(p.y, closeTo(0.5, 1e-9));
    });

    test('yaw flips sign on a mirrored preview', () {
      const mirrored = CoordinateTransform(
        rawImageSize: Size(480, 640),
        rotationDegrees: 0,
        mirrorHorizontally: true,
      );
      const plain = CoordinateTransform(
        rawImageSize: Size(480, 640),
        rotationDegrees: 0,
        mirrorHorizontally: false,
      );
      expect(mirrored.mapYawDegrees(30), -30);
      expect(plain.mapYawDegrees(30), 30);
    });
  });
}

/// Test-only helper: reflects a normalised rect back across the vertical axis.
class NormRectReflector {
  static ReflectedRect reflect(dynamic r) =>
      ReflectedRect(1 - (r.right as double), 1 - (r.left as double));
}

class ReflectedRect {
  const ReflectedRect(this.left, this.right);
  final double left;
  final double right;
}
