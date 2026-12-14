import 'package:camera/camera.dart';
import 'package:device_info_plus/device_info_plus.dart';

const String kPocBuild = 'poc-v0.3.0';

/// Header block written at the top of every diagnostic log, so a shared file
/// is self-describing without having to ask what it came from.
Future<List<String>> buildLogHeader({
  required List<CameraDescription> cameras,
}) async {
  final lines = <String>[
    '=== PerfectFrame PoC diagnostic log ===',
    'build        $kPocBuild',
    'started      ${DateTime.now().toIso8601String()}',
  ];

  try {
    final info = await DeviceInfoPlugin().androidInfo;
    lines.addAll([
      'device       ${info.manufacturer} ${info.model} (${info.device})',
      'android      ${info.version.release} (SDK ${info.version.sdkInt})',
      'hardware     ${info.hardware} / ${info.board}',
      'abis         ${info.supportedAbis.join(", ")}',
      'physical     ${info.isPhysicalDevice}',
    ]);
  } catch (e) {
    lines.add('device       unavailable: $e');
  }

  lines.add('cameras');
  for (var i = 0; i < cameras.length; i++) {
    final c = cameras[i];
    lines.add(
      '  [$i] ${c.lensDirection.name.padRight(8)} '
      'sensor=${c.sensorOrientation}  name=${c.name}',
    );
  }

  lines.addAll([
    '',
    'FRAME columns:',
    '  id        frame counter',
    '  rot       rotation handed to ML Kit',
    '  mir       whether coordinates are mirrored',
    '  fmt       delivered format, and whether it was converted',
    '  bytes     actual buffer length / length NV21 requires',
    '  obj       object detector time, and result count',
    '  face      face detector time, and result count',
    '  subj      chosen subject',
    '  roll/pit  filtered attitude in degrees',
    '  tip       displayed tip, if any',
    '',
  ]);
  return lines;
}
