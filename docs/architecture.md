# Architecture

## Pipeline

```
CameraController.startImageStream        (throttled ~8fps, drops frames when busy)
        │  YUV420 (Android) / BGRA8888 (iOS) planes
        ▼
   FrameAnalyzer
     ├─ ML Kit object + face detection        (native thread, stream mode)
     ├─ ML Kit selfie segmentation → mask     (native thread)
     ├─ luma histogram + per-region stats     (isolate)
     └─ edge density + Hough lines            (isolate)
        │  FrameAnalysis
        ▼
   SensorFusion  ◄── sensors_plus (roll, pitch, relative yaw, shake energy @100Hz)
        │
        ▼
   CoachEngine   (rules → severity × confidence → hysteresis → one Tip + score)
        │  Stream<CoachState>
        ▼
   UI: CameraPreview + OverlayPainter (CustomPainter) + TipCard + ScoreRing + Shutter
        │
        ▼
   BestFrameBuffer (rolling frames + scores) → capture → gal → drift
```

## Threading and budget

| Work | Where | Budget |
| --- | --- | --- |
| Preview rendering | platform view | must never stutter |
| ML Kit detection | native thread (handled by the plugin) | ~20-40ms |
| Histogram / edges / Hough | Dart isolate via `compute` or a long-lived isolate | ~20ms |
| Rule evaluation | main isolate, pure Dart, trivial cost | <1ms |

Total analysis pass target: **≤60ms**. If a frame arrives while the previous one
is still in flight, **drop it** — never queue. A backed-up queue turns into
advice about a scene that no longer exists.

Prefer a long-lived isolate with a `SendPort` over repeated `compute()` calls;
spinning up an isolate per frame costs more than the work itself.

## Sensors before pixels

Horizon tilt, shooting height and shake all come from the IMU at 100Hz. They are
instant, device-independent, essentially free, and immune to every image-format
problem below. Build these first — Phase 0 is useful with nothing else.

Fuse accelerometer and gyroscope with a complementary filter; raw accelerometer
roll is too noisy to display as a number, and the tilt readout is a number the
user stares at directly.

Relative yaw (integrated gyro, drift-corrected over short windows) is what Scene
Scout uses to point you back at the best direction. It only needs to be accurate
over ~10 seconds, so drift is tolerable and no magnetometer is required.

## Image format handling

This is where the real engineering time goes. See `roadmap.md` for the risk
write-up.

- **Android** can deliver NV21 as a single packed plane if the camera is opened
  with `ImageFormatGroup.nv21`, and ML Kit consumes that directly. The PoC
  confirmed this works, so the three-plane stride and row-padding maths this
  section originally called for is avoidable on the main path. Keep a
  YUV420-to-NV21 converter as a fallback for devices that ignore the requested
  format. Carry `InputImageRotation` derived from the sensor orientation and the
  current device orientation either way.
- **iOS** delivers a single BGRA8888 plane. Straightforward.
- **Front camera** output is mirrored. Every coordinate the rules produce must be
  un-mirrored before it is compared against the preview, or "pan left" comes out
  backwards on selfies.

Put all of this behind one `InputImageAdapter` with a per-platform
implementation, and write the coordinate transform (sensor space → preview space)
once, in one place, with tests. Every bug in this layer looks like a bug in the
rules.

## Degradation

Detect analysis overrun and step down rather than stutter:

1. Full: 8fps, all rules.
2. Reduced: 4fps, drop Hough lines and segmentation.
3. Sensor-only: no image stream, horizon and height rules only.

The app stays useful at every level. Decide the level from a rolling average of
analysis latency, not from a device allowlist.

## State management

Riverpod. The shape is a pipeline of streams, which suits it well:

- `cameraControllerProvider` — lifecycle, permissions, resolution
- `frameAnalysisProvider` — `Stream<FrameAnalysis>`
- `sensorFusionProvider` — `Stream<DeviceOrientation>`
- `coachStateProvider` — combines the two, holds hysteresis state
- `captureProvider` — best-frame buffer and save

Keep hysteresis state inside `CoachEngine` as a plain Dart object so it is
unit-testable against a recorded list of frames with no Flutter involved.

## Storage

`drift` over sqlite. Each saved shot stores the image path plus the serialised
`FrameAnalysis` and the verdicts at capture time. That record is what powers the
gallery's "why this shot works" view and the Phase 4 progress statistics —
without it, there is nothing to learn from later.

## Packages

| Package | Role |
| --- | --- |
| `camera` | preview + image stream |
| `google_mlkit_object_detection` | subject boxes, stream mode |
| `google_mlkit_face_detection` | landmarks, yaw, eye line |
| `google_mlkit_selfie_segmentation` | subject mask for backlight and clutter |
| `sensors_plus` | accelerometer, gyroscope |
| `gal` | save to the system gallery |
| `flutter_riverpod` | state |
| `drift` | shot history + analysis records |
| `tflite_flutter` | Phase 4 aesthetic scoring |

`camerawesome` is a friendlier alternative to raw `camera` and bundles a lot of
the preview/capture boilerplate, but it gives less control over the image stream.
For this app the stream *is* the product, so use `camera` directly.

## Overlay rendering

A single `CustomPainter` stacked over `CameraPreview`, repainting from the
`CoachState` stream. It draws the thirds grid, the subject box, the horizon level
indicator, and the directional fix arrow.

Repaint only on state change, not every vsync, and keep the painter's `shouldRepaint`
honest. Animate the score ring and tip card with ordinary widget animations
rather than redrawing them inside the painter.
