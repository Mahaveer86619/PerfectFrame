import 'dart:math' as math;

import '../core/geometry.dart';
import '../core/rolling.dart';

class DeviceAttitude {
  const DeviceAttitude({
    required this.rollRad,
    required this.pitchRad,
    required this.shakeEnergy,
    required this.hasData,
  });

  static const DeviceAttitude zero = DeviceAttitude(
    rollRad: 0,
    pitchRad: 0,
    shakeEnergy: 0,
    hasData: false,
  );

  /// Counter-clockwise rotation about the screen normal. Positive means the top
  /// of the phone has tilted to the left.
  final double rollRad;

  /// Negative when the rear camera points downward; -90 degrees is flat on a
  /// table facing up.
  final double pitchRad;

  /// Gyroscope RMS over the recent window, in rad/s.
  final double shakeEnergy;

  final bool hasData;

  double get rollDegrees => radToDeg(rollRad);
  double get pitchDegrees => radToDeg(pitchRad);
}

/// Complementary filter over the accelerometer and gyroscope.
///
/// Accelerometer-only roll is far too noisy to display as a number, and the
/// level readout is something the user stares at directly.
class AttitudeTracker {
  AttitudeTracker({this.alpha = 0.98});

  /// Weight given to the integrated gyroscope versus the accelerometer.
  final double alpha;

  final RollingWindow<double> _gyroMagnitude = RollingWindow<double>(50);

  double _roll = 0;
  double _pitch = 0;
  bool _seeded = false;
  Duration? _lastGyro;

  DeviceAttitude get current => DeviceAttitude(
    rollRad: _roll,
    pitchRad: _pitch,
    shakeEnergy: _gyroMagnitude.rms,
    hasData: _seeded,
  );

  void reset() {
    _seeded = false;
    _lastGyro = null;
    _roll = 0;
    _pitch = 0;
    _gyroMagnitude.clear();
  }

  /// [x], [y], [z] in m/s^2, including gravity. Upright portrait reads roughly
  /// (0, 9.8, 0).
  void onAccelerometer(double x, double y, double z) {
    final magnitude = math.sqrt(x * x + y * y + z * z);
    // Under strong linear acceleration the vector is no longer gravity, so the
    // tilt estimate it yields is meaningless.
    if (magnitude < 4.0 || magnitude > 15.0) return;

    final rollAccel = math.atan2(x, y);
    final pitchAccel = math.atan2(-z, math.sqrt(x * x + y * y));

    if (!_seeded) {
      _roll = rollAccel;
      _pitch = pitchAccel;
      _seeded = true;
      return;
    }
    _roll = blendAngle(_roll, rollAccel, 1 - alpha);
    _pitch = blendAngle(_pitch, pitchAccel, 1 - alpha);
  }

  /// [x], [y], [z] in rad/s, right-handed about the device axes.
  void onGyroscope(double x, double y, double z, Duration timestamp) {
    _gyroMagnitude.add(math.sqrt(x * x + y * y + z * z));

    final last = _lastGyro;
    _lastGyro = timestamp;
    if (last == null || !_seeded) return;

    final dt = (timestamp - last).inMicroseconds / 1e6;
    // Large gaps mean the stream stalled; integrating across one would fling
    // the estimate somewhere arbitrary.
    if (dt <= 0 || dt > 0.25) return;

    // Roll is rotation about +z and pitch about +x, both positive by the
    // right-hand rule, matching the signs of the accelerometer estimates above.
    _roll = wrapPi(_roll + z * dt);
    _pitch = wrapPi(_pitch + x * dt);
  }
}
