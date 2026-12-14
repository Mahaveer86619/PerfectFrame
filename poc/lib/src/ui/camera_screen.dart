import 'dart:async';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../camera/camera_session.dart';
import '../coach/coach_engine.dart';
import 'debug_hud.dart';
import 'input_preview_panel.dart';
import 'overlay_painter.dart';
import 'score_ring.dart';
import 'tip_card.dart';
import 'tuning_sheet.dart';

class CameraScreen extends StatefulWidget {
  const CameraScreen({super.key});

  @override
  State<CameraScreen> createState() => _CameraScreenState();
}

class _CameraScreenState extends State<CameraScreen>
    with WidgetsBindingObserver {
  final CameraSession _session = CameraSession();

  CoachState? _seenState;
  bool _satisfiedFlash = false;
  Timer? _flashTimer;
  Timer? _snackTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _session.addListener(_onSessionChanged);
    _session.initialise();
  }

  @override
  void dispose() {
    _flashTimer?.cancel();
    _snackTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _session.removeListener(_onSessionChanged);
    _session.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
      case AppLifecycleState.detached:
        _session.handleAppPaused();
      case AppLifecycleState.resumed:
        _session.handleAppResumed();
      case AppLifecycleState.inactive:
        // Android reports inactive for transient overlays — the screenshot
        // animation, the notification shade, the volume panel. Releasing the
        // camera here blanks the preview for a second every single time, which
        // is exactly what made the app unscreenshotable.
        break;
    }
  }

  void _onSessionChanged() {
    final state = _session.coachState;
    if (!identical(state, _seenState)) {
      _seenState = state;
      if (state.justSatisfied) _onTipSatisfied();
    }
    if (mounted) setState(() {});
  }

  void _onTipSatisfied() {
    HapticFeedback.lightImpact();
    _flashTimer?.cancel();
    setState(() => _satisfiedFlash = true);
    _flashTimer = Timer(const Duration(milliseconds: 900), () {
      if (mounted) setState(() => _satisfiedFlash = false);
    });
  }

  Future<void> _capture() async {
    await _session.capture();
    final message = _session.lastSaveMessage;
    if (!mounted || message == null) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          duration: const Duration(seconds: 2),
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  void _openTuning() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => TuningSheet(session: _session),
    ).whenComplete(() {
      if (mounted) setState(() {});
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(child: _buildBody()),
    );
  }

  Widget _buildBody() {
    switch (_session.status) {
      case SessionStatus.idle:
      case SessionStatus.initialising:
        return const Center(child: CircularProgressIndicator());
      case SessionStatus.permissionDenied:
        return _message(
          'Camera permission denied',
          'Grant camera access in system settings, then reopen the app.',
          onRetry: _session.initialise,
        );
      case SessionStatus.error:
        return _message(
          'Camera unavailable',
          _session.errorMessage ?? 'Unknown error',
          onRetry: _session.initialise,
        );
      case SessionStatus.ready:
        return _buildCamera();
    }
  }

  Widget _message(String title, String detail, {VoidCallback? onRetry}) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              title,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 18,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              detail,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white70, fontSize: 13),
            ),
            if (onRetry != null) ...[
              const SizedBox(height: 18),
              FilledButton(onPressed: onRetry, child: const Text('Retry')),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildCamera() {
    final controller = _session.controller;
    if (controller == null || !controller.value.isInitialized) {
      return const Center(child: CircularProgressIndicator());
    }

    final coach = _session.coachState;
    final attitude = _session.attitude;
    final tip = coach.tip;

    // The preview is letterboxed rather than cropped to fill, so the painter's
    // canvas is exactly the preview rectangle. Getting cover-fit cropping maths
    // wrong would look like a detection-mapping bug, which is the one thing
    // this PoC must not confuse itself about.
    final orientation = MediaQuery.of(context).orientation;
    final sensorRatio = controller.value.aspectRatio;
    final displayRatio = orientation == Orientation.portrait
        ? 1 / sensorRatio
        : sensorRatio;

    return Stack(
      children: [
        Positioned.fill(
          child: Center(
            child: AspectRatio(
              aspectRatio: displayRatio,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  CameraPreview(controller),
                  CustomPaint(
                    painter: OverlayPainter(
                      analysis: _session.lastAnalysis,
                      rollRadians: attitude.rollRad,
                      horizonActive:
                          attitude.hasData && attitude.pitchDegrees.abs() <= 60,
                      showThirds: _session.showThirdsGrid,
                      fix: tip?.fix,
                      satisfied: _satisfiedFlash,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        Positioned(
          top: 8,
          right: 8,
          child: Column(
            children: [
              _roundButton(
                icon: _session.showDebugHud
                    ? Icons.bug_report
                    : Icons.bug_report_outlined,
                onTap: _session.toggleDebugHud,
              ),
              const SizedBox(height: 8),
              _roundButton(icon: Icons.tune, onTap: _openTuning),
              const SizedBox(height: 8),
              _roundButton(
                icon: Icons.photo_size_select_large,
                label: _session.resolution.name,
                onTap: _session.cycleResolution,
              ),
            ],
          ),
        ),
        if (_session.showDebugHud)
          Positioned(
            top: 8,
            left: 8,
            width: 272,
            child: DebugHud(session: _session),
          ),
        if (_session.showInputPreview)
          Positioned(
            right: 8,
            bottom: 150,
            child: InputPreviewPanel(session: _session),
          ),
        if (_session.log.isEnabled)
          Positioned(
            top: 8,
            right: 64,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: Colors.red.withValues(alpha: 0.75),
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Text(
                'REC',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: Column(
            children: [
              TipCard(tip: tip, satisfied: _satisfiedFlash),
              const SizedBox(height: 14),
              Padding(
                padding: const EdgeInsets.only(bottom: 18),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    _roundButton(
                      icon: Icons.grid_3x3,
                      active: _session.showThirdsGrid,
                      onTap: _session.toggleThirdsGrid,
                    ),
                    ScoreShutter(
                      score: coach.score,
                      threshold: _session.tuning.shutterGlowScore,
                      busy: _session.isCapturing,
                      onPressed: _capture,
                    ),
                    _roundButton(
                      icon: Icons.cameraswitch,
                      onTap: _session.hasMultipleCameras
                          ? _session.switchCamera
                          : null,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _roundButton({
    required IconData icon,
    VoidCallback? onTap,
    bool active = false,
    String? label,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: label == null ? 10 : 8,
          vertical: 10,
        ),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.5),
          borderRadius: BorderRadius.circular(22),
          border: active
              ? Border.all(color: const Color(0xFF4ADE80), width: 1.5)
              : null,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 20,
              color: onTap == null
                  ? Colors.white30
                  : (active ? const Color(0xFF4ADE80) : Colors.white),
            ),
            if (label != null)
              Text(
                label,
                style: const TextStyle(color: Colors.white70, fontSize: 8.5),
              ),
          ],
        ),
      ),
    );
  }
}
