# Proof of concept

## What a PoC is for here

Most of PerfectFrame is ordinary work: the rules in [logic.md](logic.md) are a
few hundred lines of arithmetic, and the UI is a `CustomPainter` over a preview.
None of that needs proving.

Three things are genuinely unknown, and all three can sink the project if they
go badly. The PoC exists to answer exactly those and nothing else.

| # | Question | If the answer is no |
| --- | --- | --- |
| **Q1** | Can we map detections into preview space correctly on real Android devices, both cameras, both orientations? | The overlay box is wrong, so every geometry tip is wrong. Fatal unless solved. |
| **Q2** | Does the analysis loop fit in ~60ms on a weak device without stuttering the preview? | Live coaching is impossible; the app becomes sensor-only. |
| **Q3** | With hysteresis on, does a single tip feel stable and correct in a real room? | The core interaction doesn't work and the rule set needs rethinking. |

Q1 is the one that actually worries me. YUV420 plane strides, rotation metadata
and front-camera mirroring vary by device, and the failure mode is subtle: a box
that looks plausible but sits 10% off, or advice that is mirrored on selfies.
It is easy to "finish" this wrong and not notice until much later.

## Scope

A standalone app in `poc/`, separate from the eventual main app. Throwaway code;
the goal is measurements, not a foundation.

**In:**

- `camera` preview with an image stream throttled to 8fps, drop-on-busy
- ML Kit object detection (stream mode) + face detection
- Subject selection with the stickiness term from logic.md §2
- Overlay: subject box, thirds grid, horizon level indicator
- Three rules only: horizon level, thirds, subject size
- Hysteresis with all four constants on live sliders
- Front/back toggle and free rotation — these are the Q1 test, not a convenience
- Capture to gallery
- **Debug HUD** (the real deliverable): analysis p50/p95 latency, achieved
  analysis fps, frames dropped, preview fps, detected class + confidence, raw
  roll/pitch, current verdicts with severity and confidence

**Out:** segmentation, any luma or edge rule, pole-in-head, Scene Scout, storage,
gallery, best-frame buffer, auto-capture, NIMA, quiet mode, onboarding, any
visual polish.

Three rules is enough to exercise the sensor path, the geometry path and the
hysteresis engine. Adding more rules tests nothing new and costs days.

## Build order

1. Preview + capture + rotation handling. No analysis.
2. Image stream + the `InputImageAdapter` and the sensor→preview coordinate
   transform, with unit tests on the transform for all four rotations × both
   cameras. **Write the tests here, not later** — this is the component that
   fails silently.
3. ML Kit detection; draw the raw box. Verify against a physical target (a sheet
   of paper with a marked centre) in every orientation and on both cameras.
4. Subject selection + stickiness.
5. IMU complementary filter + horizon indicator; check against a spirit level.
6. The three rules + `CoachEngine` + hysteresis + tip card.
7. Debug HUD and the tuning sliders.
8. Measure on the weakest available device.

Steps 1-3 answer Q1. Step 8 answers Q2. Steps 6-7 plus a day of real use answer
Q3.

## Success criteria

Measurable, so the PoC has a definite end:

| | Criterion |
| --- | --- |
| Q1 | Subject box centre within 3% of frame of the true target centre, on 2 physically different Android devices, both cameras, portrait and landscape. Selfie advice not mirrored. |
| Q2 | p95 analysis latency ≤ 60ms on the weakest device; preview holds ≥ 28fps; dropped-frame counter proves drop-on-busy (queue depth never exceeds 1). |
| Q3 | In a 2-minute handheld session in a normal room: tip changes ≤ ~12 times, and every tip shown is judged correct by eye. |
| F2 | Horizon readout agrees with a spirit level within 1°, and goes silent past ±60° pitch. |

If an iOS device is available, run the same checks there — but iOS delivers
BGRA and is expected to be easy, so it is not the gate.

## Pivot triggers

Decided now, while it's cheap to be honest about them:

- **Q1 fails after ~1 day** on a second device → stop fighting plugin-level
  conversion; move to a platform-channel native path, or evaluate `camerawesome`.
  Do not keep patching stride math by trial and error.
- **Q2 fails** → drop to 4fps and reorder the roadmap around sensor-first
  coaching. The sensor rules alone still carry Phase 0, so the app survives this.
- **Q3 fails** → the problem is the rule set or the arbitration, not the
  pipeline. Record frame sequences and tune offline against the replay harness
  (logic.md §8) rather than guessing on-device.

## Deliverable

1. The `poc/` app.
2. `docs/poc-findings.md`: the measured numbers against each criterion, the
   device models tested, and — the part worth keeping — the working coordinate
   transform and whatever device-specific quirks it had to absorb.

That transform is the one artefact that should graduate from the PoC into the
real app. Everything else gets rewritten.

## Rough size

Two to three days of focused work, most of it in steps 2-3. If it reaches a week,
that is itself the Q1 answer and the pivot trigger applies.
