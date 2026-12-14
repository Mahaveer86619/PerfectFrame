# PerfectFrame PoC

Throwaway Android app that exists to answer three questions before the real app
is built. Scope, criteria and pivot triggers are in [`../docs/poc.md`](../docs/poc.md).

| | Question |
| --- | --- |
| **Q1** | Can detections be mapped into preview space correctly across real devices, both cameras, both orientations? |
| **Q2** | Does the analysis loop fit in ~60 ms without stuttering the preview? |
| **Q3** | With hysteresis on, does a single tip feel stable and correct in a real room? |

Only three of the fourteen designed rules are implemented — horizon level,
rule of thirds and subject size. That is enough to exercise the sensor path, the
geometry path and the hysteresis engine; more rules would test nothing new.

## Running it

```bash
flutter pub get
flutter run --release          # release: ML Kit is slow in debug
flutter test
flutter build apk --release
```

Release builds fall back to debug signing unless `android/key.properties`
exists, so no setup is needed locally.

## Reading the debug HUD

The HUD is the deliverable. Tap the bug icon to toggle it.

```
latency p50/p95   analysis cost; p95 is the Q2 number, green at or under 60 ms
analysis          achieved vs target analysis rate
frames            received / analysed / dropped
queue depth max   must stay at 1 — anything higher means frames are queueing
format            the delivered image format, plane count and size
rotation          rotation handed to ML Kit, and the camera's sensor orientation
upright           frame dimensions after rotation; boxes normalise against this
lens / mirror     active lens and whether coordinates are being mirrored
roll / pitch      filtered attitude; roll is suppressed past +/-60 deg of pitch
objects / faces   detection counts and the chosen subject
<rule> sev conf pri  per-rule severity, confidence and priority
```

## Diagnostic log

Settings (slider icon) → **Write diagnostic log**. A red `REC` badge appears
while recording. **Share log** sends the files anywhere.

Logs are written to `Android/data/com.mahaveer.perfectframe_poc/files/logs/`,
buffered and flushed on a timer so the log never becomes part of the latency it
is measuring.

Each file opens with a self-describing header — build, device, Android version,
ABIs, and every camera with its sensor orientation — then one line per analysed
frame:

```
17:06:12.345 FRAME id=142 rot=90 mir=0 fmt=nv21 x1 size=720x480
  bytes=518400/518400 bpr=720 luma=mean=98.3 sd=41.2 min=4 max=255
  obj=4.2ms(0) face=7.1ms(0) subj=none roll=-1.4 pit=-13.7 score=0 tip=-
```

`bytes` flags `[MISMATCH]` when the buffer is not the `w × h × 3/2` NV21
requires. `luma` flags `[BLANK]` when the frame has near-zero variance, which no
photograph of anything has. Detector failures are logged in full with stack
traces.

## Telling a broken input from a broken detector

Four things in this build exist only to split that question:

| Signal | Means |
| --- | --- |
| `object`/`face` under 1 ms, marked `DID NOT RUN?` | the detector returned without inferring |
| `FAILED` on a detector line | it threw; the exception text is below it |
| `bytes … MISMATCH` | the camera did not deliver the format it claims |
| `luma … BLANK` | the buffer is not an image of anything |

**ML input view** (settings, or the eye button) renders the exact buffer handed
to ML Kit. If it shows the room, the pixel data is sound and the fault is
downstream; if it is noise, stripes, skew or a flat colour, the format or stride
handling is wrong. The invert-colours button next to it switches to luma only —
if the grey version looks right but the colour one does not, the chroma layout
is the problem rather than the whole buffer.

**Analysis format** switches between NV21 direct and YUV420 run through the
fallback converter. If one works and the other does not, that is the answer.

## Test protocol

**Q1 — coordinate mapping.** Put a sheet of paper with a marked centre on a
wall. For each of {back, front} x {portrait, landscape}: check the subject box
lands on the target and its centre is within 3% of frame. Then face a subject
that is clearly off to one side and confirm the pan tip points the way you
actually need to move. On the front camera this is the mirroring check — if the
advice is reversed, flip **Mirror preview coordinates** in the tuning sheet and
note which setting was correct for the device.

**Q2 — latency.** Leave it running on the weakest device for two minutes with a
subject in frame. Record p50/p95 and confirm `queue depth max` stays at 1. Cycle
resolution with the size button to see how latency scales.

**Q3 — stability.** Two minutes handheld in a normal room. Count tip changes
(target: 12 or fewer) and judge each displayed tip by eye.

**F2 — level accuracy.** Compare the roll readout against a spirit level; expect
agreement within 1 degree. Tip the phone past 60 degrees of pitch and confirm the
indicator disappears rather than spinning.

Record results in `docs/poc-findings.md`.

## Layout

```
lib/src/
  core/        normalised geometry, angle helpers, rolling windows, metrics
  camera/      coordinate transform, NV21 adapter, session + capture
  analysis/    ML Kit orchestration, subject selection, models
  sensors/     complementary-filter attitude tracking
  coach/       rules, scoring, hysteresis engine, tuning constants
  ui/          preview, overlay painter, tip card, score ring, HUD, tuning sheet
test/          transform, rules, selector, attitude, engine replay
```

`CoachEngine` takes an analysis plus an attitude and returns a state, with no
camera, Flutter or wall-clock dependency, so frame sequences replay in tests.

## Notes from building it

- **NV21 does not avoid the YUV plane problem.** This note previously claimed it
  did. On-device testing disproved it: an Infinix X6731 returns 541392 bytes for
  a 720x480 frame needing 518400, while still reporting `bytesPerRow=720`. The
  rows are padded, a single plane carries no stride to correct with, and the
  image is silently sheared — visible in the ML input view. The same device is
  byte-exact at 1280x720, so the fault is resolution-dependent and easy to miss.
  The three-plane YUV420 path reports its strides and measured byte-exact, so
  the app now switches to it automatically on a length mismatch.
- **ML Kit cannot survive R8 minification.** AGP 9 minifies release builds by
  default and the Flutter template does not set `isMinifyEnabled`. R8 strips
  ML Kit's reflectively-resolved component registrars, so every detector call
  fails in release while working fine in debug, with no build warning.
  Minification is disabled here; `android/app/proguard-rules.pro` holds the keep
  rules for turning it back on.
- **Mirroring is measured, not assumed.** Whether `CameraPreview` mirrors the
  front camera varies by plugin backend, and guessing wrong silently reverses
  every selfie tip, so it is a runtime toggle.
- **The preview is letterboxed, not cropped.** The painter's canvas is exactly
  the preview rectangle, so a mistake in cover-fit cropping cannot masquerade as
  a detection-mapping bug. Production will need the cover-fit maths.
- **ML Kit's base detector has no person class.** It classifies into five coarse
  categories (food, plant, home good, fashion good, place). The person signal
  comes from a contained face instead, which is what distinguishes a subject
  whose clipping matters from scenery where clipping is intentional.
- **Riverpod was dropped** for a plain `ChangeNotifier`. One screen does not
  need it, and an unused dependency is worse than a simpler one. The real app
  still plans to use it.
- **The APK is large** (~105 MB universal) because the object and face models
  are bundled. Per-ABI builds are much smaller; unbundled models would trade
  size for a first-run download.
