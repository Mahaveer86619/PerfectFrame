import 'dart:typed_data';
import 'dart:ui' show Size;

import 'package:camera/camera.dart';
import 'package:google_mlkit_commons/google_mlkit_commons.dart';

/// The result of preparing a camera frame for ML Kit, with enough detail to
/// tell a format problem apart from a detector problem.
class AdaptedImage {
  const AdaptedImage({
    required this.image,
    required this.bytesLength,
    required this.bytesExpected,
    required this.sourceFormat,
    required this.converted,
    required this.planeCount,
    required this.bytesPerRow,
  });

  final InputImage image;
  final int bytesLength;

  /// What an NV21 buffer of this size must be: `w * h * 3 / 2`.
  final int bytesExpected;
  final String sourceFormat;
  final bool converted;
  final int planeCount;
  final int bytesPerRow;

  bool get lengthMatches => bytesLength == bytesExpected;

  String get label =>
      '$sourceFormat x$planeCount'
      '${converted ? '->nv21' : ''}';
}

class AdapterFailure implements Exception {
  AdapterFailure(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Builds the ML Kit input for a camera frame.
///
/// Requesting [ImageFormatGroup.nv21] gives a single packed plane that ML Kit
/// consumes directly, avoiding per-device YUV row strides. [_yuv420ToNv21] is
/// the fallback, and can also be forced at runtime to test whether a device's
/// NV21 output is actually what it claims.
class InputImageAdapter {
  const InputImageAdapter();

  AdaptedImage build(CameraImage image, int rotationDegrees) {
    final rotation = InputImageRotationValue.fromRawValue(rotationDegrees);
    if (rotation == null) {
      throw AdapterFailure('unsupported rotation $rotationDegrees');
    }

    final size = Size(image.width.toDouble(), image.height.toDouble());
    final expected = image.width * image.height * 3 ~/ 2;
    final group = image.format.group;

    if (group == ImageFormatGroup.nv21 && image.planes.length == 1) {
      final plane = image.planes.first;
      return AdaptedImage(
        image: InputImage.fromBytes(
          bytes: plane.bytes,
          metadata: InputImageMetadata(
            size: size,
            rotation: rotation,
            format: InputImageFormat.nv21,
            bytesPerRow: plane.bytesPerRow,
          ),
        ),
        bytesLength: plane.bytes.length,
        bytesExpected: expected,
        sourceFormat: 'nv21',
        converted: false,
        planeCount: image.planes.length,
        bytesPerRow: plane.bytesPerRow,
      );
    }

    if (group == ImageFormatGroup.yuv420 && image.planes.length >= 3) {
      final bytes = yuv420ToNv21(image);
      return AdaptedImage(
        image: InputImage.fromBytes(
          bytes: bytes,
          metadata: InputImageMetadata(
            size: size,
            rotation: rotation,
            format: InputImageFormat.nv21,
            bytesPerRow: image.width,
          ),
        ),
        bytesLength: bytes.length,
        bytesExpected: expected,
        sourceFormat: 'yuv420',
        converted: true,
        planeCount: image.planes.length,
        bytesPerRow: image.planes.first.bytesPerRow,
      );
    }

    if (group == ImageFormatGroup.bgra8888 && image.planes.length == 1) {
      final plane = image.planes.first;
      return AdaptedImage(
        image: InputImage.fromBytes(
          bytes: plane.bytes,
          metadata: InputImageMetadata(
            size: size,
            rotation: rotation,
            format: InputImageFormat.bgra8888,
            bytesPerRow: plane.bytesPerRow,
          ),
        ),
        bytesLength: plane.bytes.length,
        bytesExpected: image.width * image.height * 4,
        sourceFormat: 'bgra8888',
        converted: false,
        planeCount: image.planes.length,
        bytesPerRow: plane.bytesPerRow,
      );
    }

    throw AdapterFailure(
      'unsupported ${group.name} with ${image.planes.length} planes',
    );
  }

  static Uint8List yuv420ToNv21(CameraImage image) {
    final width = image.width;
    final height = image.height;
    final ySize = width * height;
    final out = Uint8List(ySize + ySize ~/ 2);

    final yPlane = image.planes[0];
    var offset = 0;
    for (var row = 0; row < height; row++) {
      final start = row * yPlane.bytesPerRow;
      out.setRange(offset, offset + width, yPlane.bytes, start);
      offset += width;
    }

    final uPlane = image.planes[1];
    final vPlane = image.planes[2];
    final uPixelStride = uPlane.bytesPerPixel ?? 1;
    final vPixelStride = vPlane.bytesPerPixel ?? 1;
    final chromaWidth = width ~/ 2;
    final chromaHeight = height ~/ 2;

    for (var row = 0; row < chromaHeight; row++) {
      final uRow = row * uPlane.bytesPerRow;
      final vRow = row * vPlane.bytesPerRow;
      for (var col = 0; col < chromaWidth; col++) {
        out[offset++] = vPlane.bytes[vRow + col * vPixelStride];
        out[offset++] = uPlane.bytes[uRow + col * uPixelStride];
      }
    }
    return out;
  }
}
