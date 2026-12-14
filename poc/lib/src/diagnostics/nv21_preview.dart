import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

/// Decodes the NV21 buffer that was handed to ML Kit into a small image.
///
/// This is the one diagnostic that separates "the detectors are broken" from
/// "the detectors are being fed garbage". If this thumbnail shows the room, the
/// pixel data is sound and the problem is downstream; if it is noise, stripes or
/// a flat colour, the format or stride handling is wrong.
///
/// Subsampled hard, since it only has to be recognisable and runs on the UI
/// isolate.
Future<ui.Image?> decodeNv21Thumbnail(
  Uint8List nv21,
  int width,
  int height, {
  int maxDimension = 180,
}) async {
  if (width <= 0 || height <= 0) return null;
  final required = width * height * 3 ~/ 2;
  if (nv21.length < required) return null;

  final step = _stepFor(width, height, maxDimension);
  final outWidth = width ~/ step;
  final outHeight = height ~/ step;
  if (outWidth < 2 || outHeight < 2) return null;

  final rgba = Uint8List(outWidth * outHeight * 4);
  final ySize = width * height;
  var out = 0;

  for (var oy = 0; oy < outHeight; oy++) {
    final y = oy * step;
    final yRow = y * width;
    final uvRow = ySize + (y >> 1) * width;
    for (var ox = 0; ox < outWidth; ox++) {
      final x = ox * step;
      final luma = nv21[yRow + x];
      // NV21 chroma is interleaved V then U, at half resolution on both axes.
      final uvIndex = uvRow + (x >> 1) * 2;
      final v = nv21[uvIndex] - 128;
      final u = nv21[uvIndex + 1] - 128;

      rgba[out++] = _clamp8(luma + 1.370705 * v);
      rgba[out++] = _clamp8(luma - 0.337633 * u - 0.698001 * v);
      rgba[out++] = _clamp8(luma + 1.732446 * u);
      rgba[out++] = 255;
    }
  }

  final completer = Completer<ui.Image>();
  ui.decodeImageFromPixels(
    rgba,
    outWidth,
    outHeight,
    ui.PixelFormat.rgba8888,
    completer.complete,
  );
  return completer.future;
}

/// Decodes only the luma plane. If the colour thumbnail looks wrong but this
/// one looks right, the chroma layout is the problem rather than the whole
/// buffer.
Future<ui.Image?> decodeLumaThumbnail(
  Uint8List nv21,
  int width,
  int height, {
  int maxDimension = 180,
}) async {
  if (width <= 0 || height <= 0) return null;
  if (nv21.length < width * height) return null;

  final step = _stepFor(width, height, maxDimension);
  final outWidth = width ~/ step;
  final outHeight = height ~/ step;
  if (outWidth < 2 || outHeight < 2) return null;

  final rgba = Uint8List(outWidth * outHeight * 4);
  var out = 0;
  for (var oy = 0; oy < outHeight; oy++) {
    final yRow = oy * step * width;
    for (var ox = 0; ox < outWidth; ox++) {
      final luma = nv21[yRow + ox * step];
      rgba[out++] = luma;
      rgba[out++] = luma;
      rgba[out++] = luma;
      rgba[out++] = 255;
    }
  }

  final completer = Completer<ui.Image>();
  ui.decodeImageFromPixels(
    rgba,
    outWidth,
    outHeight,
    ui.PixelFormat.rgba8888,
    completer.complete,
  );
  return completer.future;
}

/// Cheap statistics over the luma plane, logged every frame.
///
/// A buffer that is uniformly black, uniformly grey, or has near-zero variance
/// is not a photograph of anything, and says so without needing a screenshot.
class LumaStats {
  const LumaStats({
    required this.mean,
    required this.min,
    required this.max,
    required this.stdDev,
  });

  final double mean;
  final int min;
  final int max;
  final double stdDev;

  bool get looksBlank => stdDev < 4.0;

  @override
  String toString() =>
      'mean=${mean.toStringAsFixed(1)} '
      'sd=${stdDev.toStringAsFixed(1)} min=$min max=$max';
}

LumaStats computeLumaStats(Uint8List nv21, int width, int height) {
  final count = width * height;
  if (count <= 0 || nv21.length < count) {
    return const LumaStats(mean: 0, min: 0, max: 0, stdDev: 0);
  }
  // Every 17th pixel: coprime with typical row widths, so the sample walks
  // across columns instead of marching down one.
  const stride = 17;
  var sum = 0.0;
  var sumSq = 0.0;
  var samples = 0;
  var min = 255;
  var max = 0;

  for (var i = 0; i < count; i += stride) {
    final v = nv21[i];
    sum += v;
    sumSq += v * v;
    if (v < min) min = v;
    if (v > max) max = v;
    samples++;
  }
  if (samples == 0) {
    return const LumaStats(mean: 0, min: 0, max: 0, stdDev: 0);
  }
  final mean = sum / samples;
  final variance = (sumSq / samples) - (mean * mean);
  return LumaStats(
    mean: mean,
    min: min,
    max: max,
    stdDev: variance <= 0 ? 0 : math.sqrt(variance),
  );
}

int _stepFor(int width, int height, int maxDimension) {
  final largest = width > height ? width : height;
  final step = (largest / maxDimension).ceil();
  // Must stay even so the chroma index maths lands on pair boundaries.
  return step < 2 ? 2 : (step.isEven ? step : step + 1);
}

int _clamp8(double v) => v < 0 ? 0 : (v > 255 ? 255 : v.toInt());
