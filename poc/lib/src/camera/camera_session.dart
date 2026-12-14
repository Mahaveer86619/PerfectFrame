import 'dart:async';
import 'dart:ui' as ui show Image;
import 'dart:ui' show Size;

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:gal/gal.dart';
import 'package:sensors_plus/sensors_plus.dart';
import 'package:share_plus/share_plus.dart';

import '../analysis/frame_analyzer.dart';
import '../analysis/models.dart';
import '../coach/coach_engine.dart';
import '../coach/tuning.dart';
import '../core/rolling.dart';
import '../diagnostics/device_report.dart';
import '../diagnostics/diagnostic_log.dart';
import '../diagnostics/nv21_preview.dart';
import '../sensors/attitude.dart';
import 'coordinate_transform.dart';
import 'input_image_adapter.dart';

const List<ResolutionPreset> kCyclableResolutions = [
  ResolutionPreset.low,
  ResolutionPreset.medium,
  ResolutionPreset.high,
  ResolutionPreset.veryHigh,
];

/// Which format to request from the camera. Switchable at runtime so a device
/// whose NV21 output is not what it claims can be caught by comparison.
enum AnalysisFormat {
  nv21('NV21 direct', ImageFormatGroup.nv21),
  yuv420('YUV420 converted', ImageFormatGroup.yuv420);

  const AnalysisFormat(this.label, this.group);
  final String label;
  final ImageFormatGroup group;
}

enum SessionStatus { idle, initialising, ready, permissionDenied, error }

class CameraSession extends ChangeNotifier {
  CameraSession();

  final CoachTuning tuning = CoachTuning();
  final PipelineMetrics metrics = PipelineMetrics();
  final DiagnosticLog log = DiagnosticLog();

  final AttitudeTracker _attitude = AttitudeTracker();
  final InputImageAdapter _adapter = const InputImageAdapter();
  final Stopwatch _clock = Stopwatch()..start();
  final CoachEngine _coach = CoachEngine();

  FrameAnalyzer? _analyzer;
  CameraController? _controller;
  List<CameraDescription> _cameras = const [];
  int _cameraIndex = 0;
  ResolutionPreset _resolution = ResolutionPreset.medium;
  AnalysisFormat _format = AnalysisFormat.nv21;

  StreamSubscription<AccelerometerEvent>? _accelSub;
  StreamSubscription<GyroscopeEvent>? _gyroSub;

  SessionStatus _status = SessionStatus.idle;
  String? _errorMessage;

  FrameAnalysis? _lastAnalysis;
  CoachState _coachState = CoachState.initial;
  CoordinateTransform? _lastTransform;

  String? _lastAnalysisError;
  int _analysisErrorCount = 0;
  LumaStats? _lastLuma;

  bool _busy = false;
  bool _streaming = false;
  int _pendingFrames = 0;
  Duration _lastAnalysisAt = Duration.zero;

  bool _showDebugHud = true;
  bool _showThirdsGrid = true;
  bool _showInputPreview = false;
  bool _lumaOnlyPreview = false;
  ui.Image? _inputThumbnail;
  Duration _lastThumbnailAt = Duration.zero;

  bool? _mirrorOverride;
  bool _capturing = false;
  bool _releasedForBackground = false;
  bool _autoSwitchedFormat = false;
  String? _lastSaveMessage;

  CameraController? get controller => _controller;
  SessionStatus get status => _status;
  String? get errorMessage => _errorMessage;
  FrameAnalysis? get lastAnalysis => _lastAnalysis;
  CoachState get coachState => _coachState;
  DeviceAttitude get attitude => _attitude.current;
  CoordinateTransform? get lastTransform => _lastTransform;
  String? get lastAnalysisError => _lastAnalysisError;
  int get analysisErrorCount => _analysisErrorCount;
  LumaStats? get lastLuma => _lastLuma;
  ui.Image? get inputThumbnail => _inputThumbnail;
  bool get showInputPreview => _showInputPreview;
  bool get lumaOnlyPreview => _lumaOnlyPreview;
  bool get showDebugHud => _showDebugHud;
  bool get showThirdsGrid => _showThirdsGrid;
  bool get isCapturing => _capturing;
  String? get lastSaveMessage => _lastSaveMessage;
  ResolutionPreset get resolution => _resolution;
  AnalysisFormat get format => _format;
  bool get hasMultipleCameras => _cameras.length > 1;

  String get formatLabel {
    final input = _lastAnalysis?.diagnostics.input;
    if (input == null) return '-';
    return '${input.label} ${input.rawWidth}x${input.rawHeight}';
  }

  CameraDescription? get activeCamera =>
      _cameras.isEmpty ? null : _cameras[_cameraIndex];

  bool get isFrontFacing =>
      activeCamera?.lensDirection == CameraLensDirection.front;

  bool get mirrorPreview => _mirrorOverride ?? isFrontFacing;
  bool get mirrorIsOverridden => _mirrorOverride != null;

  Future<void> initialise() async {
    _status = SessionStatus.initialising;
    _errorMessage = null;
    notifyListeners();

    try {
      _cameras = await availableCameras();
      if (_cameras.isEmpty) {
        _fail('No cameras reported by the platform.');
        return;
      }
      _analyzer ??= FrameAnalyzer();
      _startSensors();
      await _openCamera();
    } on CameraException catch (e, s) {
      log.error('camera.initialise', e, s);
      if (e.code == 'CameraAccessDenied' ||
          e.code == 'CameraAccessDeniedWithoutPrompt') {
        _status = SessionStatus.permissionDenied;
        _errorMessage = 'Camera permission denied.';
        notifyListeners();
        return;
      }
      _fail('${e.code}: ${e.description ?? ''}');
    } catch (e, s) {
      log.error('camera.initialise', e, s);
      _fail('$e');
    }
  }

  Future<void> _openCamera() async {
    await _disposeController();

    final camera = _cameras[_cameraIndex];
    final controller = CameraController(
      camera,
      _resolution,
      enableAudio: false,
      imageFormatGroup: _format.group,
    );
    _controller = controller;

    await controller.initialize();
    _coach.reset();
    _analyzer?.resetTracking();
    metrics.reset();
    _lastAnalysisError = null;
    _analysisErrorCount = 0;

    await controller.startImageStream(_onFrame);
    _streaming = true;

    log.event(
      'CAMERA',
      'opened lens=${camera.lensDirection.name} '
          'sensor=${camera.sensorOrientation} '
          'resolution=${_resolution.name} '
          'requested=${_format.group.name} '
          'preview=${controller.value.previewSize}',
    );

    _status = SessionStatus.ready;
    notifyListeners();
  }

  void _startSensors() {
    _accelSub ??= accelerometerEventStream().listen((e) {
      _attitude.onAccelerometer(e.x, e.y, e.z);
    });
    _gyroSub ??= gyroscopeEventStream().listen((e) {
      _attitude.onGyroscope(e.x, e.y, e.z, _clock.elapsed);
    });
  }

  void _onFrame(CameraImage image) {
    metrics.recordReceived();

    final now = _clock.elapsed;
    final sinceLast = now - _lastAnalysisAt;

    // Drop rather than queue. A backed-up queue produces advice about a scene
    // that no longer exists, which is worse than no advice.
    if (_busy || sinceLast.inMilliseconds < tuning.frameIntervalMs) {
      metrics.recordDropped();
      return;
    }

    final controller = _controller;
    final camera = activeCamera;
    if (controller == null || camera == null) return;

    _busy = true;
    _pendingFrames++;
    metrics.observeQueueDepth(_pendingFrames);
    _lastAnalysisAt = now;
    metrics.recordAnalysisStart(now);

    unawaited(_analyzeFrame(image, controller, camera, now));
  }

  Future<void> _analyzeFrame(
    CameraImage image,
    CameraController controller,
    CameraDescription camera,
    Duration timestamp,
  ) async {
    final started = DateTime.now();
    try {
      final rotation = CoordinateTransform.rotationForCamera(
        camera: camera,
        deviceOrientation: controller.value.deviceOrientation,
      );
      final transform = CoordinateTransform(
        rawImageSize: Size(image.width.toDouble(), image.height.toDouble()),
        rotationDegrees: rotation,
        mirrorHorizontally: mirrorPreview,
      );
      _lastTransform = transform;

      final adapted = _adapter.build(image, rotation);

      // A single-plane NV21 buffer carries no stride we can correct for, so a
      // length that disagrees with the frame geometry means the rows are padded
      // and the image is sheared. Measured on an Infinix X6731: padded at
      // 720x480, exact at 1280x720. The three-plane path reports its strides,
      // so converting is the only way to be sure.
      if (!adapted.lengthMatches &&
          adapted.sourceFormat == 'nv21' &&
          !_autoSwitchedFormat) {
        _autoSwitchedFormat = true;
        log.event(
          'FORMAT',
          'NV21 is ${adapted.bytesLength} bytes but '
              '${image.width}x${image.height} needs ${adapted.bytesExpected}; '
              'rows are padded. Switching to YUV420 conversion.',
        );
        unawaited(setFormat(AnalysisFormat.yuv420));
        return;
      }

      final input = InputDiagnostics(
        label: adapted.label,
        bytesLength: adapted.bytesLength,
        bytesExpected: adapted.bytesExpected,
        bytesPerRow: adapted.bytesPerRow,
        rotationDegrees: rotation,
        mirrored: mirrorPreview,
        rawWidth: image.width,
        rawHeight: image.height,
      );

      final nv21 = _nv21BytesOf(image, adapted);
      if (nv21 != null) {
        _lastLuma = computeLumaStats(nv21, image.width, image.height);
        await _maybeUpdateThumbnail(nv21, image.width, image.height);
      }

      final analysis = await _analyzer!.analyze(
        image: adapted.image,
        transform: transform,
        timestamp: timestamp,
        input: input,
        faceInterval: tuning.faceDetectionInterval,
      );
      _lastAnalysis = analysis;
      _coachState = _coach.update(
        analysis: analysis,
        attitude: _attitude.current,
        now: _clock.elapsed,
      );

      final diagnostics = analysis.diagnostics;
      if (diagnostics.hasError) {
        _analysisErrorCount++;
        _lastAnalysisError = diagnostics.objectError ?? diagnostics.faceError;
      }
      _logFrame(analysis);
    } on AdapterFailure catch (e) {
      _analysisErrorCount++;
      _lastAnalysisError = 'adapter: $e';
      log.error('adapter', e);
    } catch (e, s) {
      _analysisErrorCount++;
      _lastAnalysisError = '$e';
      log.error('analyze', e, s);
    } finally {
      metrics.recordAnalysisEnd(
        DateTime.now().difference(started).inMicroseconds / 1000.0,
      );
      // Never below zero: reopening the camera mid-analysis (the automatic
      // format switch does exactly that) resets the counter underneath this
      // frame, and decrementing past zero left it permanently off by one, so
      // the queue-depth reading silently stopped meaning anything.
      if (_pendingFrames > 0) _pendingFrames--;
      _busy = false;
      notifyListeners();
    }
  }

  void _logFrame(FrameAnalysis analysis) {
    if (!log.isEnabled) return;
    final d = analysis.diagnostics;
    final input = d.input;
    final subject = analysis.subject;
    final attitude = _attitude.current;
    final luma = _lastLuma;

    final buffer = StringBuffer()
      ..write('id=${analysis.frameId} ')
      ..write('rot=${input.rotationDegrees} ')
      ..write('mir=${input.mirrored ? 1 : 0} ')
      ..write('fmt=${input.label} ')
      ..write('size=${input.rawWidth}x${input.rawHeight} ')
      ..write('bytes=${input.bytesLength}/${input.bytesExpected}')
      ..write(input.lengthMatches ? ' ' : '[MISMATCH] ')
      ..write('bpr=${input.bytesPerRow} ')
      ..write('luma=${luma ?? "-"}')
      ..write(luma != null && luma.looksBlank ? '[BLANK] ' : ' ')
      ..write('obj=${d.objectMs.toStringAsFixed(1)}ms')
      ..write('(${analysis.objects.length}) ')
      ..write(
        d.faceReused
            ? 'face=reused'
            : 'face=${d.faceMs.toStringAsFixed(1)}ms',
      )
      ..write('(${analysis.faces.length}) ')
      ..write('faces=[${analysis.faces.map(_describeBox).join(" ")}] ')
      ..write('subj=${subject == null ? "none" : _describeSubject(subject)} ')
      ..write('roll=${attitude.rollDegrees.toStringAsFixed(1)} ')
      ..write('pit=${attitude.pitchDegrees.toStringAsFixed(1)} ')
      ..write('score=${_coachState.score.toStringAsFixed(0)} ')
      ..write('tip=${_coachState.tip?.tip ?? "-"}');

    log.frame(buffer.toString());

    if (d.objectError != null) {
      log.event('DETECTOR', 'object failed: ${d.objectError}');
    }
    if (d.faceError != null) {
      log.event('DETECTOR', 'face failed: ${d.faceError}');
    }
  }

  /// Face boxes in preview space. Logged so front-camera mirroring can be
  /// checked from the file: a centred face must report a centre near 0.5, and
  /// a face held to one side must report the same side the user sees.
  String _describeBox(FaceInfo face) {
    final b = face.bbox;
    return '${b.centerX.toStringAsFixed(2)},${b.centerY.toStringAsFixed(2)}'
        '/${b.width.toStringAsFixed(2)}';
  }

  String _describeSubject(Subject subject) {
    final box = subject.bbox;
    return '${subject.label ?? subject.source.name}'
        '@${box.left.toStringAsFixed(2)},${box.top.toStringAsFixed(2)}'
        '-${box.right.toStringAsFixed(2)},${box.bottom.toStringAsFixed(2)}'
        ' conf=${subject.confidence.toStringAsFixed(2)}';
  }

  /// The exact buffer handed to ML Kit, when it is NV21. Used for the luma
  /// statistics and the input thumbnail.
  Uint8List? _nv21BytesOf(CameraImage image, AdaptedImage adapted) {
    if (adapted.sourceFormat == 'nv21' && image.planes.length == 1) {
      return image.planes.first.bytes;
    }
    if (adapted.converted) {
      return InputImageAdapter.yuv420ToNv21(image);
    }
    return null;
  }

  Future<void> _maybeUpdateThumbnail(
    Uint8List nv21,
    int width,
    int height,
  ) async {
    if (!_showInputPreview) return;
    final now = _clock.elapsed;
    if (now - _lastThumbnailAt < const Duration(milliseconds: 500)) return;
    _lastThumbnailAt = now;

    final image = _lumaOnlyPreview
        ? await decodeLumaThumbnail(nv21, width, height)
        : await decodeNv21Thumbnail(nv21, width, height);
    if (image != null) {
      _inputThumbnail?.dispose();
      _inputThumbnail = image;
    }
  }

  Future<bool> toggleLogging() async {
    if (log.isEnabled) {
      await log.disable();
      notifyListeners();
      return false;
    }
    final header = await buildLogHeader(cameras: _cameras);
    final started = await log.enable(header);
    if (started) {
      final camera = activeCamera;
      log.event(
        'STATE',
        'lens=${camera?.lensDirection.name} '
            'sensor=${camera?.sensorOrientation} '
            'resolution=${_resolution.name} '
            'format=${_format.name} '
            'mirror=$mirrorPreview'
            '${mirrorIsOverridden ? "(forced)" : ""} '
            'targetFps=${tuning.targetAnalysisFps}',
      );
      if (_lastAnalysisError != null) {
        log.event('STATE', 'last error before logging: $_lastAnalysisError');
      }
    }
    notifyListeners();
    return started;
  }

  Future<String?> shareLog() async {
    await log.flush();
    final files = await log.listLogs();
    if (files.isEmpty) return 'No log files yet. Turn logging on first.';
    try {
      await SharePlus.instance.share(
        ShareParams(
          files: files.take(3).map((f) => XFile(f.path)).toList(),
          subject: 'PerfectFrame PoC diagnostic log',
          text: 'PerfectFrame PoC $kPocBuild diagnostic log',
        ),
      );
      return null;
    } catch (e) {
      return 'Share failed: $e';
    }
  }

  Future<void> switchCamera() async {
    if (_cameras.length < 2) return;
    _cameraIndex = (_cameraIndex + 1) % _cameras.length;
    _mirrorOverride = null;
    await _openCamera();
  }

  Future<void> cycleResolution() async {
    final i = kCyclableResolutions.indexOf(_resolution);
    _resolution = kCyclableResolutions[(i + 1) % kCyclableResolutions.length];
    await _openCamera();
  }

  Future<void> setFormat(AnalysisFormat format, {bool manual = true}) async {
    if (format == _format) return;
    _format = format;
    // A deliberate choice overrides the automatic one, so the user can still
    // select NV21 to compare even after it was switched away from.
    if (manual) _autoSwitchedFormat = true;
    log.event('STATE', 'format switched to ${format.name}');
    await _openCamera();
  }

  void toggleMirrorOverride() {
    _mirrorOverride = !mirrorPreview;
    log.event('STATE', 'mirror forced to $_mirrorOverride');
    notifyListeners();
  }

  void clearMirrorOverride() {
    _mirrorOverride = null;
    log.event('STATE', 'mirror override cleared');
    notifyListeners();
  }

  void toggleDebugHud() {
    _showDebugHud = !_showDebugHud;
    notifyListeners();
  }

  void toggleThirdsGrid() {
    _showThirdsGrid = !_showThirdsGrid;
    notifyListeners();
  }

  void toggleInputPreview() {
    _showInputPreview = !_showInputPreview;
    if (!_showInputPreview) {
      _inputThumbnail?.dispose();
      _inputThumbnail = null;
    }
    notifyListeners();
  }

  void toggleLumaOnlyPreview() {
    _lumaOnlyPreview = !_lumaOnlyPreview;
    notifyListeners();
  }

  void onTuningChanged() => notifyListeners();

  Future<void> capture() async {
    final controller = _controller;
    if (controller == null || _capturing) return;

    _capturing = true;
    notifyListeners();
    try {
      if (_streaming) {
        await controller.stopImageStream();
        _streaming = false;
      }
      final file = await controller.takePicture();

      if (!await Gal.hasPermission(toAlbum: true)) {
        await Gal.requestPermission(toAlbum: true);
      }
      await Gal.putImage(file.path, album: 'PerfectFrame');
      _lastSaveMessage = 'Saved to gallery';
      log.event('CAPTURE', 'saved ${file.path}');
    } catch (e, s) {
      _lastSaveMessage = 'Save failed: $e';
      log.error('capture', e, s);
    } finally {
      final controller = _controller;
      if (controller != null && !_streaming) {
        try {
          await controller.startImageStream(_onFrame);
          _streaming = true;
        } catch (e) {
          log.error('capture.restartStream', e);
        }
      }
      _capturing = false;
      notifyListeners();
    }
  }

  Future<void> handleAppPaused() async {
    if (_releasedForBackground) return;
    _releasedForBackground = true;
    log.event('LIFECYCLE', 'paused, releasing camera');
    await log.flush();
    await _disposeController();
    notifyListeners();
  }

  Future<void> handleAppResumed() async {
    // Resume fires for transient overlays too. Reopening a camera that was
    // never released costs a second of black preview for nothing.
    if (!_releasedForBackground) return;
    _releasedForBackground = false;
    log.event('LIFECYCLE', 'resumed, reopening camera');
    try {
      if (_cameras.isEmpty) {
        await initialise();
      } else {
        await _openCamera();
      }
    } catch (e, s) {
      log.error('resume', e, s);
      _fail('resume failed: $e');
    }
  }

  void _fail(String message) {
    _status = SessionStatus.error;
    _errorMessage = message;
    log.event('STATE', 'failed: $message');
    notifyListeners();
  }

  Future<void> _disposeController() async {
    final controller = _controller;
    _controller = null;
    _streaming = false;
    _busy = false;
    _pendingFrames = 0;
    if (controller == null) return;
    try {
      if (controller.value.isStreamingImages) {
        await controller.stopImageStream();
      }
    } catch (_) {
      // Already torn down.
    }
    await controller.dispose();
  }

  @override
  void dispose() {
    _accelSub?.cancel();
    _gyroSub?.cancel();
    _inputThumbnail?.dispose();
    unawaited(log.disable());
    _disposeController();
    _analyzer?.dispose();
    super.dispose();
  }
}
