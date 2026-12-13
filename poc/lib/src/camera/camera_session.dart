import 'dart:async';
import 'dart:ui' show Size;

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:gal/gal.dart';
import 'package:sensors_plus/sensors_plus.dart';

import '../analysis/frame_analyzer.dart';
import '../analysis/models.dart';
import '../coach/coach_engine.dart';
import '../coach/tuning.dart';
import '../core/rolling.dart';
import '../sensors/attitude.dart';
import 'coordinate_transform.dart';
import 'input_image_adapter.dart';

const List<ResolutionPreset> kCyclableResolutions = [
  ResolutionPreset.low,
  ResolutionPreset.medium,
  ResolutionPreset.high,
  ResolutionPreset.veryHigh,
];

enum SessionStatus { idle, initialising, ready, permissionDenied, error }

class CameraSession extends ChangeNotifier {
  CameraSession();

  final CoachTuning tuning = CoachTuning();
  final PipelineMetrics metrics = PipelineMetrics();
  final AttitudeTracker _attitude = AttitudeTracker();
  final InputImageAdapter _adapter = const InputImageAdapter();
  final Stopwatch _clock = Stopwatch()..start();

  FrameAnalyzer? _analyzer;
  final CoachEngine _coach = CoachEngine();

  CameraController? _controller;
  List<CameraDescription> _cameras = const [];
  int _cameraIndex = 0;
  ResolutionPreset _resolution = ResolutionPreset.medium;

  StreamSubscription<AccelerometerEvent>? _accelSub;
  StreamSubscription<GyroscopeEvent>? _gyroSub;

  SessionStatus _status = SessionStatus.idle;
  String? _errorMessage;

  FrameAnalysis? _lastAnalysis;
  CoachState _coachState = CoachState.initial;
  CoordinateTransform? _lastTransform;
  String _formatLabel = '-';

  bool _busy = false;
  bool _streaming = false;
  int _pendingFrames = 0;
  Duration _lastAnalysisAt = Duration.zero;

  bool _showDebugHud = true;
  bool _showThirdsGrid = true;
  bool? _mirrorOverride;
  bool _capturing = false;
  String? _lastSaveMessage;

  CameraController? get controller => _controller;
  SessionStatus get status => _status;
  String? get errorMessage => _errorMessage;
  FrameAnalysis? get lastAnalysis => _lastAnalysis;
  CoachState get coachState => _coachState;
  DeviceAttitude get attitude => _attitude.current;
  CoordinateTransform? get lastTransform => _lastTransform;
  String get formatLabel => _formatLabel;
  bool get showDebugHud => _showDebugHud;
  bool get showThirdsGrid => _showThirdsGrid;
  bool get isCapturing => _capturing;
  String? get lastSaveMessage => _lastSaveMessage;
  ResolutionPreset get resolution => _resolution;
  bool get hasMultipleCameras => _cameras.length > 1;

  CameraDescription? get activeCamera =>
      _cameras.isEmpty ? null : _cameras[_cameraIndex];

  bool get isFrontFacing =>
      activeCamera?.lensDirection == CameraLensDirection.front;

  /// Whether the preview is treated as mirrored. Defaults to "front cameras
  /// are mirrored" but can be overridden at runtime, because whether
  /// `CameraPreview` actually mirrors varies by plugin backend — the PoC is
  /// meant to measure this rather than bake in a guess.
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
    } on CameraException catch (e) {
      if (e.code == 'CameraAccessDenied' ||
          e.code == 'CameraAccessDeniedWithoutPrompt') {
        _status = SessionStatus.permissionDenied;
        _errorMessage = 'Camera permission denied.';
        notifyListeners();
        return;
      }
      _fail('${e.code}: ${e.description ?? ''}');
    } catch (e) {
      _fail('$e');
    }
  }

  Future<void> _openCamera() async {
    await _disposeController();

    final controller = CameraController(
      _cameras[_cameraIndex],
      _resolution,
      enableAudio: false,
      imageFormatGroup: ImageFormatGroup.nv21,
    );
    _controller = controller;

    await controller.initialize();
    _coach.reset();
    _analyzer?.resetTracking();
    metrics.reset();

    await controller.startImageStream(_onFrame);
    _streaming = true;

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
      _formatLabel =
          '${image.format.group.name} x${image.planes.length} '
          '${image.width}x${image.height}';

      final input = _adapter.build(image, rotation);
      if (input == null) {
        _formatLabel = 'unsupported: ${image.format.group.name}';
        return;
      }

      final analysis = await _analyzer!.analyze(
        image: input,
        transform: transform,
        timestamp: timestamp,
      );
      _lastAnalysis = analysis;
      _coachState = _coach.update(
        analysis: analysis,
        attitude: _attitude.current,
        now: _clock.elapsed,
      );
    } catch (e) {
      _errorMessage = 'analysis: $e';
    } finally {
      metrics.recordAnalysisEnd(
        DateTime.now().difference(started).inMicroseconds / 1000.0,
      );
      _pendingFrames--;
      _busy = false;
      notifyListeners();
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

  void toggleMirrorOverride() {
    _mirrorOverride = !mirrorPreview;
    notifyListeners();
  }

  void clearMirrorOverride() {
    _mirrorOverride = null;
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

  void onTuningChanged() => notifyListeners();

  /// Capturing while an image stream is running is unreliable on Android, so
  /// the stream is stopped for the duration and restarted afterwards.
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

      // Writing into a named album needs the broader grant on older Android.
      if (!await Gal.hasPermission(toAlbum: true)) {
        await Gal.requestPermission(toAlbum: true);
      }
      await Gal.putImage(file.path, album: 'PerfectFrame');
      _lastSaveMessage = 'Saved to gallery';
    } catch (e) {
      _lastSaveMessage = 'Save failed: $e';
    } finally {
      final controller = _controller;
      if (controller != null && !_streaming) {
        try {
          await controller.startImageStream(_onFrame);
          _streaming = true;
        } catch (_) {
          // Leaving the stream stopped degrades to a plain camera rather than
          // taking the screen down.
        }
      }
      _capturing = false;
      notifyListeners();
    }
  }

  Future<void> handleAppPaused() async {
    await _disposeController();
    notifyListeners();
  }

  Future<void> handleAppResumed() async {
    if (_cameras.isEmpty) {
      await initialise();
    } else {
      await _openCamera();
    }
  }

  void _fail(String message) {
    _status = SessionStatus.error;
    _errorMessage = message;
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
    _disposeController();
    _analyzer?.dispose();
    super.dispose();
  }
}
