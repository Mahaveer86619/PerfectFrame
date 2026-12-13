# The coaching rule engine

The coach is a set of independent rules evaluated against each analysed frame.
Each rule is explainable by construction, which is what lets the app teach rather
than just score.

## Rule contract

Every rule takes a `FrameAnalysis` (subject boxes, face landmarks, luma
histogram, edge map, device orientation) and returns:

```dart
class RuleVerdict {
  final RuleId id;
  final double severity;    // 0 = satisfied, 1 = badly violated
  final double confidence;  // 0 = no opinion, 1 = certain
  final String tip;         // imperative, under ~40 chars
  final FixDirection? fix;  // for the arrow overlay: left/right/up/down/closer/back
}
```

A rule returning low confidence is silent. Rules never throw and never block —
if an input is missing (no face detected, no subject box), the rule abstains.

## The rules

### Sensor-only (free, instant, always available)

| Rule | Signal | Example tip |
| --- | --- | --- |
| Horizon level | accelerometer roll | "Tilt right 4°" |
| Shooting height | device pitch + subject class (pet, child) | "Crouch to their level" |
| Shake risk | gyroscope magnitude + scene luma | "Hold still" |

These need no image analysis at all and run at full sensor rate. They are the
first thing to build and they already make the app useful on their own.

### Geometry (needs a subject box)

| Rule | Signal | Example tip |
| --- | --- | --- |
| Rule of thirds | subject centroid vs. nearest third intersection | "Pan left a little" |
| Subject size | bbox area ratio — under 5% or over 70% | "Step closer" |
| Edge clipping | bbox touches a frame border | "Their arm is cut off" |
| Headroom | eye line vs. upper third line | "Lower the camera" |
| Lead room | face yaw vs. free space ahead of the gaze | "Leave space where they're looking" |
| Horizon placement | strong horizontal edge near frame centre | "Tilt up — horizon on the lower third" |

### Light and background (needs pixel statistics)

| Rule | Signal | Example tip |
| --- | --- | --- |
| Backlight | subject-region mean luma vs. background mean luma | "They're backlit — move around them" |
| Blown highlights | over 2% of pixels clipped at the top | "Drop exposure" |
| Crushed shadows | subject region below the noise floor | "Find more light" |
| Background clutter | edge density outside the subject mask | "Step aside for a cleaner background" |
| Pole-in-head | vertical Hough line passing through the head box | "Something's growing out of their head" |

Pole-in-head is cheap, visually obvious when it fires, and is the single most
recognisable amateur mistake. Worth prioritising for the delight factor.

## Picking what to say

Each frame produces a set of verdicts. The coach:

1. Scores each as `severity × confidence`.
2. Takes the single highest.
3. Applies hysteresis before showing or hiding it.

Only one tip is ever on screen.

## Hysteresis

**This is the detail that decides whether the app feels smart or broken.**

Raw per-frame verdicts flicker — a subject box jitters a few pixels, the thirds
rule crosses its threshold, and the tip swaps every other frame. The result reads
as the app being confused.

Rules:

- A candidate tip must win for **N consecutive frames** (start at 5, roughly
  600ms at 8fps) before it is displayed.
- A displayed tip must be satisfied for **M consecutive frames** (start at 5)
  before it is dismissed.
- A displayed tip has a **minimum dwell time** (start at 1.5s) so it can't be
  replaced instantly even by a more severe violation.
- Satisfying a tip fires a haptic tick, then the next tip waits out its own
  entry window. Never chain tips back to back with no gap.

All four constants are tuning knobs, not constants of nature. Expose them in a
debug panel.

## Overall score

```
score = Σ (weight_i × (1 - severity_i × confidence_i)) / Σ weight_i
```

Weights are hand-tuned per rule — horizon level and edge clipping matter more
than lead room. The score drives the ring and the shutter glow threshold.

Later (Phase 4), a NIMA-style aesthetic model via `tflite_flutter` runs as a
second opinion. It does **not** replace the rules: it can't tell you *why*, so it
only acts as a tiebreaker on the overall number and as a sanity check that the
rule weights aren't badly wrong.

## Best-frame capture

The coach keeps a rolling buffer of the last ~12 frames with their scores.
Pressing the shutter saves the local maximum within roughly ±400ms rather than
the exact frame at the moment of the press. Optional auto-fire triggers at a
score peak above threshold.

## Staying quiet

- Confidence gating: no subject, no geometry rules.
- Quiet mode: score ring only, no tip text.
- Per-rule mute, from the gallery view when a tip was wrong.
- If the same tip is dismissed-as-wrong three times, back it off automatically.
