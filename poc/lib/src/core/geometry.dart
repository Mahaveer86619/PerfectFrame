import 'dart:math' as math;

double saturate(double x) => x < 0 ? 0 : (x > 1 ? 1 : x);

/// Smoothstep between [a] and [b]. Works when [b] < [a], which several rules
/// rely on to express "lower is worse".
double sstep(double a, double b, double x) {
  if (a == b) return x >= b ? 1 : 0;
  final t = saturate((x - a) / (b - a));
  return t * t * (3 - 2 * t);
}

double degToRad(double d) => d * math.pi / 180.0;
double radToDeg(double r) => r * 180.0 / math.pi;

/// Wraps an angle into [-pi, pi).
double wrapPi(double a) {
  var x = (a + math.pi) % (2 * math.pi);
  if (x < 0) x += 2 * math.pi;
  return x - math.pi;
}

/// Blends two angles along the shortest arc, so the complementary filter does
/// not spike when the accelerometer estimate crosses +/-pi.
double blendAngle(double from, double to, double t) =>
    wrapPi(from + wrapPi(to - from) * t);

/// A rectangle in normalised preview space: 0..1 on both axes, origin top-left.
class NormRect {
  const NormRect(this.left, this.top, this.right, this.bottom);

  final double left;
  final double top;
  final double right;
  final double bottom;

  double get width => right - left;
  double get height => bottom - top;
  double get area => width * height;
  double get centerX => (left + right) / 2;
  double get centerY => (top + bottom) / 2;
  NormOffset get center => NormOffset(centerX, centerY);

  NormRect clamped() => NormRect(
    saturate(left),
    saturate(top),
    saturate(right),
    saturate(bottom),
  );

  NormRect inflated(double factor) {
    final dw = width * (factor - 1) / 2;
    final dh = height * (factor - 1) / 2;
    return NormRect(left - dw, top - dh, right + dw, bottom + dh);
  }

  bool contains(NormOffset p) =>
      p.x >= left && p.x <= right && p.y >= top && p.y <= bottom;

  double intersectionOverUnion(NormRect other) {
    final iw = math.min(right, other.right) - math.max(left, other.left);
    final ih = math.min(bottom, other.bottom) - math.max(top, other.top);
    if (iw <= 0 || ih <= 0) return 0;
    final inter = iw * ih;
    final union = area + other.area - inter;
    return union <= 0 ? 0 : inter / union;
  }

  @override
  String toString() =>
      'NormRect(${left.toStringAsFixed(3)}, '
      '${top.toStringAsFixed(3)}, ${right.toStringAsFixed(3)}, '
      '${bottom.toStringAsFixed(3)})';

  @override
  bool operator ==(Object other) =>
      other is NormRect &&
      other.left == left &&
      other.top == top &&
      other.right == right &&
      other.bottom == bottom;

  @override
  int get hashCode => Object.hash(left, top, right, bottom);
}

class NormOffset {
  const NormOffset(this.x, this.y);

  final double x;
  final double y;

  double distanceTo(NormOffset other) {
    final dx = x - other.x;
    final dy = y - other.y;
    return math.sqrt(dx * dx + dy * dy);
  }

  @override
  String toString() =>
      'NormOffset(${x.toStringAsFixed(3)}, ${y.toStringAsFixed(3)})';

  @override
  bool operator ==(Object other) =>
      other is NormOffset && other.x == x && other.y == y;

  @override
  int get hashCode => Object.hash(x, y);
}

/// The four rule-of-thirds intersections in normalised space.
const List<NormOffset> kThirdIntersections = [
  NormOffset(1 / 3, 1 / 3),
  NormOffset(2 / 3, 1 / 3),
  NormOffset(1 / 3, 2 / 3),
  NormOffset(2 / 3, 2 / 3),
];

/// Diagonal of the normalised unit square, used to scale thirds distances.
final double kNormDiagonal = math.sqrt(2.0);
