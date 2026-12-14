import 'package:flutter/material.dart';

import '../analysis/models.dart';
import '../camera/camera_session.dart';
import '../coach/verdict.dart';
import '../diagnostics/nv21_preview.dart';

const Color _ok = Color(0xFF4ADE80);
const Color _warn = Color(0xFFFBBF24);
const Color _bad = Color(0xFFF87171);
const TextStyle _mono = TextStyle(
  color: Colors.white,
  fontSize: 10.5,
  height: 1.45,
  fontFamily: 'monospace',
);

/// The PoC's actual deliverable: the numbers that answer Q1 and Q2, plus
/// enough detail to tell a broken input apart from a broken detector.
class DebugHud extends StatelessWidget {
  const DebugHud({super.key, required this.session});

  final CameraSession session;

  @override
  Widget build(BuildContext context) {
    final m = session.metrics;
    final attitude = session.attitude;
    final transform = session.lastTransform;
    final analysis = session.lastAnalysis;
    final diagnostics = analysis?.diagnostics;
    final input = diagnostics?.input;
    final luma = session.lastLuma;
    final horizonActive = attitude.pitchDegrees.abs() <= 60;

    final p95 = m.p95;
    final p95Colour = p95 <= 60 ? _ok : (p95 <= 90 ? _warn : _bad);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.7),
        borderRadius: BorderRadius.circular(10),
      ),
      child: DefaultTextStyle(
        style: _mono,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            _kv(
              'latency p50/p95 ',
              '${m.p50.toStringAsFixed(1)} / ${p95.toStringAsFixed(1)} ms',
              p95Colour,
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

            // Detector health. A detector that returns in under a millisecond
            // did not run; one that runs and finds nothing is a different
            // problem entirely.
            _detectorLine(
              'object',
              diagnostics?.objectMs,
              analysis?.objects.length,
              diagnostics?.objectError,
            ),
            _detectorLine(
              'face',
              diagnostics?.faceMs,
              analysis?.faces.length,
              diagnostics?.faceError,
            ),
            if (session.analysisErrorCount > 0)
              _kv('errors      ', '${session.analysisErrorCount}', _bad),
            if (session.lastAnalysisError != null)
              Padding(
                padding: const EdgeInsets.only(top: 2, bottom: 2),
                child: Text(
                  session.lastAnalysisError!,
                  maxLines: 4,
                  overflow: TextOverflow.ellipsis,
                  style: _mono.copyWith(color: _bad, fontSize: 9.5),
                ),
              ),
            const Divider(height: 9, color: Colors.white24),

            Text('format      ${session.formatLabel}'),
            _bytesLine(input),
            _lumaLine(luma),
            Text(
              'rotation    ${transform?.rotationDegrees ?? '-'}°  '
              'sensor ${session.activeCamera?.sensorOrientation ?? '-'}°  '
              'bpr ${input?.bytesPerRow ?? '-'}',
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
              'subject     '
              '${analysis?.subject == null ? 'none' : (analysis!.subject!.label ?? analysis.subject!.source.name)}',
            ),
            ...session.coachState.verdicts.map(_verdictLine),
            if (session.log.isEnabled)
              _kv('logging     ', 'on, ${session.log.lineCount} lines', _ok),
          ],
        ),
      ),
    );
  }

  Widget _kv(String label, String value, Color colour) => Row(
    children: [
      Text(label),
      Text(
        value,
        style: _mono.copyWith(color: colour, fontWeight: FontWeight.w700),
      ),
    ],
  );

  Widget _detectorLine(String name, double? millis, int? count, String? error) {
    if (error != null) {
      return Text(
        '${name.padRight(11)} FAILED',
        style: _mono.copyWith(color: _bad, fontWeight: FontWeight.w700),
      );
    }
    if (millis == null) {
      return Text('${name.padRight(11)} -', style: _mono);
    }
    // Under a millisecond for a neural detector means it never really ran.
    final suspicious = millis < 1.0;
    return Row(
      children: [
        Text('${name.padRight(11)} '),
        Text(
          '${millis.toStringAsFixed(1)}ms',
          style: _mono.copyWith(
            color: suspicious ? _bad : Colors.white,
            fontWeight: suspicious ? FontWeight.w700 : FontWeight.normal,
          ),
        ),
        Text('  found ${count ?? 0}'),
        if (suspicious)
          Text(
            '  DID NOT RUN?',
            style: _mono.copyWith(color: _bad, fontWeight: FontWeight.w700),
          ),
      ],
    );
  }

  Widget _bytesLine(InputDiagnostics? input) {
    if (input == null) return const Text('bytes       -');
    final matches = input.lengthMatches;
    return Row(
      children: [
        const Text('bytes       '),
        Text(
          '${input.bytesLength} / ${input.bytesExpected}',
          style: _mono.copyWith(
            color: matches ? Colors.white : _bad,
            fontWeight: matches ? FontWeight.normal : FontWeight.w700,
          ),
        ),
        if (!matches)
          Text(
            '  MISMATCH',
            style: _mono.copyWith(color: _bad, fontWeight: FontWeight.w700),
          ),
      ],
    );
  }

  Widget _lumaLine(LumaStats? luma) {
    if (luma == null) return const Text('luma        -');
    final blank = luma.looksBlank;
    return Row(
      children: [
        const Text('luma        '),
        Text(
          luma.toString(),
          style: _mono.copyWith(color: blank ? _bad : Colors.white),
        ),
        if (blank)
          Text(
            ' BLANK',
            style: _mono.copyWith(color: _bad, fontWeight: FontWeight.w700),
          ),
      ],
    );
  }

  Widget _verdictLine(RuleVerdict v) {
    final name = (kRuleNames[v.id] ?? v.id.name).padRight(8);
    if (v.isAbstaining) {
      return Text(
        '$name abstain',
        style: _mono.copyWith(color: Colors.white38),
      );
    }
    return Text(
      '$name sev ${v.severity.toStringAsFixed(2)}  '
      'conf ${v.confidence.toStringAsFixed(2)}  '
      'pri ${v.priority.toStringAsFixed(2)}',
    );
  }
}
