import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../analysis/models.dart';
import '../coach/verdict.dart';
import '../core/geometry.dart';

class OverlayPainter extends CustomPainter {
  OverlayPainter({
    required this.analysis,
    required this.rollRadians,
    required this.horizonActive,
    required this.showThirds,
    required this.fix,
    required this.satisfied,
  });

  final FrameAnalysis? analysis;
  final double rollRadians;

  /// False when the horizon rule has abstained because the phone is pointing
  /// too far up or down for roll to mean anything.
  final bool horizonActive;
  final bool showThirds;
  final FixDirection? fix;
  final bool satisfied;

  static const Color _good = Color(0xFF4ADE80);
  static const Color _warn = Color(0xFFFBBF24);

  @override
  void paint(Canvas canvas, Size size) {
    if (showThirds) _paintThirds(canvas, size);
    _paintSubject(canvas, size);
    _paintFaces(canvas, size);
    if (horizonActive) _paintLevel(canvas, size);
    _paintFixArrow(canvas, size);
  }

  void _paintThirds(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white.withValues(alpha: 0.22)
      ..strokeWidth = 1;
    for (var i = 1; i < 3; i++) {
      final x = size.width * i / 3;
      final y = size.height * i / 3;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
    final dot = Paint()..color = Colors.white.withValues(alpha: 0.35);
    for (final p in kThirdIntersections) {
      canvas.drawCircle(Offset(p.x * size.width, p.y * size.height), 2.5, dot);
    }
  }

  void _paintSubject(Canvas canvas, Size size) {
    final subject = analysis?.subject;
    if (subject == null) return;

    final rect = _toRect(subject.bbox, size);
    final colour = satisfied ? _good : _warn;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..color = colour;

    // A promoted face box is inferred rather than detected as an object, so it
    // is drawn dashed to say so.
    if (subject.source == SubjectSource.facePromoted) {
      _drawDashedRect(canvas, rect, paint);
    } else {
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(6)),
        paint,
      );
    }

    _drawLabel(
      canvas,
      Offset(rect.left, math.max(0, rect.top - 18)),
      '${subject.label ?? (subject.isPerson ? 'person' : 'subject')} '
      '${(subject.confidence * 100).round()}%',
      colour,
    );

    final c = Offset(
      subject.bbox.centerX * size.width,
      subject.bbox.centerY * size.height,
    );
    canvas.drawCircle(c, 3, Paint()..color = colour);
  }

  void _paintFaces(Canvas canvas, Size size) {
    final faces = analysis?.faces ?? const [];
    final subjectFace = analysis?.subject?.face;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..color = Colors.cyanAccent.withValues(alpha: 0.5);

    for (final face in faces) {
      if (identical(face, subjectFace)) continue;
      canvas.drawRect(_toRect(face.bbox, size), paint);
    }
  }

  void _paintLevel(Canvas canvas, Size size) {
    final centre = Offset(size.width / 2, size.height / 2);
    final level = rollRadians.abs() < 0.0175;
    final colour = level ? _good : Colors.white.withValues(alpha: 0.85);

    const half = 46.0;
    final paint = Paint()
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round
      ..color = colour;

    // The indicator counter-rotates, so it reads horizontal exactly when the
    // device is level.
    final dx = math.cos(-rollRadians) * half;
    final dy = math.sin(-rollRadians) * half;
    canvas.drawLine(centre - Offset(dx, dy), centre + Offset(dx, dy), paint);

    final reference = Paint()
      ..strokeWidth = 1
      ..color = Colors.white.withValues(alpha: 0.3);
    canvas.drawLine(
      centre - const Offset(half + 14, 0),
      centre - const Offset(half + 4, 0),
      reference,
    );
    canvas.drawLine(
      centre + const Offset(half + 4, 0),
      centre + const Offset(half + 14, 0),
      reference,
    );
  }

  void _paintFixArrow(Canvas canvas, Size size) {
    final direction = fix;
    if (direction == null) return;

    final centre = Offset(size.width / 2, size.height * 0.5);
    final paint = Paint()
      ..color = _warn.withValues(alpha: 0.9)
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;

    const reach = 70.0;
    Offset? delta;
    switch (direction) {
      case FixDirection.panLeft:
        delta = const Offset(-reach, 0);
      case FixDirection.panRight:
        delta = const Offset(reach, 0);
      case FixDirection.tiltUp:
        delta = const Offset(0, -reach);
      case FixDirection.tiltDown:
        delta = const Offset(0, reach);
      case FixDirection.stepCloser:
      case FixDirection.stepBack:
      case FixDirection.rotateCw:
      case FixDirection.rotateCcw:
        delta = null;
    }
    if (delta == null) return;

    final tip = centre + delta;
    canvas.drawLine(centre, tip, paint);

    final angle = math.atan2(delta.dy, delta.dx);
    for (final spread in [2.6, -2.6]) {
      canvas.drawLine(
        tip,
        tip +
            Offset(
              math.cos(angle + spread) * 14,
              math.sin(angle + spread) * 14,
            ),
        paint,
      );
    }
  }

  void _drawDashedRect(Canvas canvas, Rect rect, Paint paint) {
    const dash = 7.0;
    const gap = 5.0;
    void line(Offset a, Offset b) {
      final total = (b - a).distance;
      final dir = (b - a) / total;
      var travelled = 0.0;
      while (travelled < total) {
        final end = math.min(travelled + dash, total);
        canvas.drawLine(a + dir * travelled, a + dir * end, paint);
        travelled = end + gap;
      }
    }

    line(rect.topLeft, rect.topRight);
    line(rect.topRight, rect.bottomRight);
    line(rect.bottomRight, rect.bottomLeft);
    line(rect.bottomLeft, rect.topLeft);
  }

  void _drawLabel(Canvas canvas, Offset at, String text, Color colour) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: colour,
          fontSize: 11,
          fontWeight: FontWeight.w600,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final bg = Paint()..color = Colors.black.withValues(alpha: 0.45);
    canvas.drawRect(
      Rect.fromLTWH(
        at.dx - 2,
        at.dy - 1,
        painter.width + 6,
        painter.height + 2,
      ),
      bg,
    );
    painter.paint(canvas, at + const Offset(1, 0));
  }

  Rect _toRect(NormRect r, Size size) => Rect.fromLTRB(
    r.left * size.width,
    r.top * size.height,
    r.right * size.width,
    r.bottom * size.height,
  );

  @override
  bool shouldRepaint(OverlayPainter old) =>
      old.analysis != analysis ||
      old.rollRadians != rollRadians ||
      old.horizonActive != horizonActive ||
      old.showThirds != showThirds ||
      old.fix != fix ||
      old.satisfied != satisfied;
}
