import 'dart:ui' show Rect, Size;

import 'package:camera/camera.dart';
import 'package:flutter/services.dart' show DeviceOrientation;

import '../core/geometry.dart';

/// Device orientation expressed as the clockwise rotation, in degrees, that the
/// UI has been rotated away from the device's natural orientation. These are the
/// values the ML Kit rotation formula expects.
const Map<DeviceOrientation, int> kDeviceOrientationDegrees = {
  DeviceOrientation.portraitUp: 0,
  DeviceOrientation.landscapeLeft: 90,
  DeviceOrientation.portraitDown: 180,
  DeviceOrientation.landscapeRight: 270,
};

/// Maps ML Kit detection coordinates into normalised preview space.
///
/// ML Kit reports boxes in the coordinate system of the frame *after* the
/// rotation declared in [InputImageMetadata] has been applied. So for a 90 or
/// 270 degree rotation the upright frame has the raw frame's dimensions
/// swapped, and normalising against the raw size silently produces boxes that
/// are stretched along one axis — plausible-looking and wrong, which is the
/// failure this class exists to prevent.
class CoordinateTransform {
  const CoordinateTransform({
    required this.rawImageSize,
    required this.rotationDegrees,
    required this.mirrorHorizontally,
  });

  /// Size of the frame as delivered by the camera, before rotation.
  final Size rawImageSize;

  /// Rotation applied to the frame before detection: 0, 90, 180 or 270.
  final int rotationDegrees;

  /// Whether the preview shows a mirrored image, as front cameras usually do.
  ///
  /// Whether `CameraPreview` mirrors the front camera varies by plugin backend
  /// and version, so the PoC treats this as measured, not assumed: it is a
  /// runtime toggle in the debug HUD rather than a hardcoded
  /// `lensDirection == front`.
  final bool mirrorHorizontally;

  /// Dimensions of the frame ML Kit actually analysed.
  Size get uprightSize => (rotationDegrees == 90 || rotationDegrees == 270)
      ? Size(rawImageSize.height, rawImageSize.width)
      : rawImageSize;

  /// Computes the rotation to declare to ML Kit.
  ///
  /// Front cameras add the device rotation because the sensor image is already
  /// counter-rotated relative to the back camera.
  static int rotationFor({
    required int sensorOrientation,
    required int deviceOrientationDegrees,
    required bool isFrontFacing,
  }) {
    final r = isFrontFacing
        ? (sensorOrientation + deviceOrientationDegrees) % 360
        : (sensorOrientation - deviceOrientationDegrees + 360) % 360;
    return r % 360;
  }

  static int rotationForCamera({
    required CameraDescription camera,
    required DeviceOrientation deviceOrientation,
  }) => rotationFor(
    sensorOrientation: camera.sensorOrientation,
    deviceOrientationDegrees: kDeviceOrientationDegrees[deviceOrientation] ?? 0,
    isFrontFacing: camera.lensDirection == CameraLensDirection.front,
  );

  NormRect mapRect(Rect box) {
    final size = uprightSize;
    if (size.width <= 0 || size.height <= 0) {
      return const NormRect(0, 0, 0, 0);
    }
    var left = box.left / size.width;
    var right = box.right / size.width;
    final top = box.top / size.height;
    final bottom = box.bottom / size.height;

    if (mirrorHorizontally) {
      final mirroredLeft = 1.0 - right;
      final mirroredRight = 1.0 - left;
      left = mirroredLeft;
      right = mirroredRight;
    }
    return NormRect(left, top, right, bottom).clamped();
  }

  NormOffset mapPoint(double x, double y) {
    final size = uprightSize;
    if (size.width <= 0 || size.height <= 0) {
      return const NormOffset(0, 0);
    }
    final nx = x / size.width;
    final ny = y / size.height;
    return NormOffset(
      saturate(mirrorHorizontally ? 1.0 - nx : nx),
      saturate(ny),
    );
  }

  /// Head yaw as seen in the preview. Mirroring flips its sign, so using the
  /// raw ML Kit value on a mirrored preview reverses every lead-room tip.
  double mapYawDegrees(double rawYaw) => mirrorHorizontally ? -rawYaw : rawYaw;

  @override
  String toString() =>
      'CoordinateTransform(raw=${rawImageSize.width.toInt()}'
      'x${rawImageSize.height.toInt()}, rot=$rotationDegrees, '
      'mirror=$mirrorHorizontally)';
}
