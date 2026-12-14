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

- **Android** can deliver NV21 as a single packed plane via
  `ImageFormatGroup.nv21`, which ML Kit consumes directly — but **do not rely on
  it**. An earlier draft of this section claimed NV21 removed the stride problem
  entirely. On-device testing disproved that: an Infinix X6731 returns a
  541392-byte buffer for a 720x480 frame where NV21 needs 518400, with
  `bytesPerRow` still reported as 720. The rows are padded and the single plane
  carries no stride to correct with, so the image is silently sheared.
  Confusingly the same device is byte-exact at 1280x720, so the fault is
  resolution-dependent and easy to miss.
- **Prefer the three-plane YUV420 path**, which reports per-plane `bytesPerRow`
  and `bytesPerPixel` and can therefore be packed into NV21 correctly. The PoC
  measured it byte-exact where the direct NV21 path was not. Treat a
  single-plane buffer whose length disagrees with `w * h * 3 / 2` as unusable
  and switch formats rather than feeding it to a detector.
- Carry `InputImageRotation` derived from the sensor orientation and the current
  device orientation on either path.
- **iOS** delivers a single BGRA8888 plane. Straightforward.
- **Front camera** output is mirrored. Every coordinate the rules produce must be
  un-mirrored before it is compared against the preview, or "pan left" comes out
  backwards on selfies.

Put all of this behind one `InputImageAdapter` with a per-platform
implementation, and write the coordinate transform (sensor space → preview space)
once, in one place, with tests. Every bug in this layer looks like a bug in the
rules.

## Release builds and ML Kit

**ML Kit cannot survive R8 minification without keep rules.** Its components are
registered through manifest-declared `ComponentRegistrar` classes and resolved
reflectively, so R8 strips and renames them, `MlKitContext` never initialises,
and every call fails in a way that looks like an application bug:
`InputImage` construction throws a `NullPointerException` from inside
`mlkit_vision_common`, and any plugin that touches `RemoteModelManager` at
attach time throws, surfacing to Dart as `MissingPluginException`.

AGP 9 minifies release builds by default and the Flutter template does not set
`isMinifyEnabled`, so this is the default state of a new project. Nothing in the
build output warns about it; the only clue is that stack traces carry obfuscated
class names and a `mapping.txt` appears under `build/app/outputs/mapping`.

Either disable minification or ship the keep rules in
`poc/android/app/proguard-rules.pro`. Debug builds are unaffected, which is what
makes this specific to release and easy to ship broken.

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
