import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:perfectframe_poc/src/diagnostics/nv21_preview.dart';

const int _w = 64;
const int _h = 48;

Uint8List nv21({required int Function(int x, int y) luma}) {
  final buffer = Uint8List(_w * _h * 3 ~/ 2);
  for (var y = 0; y < _h; y++) {
    for (var x = 0; x < _w; x++) {
      buffer[y * _w + x] = luma(x, y);
    }
  }
  buffer.fillRange(_w * _h, buffer.length, 128);
  return buffer;
}

void main() {
  group('computeLumaStats', () {
    test('a flat buffer is reported as blank', () {
      final stats = computeLumaStats(nv21(luma: (_, _) => 100), _w, _h);
      expect(stats.mean, closeTo(100, 0.5));
      expect(stats.stdDev, lessThan(1));
      expect(stats.looksBlank, isTrue);
    });

    test('an all-black buffer is blank', () {
      final stats = computeLumaStats(nv21(luma: (_, _) => 0), _w, _h);
      expect(stats.max, 0);
      expect(stats.looksBlank, isTrue);
    });

    test('a real gradient is not blank', () {
      final stats = computeLumaStats(
        nv21(luma: (x, y) => ((x * 4 + y * 3) % 256)),
        _w,
        _h,
      );
      expect(stats.stdDev, greaterThan(10));
      expect(stats.looksBlank, isFalse);
      expect(stats.min, lessThan(stats.max));
    });

    test('handles a buffer that is too small rather than throwing', () {
      final stats = computeLumaStats(Uint8List(10), _w, _h);
      expect(stats.mean, 0);
      expect(stats.stdDev, 0);
    });

    test('samples across columns, not down a single one', () {
      // A buffer that varies only by column would read as flat if the sampling
      // stride marched down one column.
      final stats = computeLumaStats(
        nv21(luma: (x, _) => (x * 4) % 256),
        _w,
        _h,
      );
      expect(stats.stdDev, greaterThan(10));
    });
  });

  group('thumbnail decoding', () {
    test('returns null for a buffer shorter than the declared frame', () async {
      expect(await decodeNv21Thumbnail(Uint8List(32), _w, _h), isNull);
      expect(await decodeLumaThumbnail(Uint8List(32), _w, _h), isNull);
    });

    test('returns null for a zero-sized frame', () async {
      expect(await decodeNv21Thumbnail(Uint8List(0), 0, 0), isNull);
    });

    test('decodes a well-formed buffer', () async {
      final image = await decodeLumaThumbnail(
        nv21(luma: (x, y) => (x + y) % 256),
        _w,
        _h,
      );
      expect(image, isNotNull);
      expect(image!.width, greaterThan(1));
      expect(image.height, greaterThan(1));
      image.dispose();
    });
  });
}
