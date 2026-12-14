# PoC findings

Measurements against the criteria in [poc.md](poc.md). Fill this in from a real
device; nothing below the build notes can be answered from a desk.

## Devices tested

| Device | Android | Chipset | Build |
| --- | --- | --- | --- |
| Infinix X6731 | 14 (SDK 34) | MediaTek mt6893 | poc-v0.2.0 |
| _(second device still needed)_ | | | |

At least two physically different Android devices are needed for Q1 to mean
anything.

## Blocking defect found and fixed: R8 breaks ML Kit

The first two on-device runs produced **zero detections on every frame** —
`objects 0 faces 0` with a large, well-lit face filling a third of the frame —
so Q1 could not be asked at all. The diagnostic log in v0.2.0 named it in one
session.

Both detectors were failing, for what looked like different reasons:

```
DETECTOR object failed: MissingPluginException(No implementation found for
  method vision#startObjectDetector on channel google_mlkit_object_detector)
DETECTOR face failed: PlatformException(InputImageConverterError,
  java.lang.NullPointerException: Attempt to invoke virtual method
  'java.lang.Class java.lang.Object.getClass()' on a null object reference
    at jp4.<init>(r8-map-id-94a7ef12...)
```

908 of each, 100% of frames. The obfuscated frames resolve through the build's
own `mapping.txt`:

| Obfuscated | Real |
| --- | --- |
| `jp4` | `com.google.android.gms.internal.mlkit_vision_common.zzmj` |
| `me0` | `com.google.mlkit.vision.common.InputImage` |
| `q52` | `com.google.android.gms.internal.mlkit_vision_internal_vkp.zzayi` |

**One root cause, not two.** AGP 9 minifies release builds by default, the
Flutter template does not set `isMinifyEnabled`, and R8 strips ML Kit's
reflectively-resolved `ComponentRegistrar` classes. `MlKitContext` never
initialises, so `InputImage` construction NPEs, and
`google_mlkit_object_detection` — which eagerly constructs a `GenericModelManager`
calling `RemoteModelManager.getInstance()` in `onAttachedToEngine` — throws
during plugin attach. Flutter catches that, logs it, and leaves the channel
unregistered, which reaches Dart as `MissingPluginException`.

Fixed in v0.3.0 by disabling minification, with keep rules written up in
`poc/android/app/proguard-rules.pro` for when it is re-enabled. Verified: a
clean release build now emits no `mapping.txt`, and the APK grew from 106.4 MB
to 111.4 MB.

**Lesson for the real app:** this fails only in release builds, silently, with
no build warning. Add a smoke check that asserts a detector returns on a known
test image before shipping any release.

## Defect found: NV21 row padding

| Format | Resolution | Buffer | Required | |
| --- | --- | --- | --- | --- |
| `nv21` direct | 720x480 | 541392 | 518400 | **mismatch** |
| `nv21` direct | 1280x720 | 1382400 | 1382400 | ok |
| `yuv420` converted | 1280x720 | 1382400 | 1382400 | ok |

The single-plane NV21 buffer is row-padded at 720x480 while still reporting
`bytesPerRow=720`, and a single plane carries no stride to correct with. The ML
input view showed the resulting shear directly. The same device is byte-exact at
1280x720, so the fault is resolution-dependent.

This contradicts the claim in an earlier draft of `architecture.md` that NV21
removed the YUV stride problem. It does not. The three-plane path reports
per-plane strides and was byte-exact; v0.3.0 detects a mismatched NV21 buffer
and switches to it automatically.

## Confirmed working

Validated by the same session, independent of the detector failure:

- **Sensor path.** Roll 0.2° with the phone level, 4.3° on a visible tilt;
  pitch tracked sensibly; suppression past ±60° behaved.
- **Coach engine end to end.** The horizon rule fired, satisfied, and showed the
  green "Nice" confirmation with the score ring at 100 — so rules, scoring,
  hysteresis, the haptic path and the tip UI all work on device.
- **Rotation maths.** `rot=90 sensor=90` on the back lens and `rot=270
  sensor=270` on the front, upright dimensions swapping correctly to 480x720
  and 720x1280.
- **Frame pipeline.** Queue depth never exceeded 1 across 18204 log lines;
  drop-on-busy held under sustained load.

## Defect found: unscreenshotable preview

Taking a screenshot blanked the preview to black with a spinner. The log showed
`LIFECYCLE paused` / `resumed` pairs at exactly the screenshot timestamps:
Android reports `inactive` for transient overlays, and the handler released the
camera on it. Fixed in v0.3.0 by releasing only on `paused`/`hidden`/`detached`.

## Q1 — coordinate mapping

Target: subject box centre within 3% of frame of the true target centre, on both
lenses and both orientations, with pan advice not reversed on the front camera.

| Device | Lens | Orientation | Sensor rot | ML Kit rot | Box offset | Pass |
| --- | --- | --- | --- | --- | --- | --- |
| | back | portrait | | | | |
| | back | landscape | | | | |
| | front | portrait | | | | |
| | front | landscape | | | | |

**Mirroring.** Record whether the lens default was correct or had to be
overridden in the tuning sheet, per device:

| Device | Lens default correct? | Required `mirrorHorizontally` |
| --- | --- | --- |
| | | |

> If `CameraPreview` turns out not to mirror the front camera on these backends,
> change the default in `CameraSession.mirrorPreview` rather than leaving users
> to toggle it.

## Q2 — latency

Target: p95 ≤ 60 ms on the weakest device, preview ≥ 28 fps, max queue depth 1.

| Device | Resolution | p50 (ms) | p95 (ms) | Analysis fps | Dropped | Max queue | Pass |
| --- | --- | --- | --- | --- | --- | --- | --- |
| | medium | | | | | | |
| | high | | | | | | |

## Q3 — tip stability

Target: ≤ ~12 tip changes in a 2-minute handheld session, every displayed tip
correct by eye.

| Device | Tip changes | Wrong tips | Notes |
| --- | --- | --- | --- |
| | | | |

Tuning values that worked better than the defaults, if any:

| Constant | Default | Settled on |
| --- | --- | --- |
| entryFrames | 5 | |
| exitFrames | 5 | |
| minDwellMs | 1500 | |
| postSatisfyGapMs | 800 | |
| swapMargin | 1.4 | |

## F2 — level accuracy

Target: within 1° of a spirit level; indicator disappears past ±60° of pitch.

| Device | Max error | Suppression works | Pass |
| --- | --- | --- | --- |
| | | | |

## Build notes (answered already)

These were settled while building and need no device.

- **NV21 removes the YUV plane problem.** Opening the camera with
  `ImageFormatGroup.nv21` yields a single packed plane ML Kit consumes directly.
  The three-plane stride and row-padding handling that `architecture.md`
  expected to be the hard part is not on the main path. A YUV420 fallback
  converter is retained for devices that ignore the request — whether any device
  actually needs it is still unmeasured.
- **ML Kit's base object detector has no person or animal class.** Five coarse
  categories only. "Is this a person" is derived from a contained face.
- **A warm Gradle cache hid a CI failure.** The first clean-cache CI build failed
  resolving `kotlin-stdlib:2.2.21` through plugins.gradle.org with a truncated
  POM, for a version that exists on every public repo and ships inside the
  Gradle distribution. It passed unchanged on re-run. The local build had never
  exercised resolution at all. Release builds now retry three times.
- **APK size:** 104.8 MB universal, 42.7 MB arm64-v8a, 33.2 MB armeabi-v7a,
  dominated by the bundled object and face models. Unbundling would trade size
  for a first-run model download.

## Round 2 (poc-v0.3.0): detection works, Q1 passes, Q2 fails

With R8 disabled, detection ran on every frame: 715 of 732 frames returned at
least one object, faces were found, and subjects were selected and tracked.

**Q1 — PASS on the back camera.** Boxes landed on the correct subjects across
four scenes: two people on a sofa (box on one, face box on the other), a dining
set, a TV unit and a shelf. The thirds rule's direction was checked by hand on
one frame — subject centre at (0.56, 0.59), nearest intersection (0.667, 0.667),
`dx` larger than `dy`, tip "Pan right a little" with a right arrow. Correct.
Front camera still unconfirmed; v0.4.0 logs face-box centres so it can be
checked from the file rather than by eye.

**The NV21 stride diagnosis was confirmed from the opposite direction.** On the
three-plane path the HUD reported `bpr=768` for a 720-wide frame — the true Y
stride. The single-plane NV21 path had reported `bpr=720` while handing over a
buffer sized for 768. The converter produced exactly 518400 bytes, and the
automatic switch fired before logging even started.

**Q2 — FAIL, by roughly 3x.**

| | p50 | p95 |
| --- | --- | --- |
| object detection | 13-14 ms | 22 ms |
| face detection | 133-146 ms | 180-182 ms |
| **total** | **148-162 ms** | **195-198 ms** |

Budget is 60 ms. Object detection is comfortably inside it; **face detection is
the entire problem**, costing ten times as much. Achieved analysis rate was
4.4-6.2 fps against a target of 8.

**Q3 — FAIL as measured, but the measurement was partly wrong.** The raw count
was 121 tip changes in 122 seconds. Most of that is the displayed tip's text
updating live — "Tilt right 10°" to "Tilt right 11°" — which is deliberate
behaviour, not churn. Counting by rule identity instead gives ~71 per two
minutes against a target of 12. Still a clear failure. Two causes:

- **The horizon dead zone was too tight.** Mean |roll| while holding still
  measured 2.4°, against a 1° dead zone and a 10° saturation point. The rule sat
  permanently on its own display threshold, appearing and clearing constantly.
- **Subject confidence was violently unstable**, swinging between 0.07 and 0.81
  on static scenes. The base detector returns up to five candidates, so the
  margin between winner and runner-up — and with it confidence — jumps every
  frame, and that propagates straight into rule priority.

### Fixed in v0.4.0

| Change | Why |
| --- | --- |
| Face detection on 1 in N frames (default 2), `minFaceSize` 0.1 → 0.2 | the only way to reach the Q2 budget |
| Horizon dead zone 1° → 3°, saturation 10° → 12° | 2.4° of hand wander is not a composition error |
| Subject confidence smoothed with an EMA while the subject persists | stop detector margin noise reaching the coach |
| Hysteresis expressed in milliseconds, not frames | at 4.4-8 fps a 5-frame hold varied between 0.6s and 1.1s |
| Thirds and size bands widened; `showThreshold` 0.15 → 0.28 | the coach should point a direction, not withhold approval until a formula is satisfied |
| Roll folded into the nearest quadrant | a phone held level in landscape reads 90° of roll and demanded a 90° correction |
| Queue-depth counter no longer underflows | v0.3.0's automatic format switch reopened the camera mid-analysis, leaving the counter permanently negative so the backlog reading was meaningless |

## Verdict

Q1 passes on the back camera. Q2 and Q3 both failed on first real measurement
and have fixes awaiting confirmation. No [pivot trigger](poc.md#pivot-triggers)
has fired: the Q2 remedy is the documented degradation ladder rather than a
redesign, and the Q1 risk that justified the PoC turned out to be a non-issue
next to two problems nobody had listed — R8 and NV21 padding.
