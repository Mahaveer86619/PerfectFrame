# PoC findings

Measurements against the criteria in [poc.md](poc.md). Fill this in from a real
device; nothing below the build notes can be answered from a desk.

## Devices tested

| Device | Android | Chipset | Build |
| --- | --- | --- | --- |
| _(fill in)_ | | | poc-v0.1.0 |
| _(fill in)_ | | | |

At least two physically different Android devices are needed for Q1 to mean
anything.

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

## Verdict

_Pending device testing._ Record here which of Q1/Q2/Q3 passed, and whether any
[pivot trigger](poc.md#pivot-triggers) fired.
