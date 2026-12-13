import 'package:flutter/material.dart';

import '../camera/camera_session.dart';
import '../coach/verdict.dart';

/// The PoC's actual deliverable: the numbers that answer Q1 and Q2.
class DebugHud extends StatelessWidget {
  const DebugHud({super.key, required this.session});

  final CameraSession session;

  @override
  Widget build(BuildContext context) {
    final m = session.metrics;
    final attitude = session.attitude;
    final transform = session.lastTransform;
    final analysis = session.lastAnalysis;
    final horizonActive = attitude.pitchDegrees.abs() <= 60;

    final p95 = m.p95;
    final p95Colour = p95 <= 60
        ? const Color(0xFF4ADE80)
        : (p95 <= 90 ? const Color(0xFFFBBF24) : const Color(0xFFF87171));

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.62),
        borderRadius: BorderRadius.circular(10),
      ),
      child: DefaultTextStyle(
        style: const TextStyle(
          color: Colors.white,
          fontSize: 10.5,
          height: 1.45,
          fontFamily: 'monospace',
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                const Text('latency p50/p95 '),
                Text(
                  '${m.p50.toStringAsFixed(1)} / ${p95.toStringAsFixed(1)} ms',
                  style: TextStyle(
                    color: p95Colour,
                    fontWeight: FontWeight.w700,
                    fontSize: 10.5,
                    fontFamily: 'monospace',
                  ),
                ),
              ],
            ),
            Text(
              'analysis    ${m.analysisFps.toStringAsFixed(1)} fps  '
              'target ${session.tuning.targetAnalysisFps}',
            ),
            Text(
              'frames      in ${m.framesReceived}  '
              'done ${m.framesAnalyzed}  drop ${m.framesDropped}',
            ),
            Text(
              'queue depth max ${m.maxQueueDepth}'
              '${m.maxQueueDepth <= 1 ? '  (no backlog)' : '  BACKLOG'}',
            ),
            const Divider(height: 9, color: Colors.white24),
            Text('format      ${session.formatLabel}'),
            Text(
              'rotation    ${transform?.rotationDegrees ?? '-'}°  '
              'sensor ${session.activeCamera?.sensorOrientation ?? '-'}°',
            ),
            Text(
              'upright     '
              '${transform?.uprightSize.width.toInt() ?? '-'}'
              'x${transform?.uprightSize.height.toInt() ?? '-'}',
            ),
            Text(
              'lens        '
              '${session.isFrontFacing ? 'front' : 'back'}  '
              'mirror ${session.mirrorPreview}'
              '${session.mirrorIsOverridden ? ' (forced)' : ''}',
            ),
            const Divider(height: 9, color: Colors.white24),
            Text(
              'roll        ${attitude.rollDegrees.toStringAsFixed(1)}°'
              '${horizonActive ? '' : '  (suppressed)'}',
            ),
            Text('pitch       ${attitude.pitchDegrees.toStringAsFixed(1)}°'),
            Text(
              'shake       ${attitude.shakeEnergy.toStringAsFixed(2)} rad/s',
            ),
            const Divider(height: 9, color: Colors.white24),
            Text(
              'objects ${analysis?.objects.length ?? 0}  '
              'faces ${analysis?.faces.length ?? 0}  '
              'subject ${analysis?.subject == null ? 'none' : (analysis!.subject!.label ?? analysis.subject!.source.name)}',
            ),
            ...session.coachState.verdicts.map(_verdictLine),
          ],
        ),
      ),
    );
  }

  Widget _verdictLine(RuleVerdict v) {
    final name = (kRuleNames[v.id] ?? v.id.name).padRight(8);
    if (v.isAbstaining) {
      return Text(
        '$name abstain',
        style: const TextStyle(
          color: Colors.white38,
          fontSize: 10.5,
          fontFamily: 'monospace',
        ),
      );
    }
    return Text(
      '$name sev ${v.severity.toStringAsFixed(2)}  '
      'conf ${v.confidence.toStringAsFixed(2)}  '
      'pri ${v.priority.toStringAsFixed(2)}',
    );
  }
}
