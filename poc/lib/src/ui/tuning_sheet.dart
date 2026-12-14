import 'package:flutter/material.dart';

import '../camera/camera_session.dart';

/// Live editor for the hysteresis constants and the Q1 mirroring toggle.
///
/// These values have no ground truth, so they are tuned on a device in a real
/// room rather than guessed at a desk.
class TuningSheet extends StatefulWidget {
  const TuningSheet({super.key, required this.session});

  final CameraSession session;

  @override
  State<TuningSheet> createState() => _TuningSheetState();
}

class _TuningSheetState extends State<TuningSheet> {
  @override
  Widget build(BuildContext context) {
    final session = widget.session;
    final tuning = session.tuning;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 18),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Text(
                    'Tuning',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                  ),
                  const Spacer(),
                  TextButton(
                    onPressed: () => setState(() {
                      tuning.resetToDefaults();
                      session.onTuningChanged();
                    }),
                    child: const Text('Reset'),
                  ),
                ],
              ),
              const SizedBox(height: 4),

              _sectionTitle('Diagnostics'),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: const Text('Write diagnostic log'),
                subtitle: Text(
                  session.log.isEnabled
                      ? 'Recording — ${session.log.lineCount} lines\n'
                            '${session.log.path ?? ''}'
                      : session.log.lastError != null
                      ? 'Last attempt failed: ${session.log.lastError}'
                      : 'Timestamped per-frame log you can share',
                  style: const TextStyle(fontSize: 11),
                ),
                isThreeLine: session.log.isEnabled,
                value: session.log.isEnabled,
                onChanged: (_) async {
                  await session.toggleLogging();
                  if (mounted) setState(() {});
                },
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: Wrap(
                  spacing: 8,
                  children: [
                    FilledButton.tonalIcon(
                      onPressed: _share,
                      icon: const Icon(Icons.ios_share, size: 18),
                      label: const Text('Share log'),
                    ),
                    TextButton.icon(
                      onPressed: () => setState(session.toggleInputPreview),
                      icon: Icon(
                        session.showInputPreview
                            ? Icons.visibility
                            : Icons.visibility_off,
                        size: 18,
                      ),
                      label: const Text('ML input view'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Analysis format',
                style: Theme.of(context).textTheme.labelMedium,
              ),
              const SizedBox(height: 4),
              SegmentedButton<AnalysisFormat>(
                segments: AnalysisFormat.values
                    .map(
                      (f) => ButtonSegment<AnalysisFormat>(
                        value: f,
                        label: Text(
                          f.label,
                          style: const TextStyle(fontSize: 11.5),
                        ),
                      ),
                    )
                    .toList(),
                selected: {session.format},
                onSelectionChanged: (selection) async {
                  await session.setFormat(selection.first);
                  if (mounted) setState(() {});
                },
              ),
              const Divider(height: 24),

              _sectionTitle('Coordinates'),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: const Text('Mirror preview coordinates'),
                subtitle: Text(
                  session.mirrorIsOverridden
                      ? 'Forced. Default for this lens is '
                            '${session.isFrontFacing}'
                      : 'Following lens default '
                            '(${session.isFrontFacing ? 'front' : 'back'})',
                ),
                value: session.mirrorPreview,
                onChanged: (_) => setState(session.toggleMirrorOverride),
              ),
              if (session.mirrorIsOverridden)
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: () => setState(session.clearMirrorOverride),
                    child: const Text('Clear override'),
                  ),
                ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: const Text('Thirds grid'),
                value: session.showThirdsGrid,
                onChanged: (_) => setState(session.toggleThirdsGrid),
              ),
              const Divider(height: 24),

              _sectionTitle('Hysteresis'),
              _slider(
                'Target analysis fps',
                tuning.targetAnalysisFps.toDouble(),
                2,
                15,
                13,
                (v) => tuning.targetAnalysisFps = v.round(),
                suffix: 'fps',
              ),
              _slider(
                'Face detection: 1 in N frames',
                tuning.faceDetectionInterval.toDouble(),
                1,
                6,
                5,
                (v) => tuning.faceDetectionInterval = v.round(),
              ),
              _slider(
                'Entry hold',
                tuning.entryHoldMs.toDouble(),
                0,
                2500,
                25,
                (v) => tuning.entryHoldMs = v.round(),
                suffix: 'ms',
              ),
              _slider(
                'Exit hold',
                tuning.exitHoldMs.toDouble(),
                0,
                2500,
                25,
                (v) => tuning.exitHoldMs = v.round(),
                suffix: 'ms',
              ),
              _slider(
                'Min dwell',
                tuning.minDwellMs.toDouble(),
                0,
                4000,
                40,
                (v) => tuning.minDwellMs = v.round(),
                suffix: 'ms',
              ),
              _slider(
                'Post-satisfy gap',
                tuning.postSatisfyGapMs.toDouble(),
                0,
                3000,
                30,
                (v) => tuning.postSatisfyGapMs = v.round(),
                suffix: 'ms',
              ),
              _slider(
                'Swap margin',
                tuning.swapMargin,
                1,
                3,
                20,
                (v) => tuning.swapMargin = v,
                decimals: 2,
              ),
              _slider(
                'Show threshold',
                tuning.showThreshold,
                0,
                0.6,
                24,
                (v) => tuning.showThreshold = v,
                decimals: 2,
              ),
              _slider(
                'Satisfied threshold',
                tuning.satisfiedThreshold,
                0,
                0.4,
                20,
                (v) => tuning.satisfiedThreshold = v,
                decimals: 2,
              ),
              _slider(
                'Shutter glow score',
                tuning.shutterGlowScore,
                40,
                100,
                12,
                (v) => tuning.shutterGlowScore = v,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _share() async {
    final message = await widget.session.shareLog();
    if (!mounted || message == null) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Widget _sectionTitle(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 2),
    child: Text(
      text.toUpperCase(),
      style: const TextStyle(
        fontSize: 11,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.8,
        color: Color(0xFF9CA3AF),
      ),
    ),
  );

  Widget _slider(
    String label,
    double value,
    double min,
    double max,
    int divisions,
    void Function(double) apply, {
    String suffix = '',
    int decimals = 0,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '$label  ${value.toStringAsFixed(decimals)}$suffix',
          style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
        ),
        Slider(
          value: value.clamp(min, max),
          min: min,
          max: max,
          divisions: divisions,
          onChanged: (v) => setState(() {
            apply(v);
            widget.session.onTuningChanged();
          }),
        ),
      ],
    );
  }
}
