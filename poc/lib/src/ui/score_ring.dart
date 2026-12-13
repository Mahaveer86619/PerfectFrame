import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Shutter button wrapped in a ring that fills with the composition score and
/// glows once the score passes the threshold.
class ScoreShutter extends StatelessWidget {
  const ScoreShutter({
    super.key,
    required this.score,
    required this.threshold,
    required this.busy,
    required this.onPressed,
  });

  final double score;
  final double threshold;
  final bool busy;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final good = score >= threshold;
    final colour = good ? const Color(0xFF4ADE80) : Colors.white;

    return GestureDetector(
      onTap: busy ? null : onPressed,
      child: SizedBox(
        width: 84,
        height: 84,
        child: Stack(
          alignment: Alignment.center,
          children: [
            TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: score.clamp(0, 100) / 100),
              duration: const Duration(milliseconds: 180),
              builder: (context, value, _) => CustomPaint(
                size: const Size(84, 84),
                painter: _RingPainter(progress: value, colour: colour),
              ),
            ),
            AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              width: 62,
              height: 62,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: busy ? Colors.white54 : Colors.white,
                boxShadow: good
                    ? [
                        BoxShadow(
                          color: colour.withValues(alpha: 0.65),
                          blurRadius: 18,
                          spreadRadius: 2,
                        ),
                      ]
                    : null,
              ),
              child: busy
                  ? const Padding(
                      padding: EdgeInsets.all(18),
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : null,
            ),
            Positioned(
              bottom: -2,
              child: Text(
                score.round().toString(),
                style: TextStyle(
                  color: colour,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter({required this.progress, required this.colour});

  final double progress;
  final Color colour;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final centre = rect.center;
    final radius = size.width / 2 - 4;

    canvas.drawCircle(
      centre,
      radius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4
        ..color = Colors.white.withValues(alpha: 0.2),
    );

    canvas.drawArc(
      Rect.fromCircle(center: centre, radius: radius),
      -math.pi / 2,
      math.pi * 2 * progress,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4
        ..strokeCap = StrokeCap.round
        ..color = colour,
    );
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.progress != progress || old.colour != colour;
}
