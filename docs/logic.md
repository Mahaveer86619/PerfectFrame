# Logic specification

Every algorithm in the analysis and coaching path. Behaviour is in
[features.md](features.md); the pipeline that runs this is in
[architecture.md](architecture.md).

All coordinates in this document are in **preview space**: post-rotation,
un-mirrored, origin top-left, normalised to 0..1 on both axes unless stated.
The conversion from sensor space happens once, in the adapter, before anything
here runs.

---

## 1. Data model

```dart
class FrameAnalysis {
  final int frameId;
  final Duration monotonicTime;
  final List<Detection> objects;   // class, bbox, confidence
  final List<Face> faces;          // bbox, eye points, headEulerAngleY (yaw)
  final Subject? subject;          // the chosen primary subject
  final LumaStats luma;            // histogram + regional means
  final EdgeStats? edges;          // density in/out of subject, dominant lines
  final Uint8List? mask;           // 64x64 subject mask, 0..255
}

class Subject {
  final Rect bbox;
  final String? label;
  final Face? face;
  final double confidence;         // detector confidence × selection margin
  final SubjectSource source;      // detector | saliencyFallback
}

class DeviceAttitude {
  final double roll, pitch;        // radians, complementary-filtered
  final double relativeYaw;        // integrated, reset per scout session
  final double shakeEnergy;        // gyro RMS over 500ms
}
```

---

## 2. Subject selection

The single most important piece of logic in the app. A subject that flaps
between two candidates makes *every* geometry tip flicker, and no amount of tip
hysteresis fixes that — the instability has to be killed at the source.

For each candidate (detected object, or face promoted to a candidate):

```
areaScore    = saturate(area / 0.25)          // bigger is better, saturating at 25% of frame
centreScore  = 1 - (dist(centroid, frameCentre) / halfDiagonal)
classPrior   = {food: 0.70, plant: 0.60, home good: 0.50,
                fashion good: 0.50, place: 0.40, unknown: 0.35}
faceBonus    = 0.25 if a face box is contained in this bbox else 0
sticky       = 0.30 if IoU(bbox, previousSubject.bbox) > 0.4 else 0

total = 0.30*areaScore + 0.25*centreScore + 0.25*classPrior + faceBonus + sticky
```

**There is no person or animal class.** An earlier draft of this table assumed
priors like `person: 1.0, cat/dog: 0.9`; ML Kit's *base* object detector does
not produce them. It classifies into exactly five coarse categories — food,
plant, home good, fashion good, place — plus unknown. The priors above are the
real ones, and they only break ties between scenery.

The person signal therefore comes entirely from `faceBonus`, and "is this a
person" is defined downstream as "does this subject contain a face". That is
what rules like edge clipping key off when they decide whether clipping is a
mistake or an intentional crop. Getting a true person class would mean shipping
a custom model, which is a Phase 4 decision, not a PoC one.

Highest total wins. `confidence` for the winner is
`detectorConfidence × saturate((total - runnerUpTotal) / 0.15)` — a subject that
barely beat another is a low-confidence subject, and the geometry rules back off
accordingly.

The `sticky` term is deliberately large. Preferring last frame's subject is
almost always right, and the cost of being briefly wrong is far lower than the
cost of oscillation.

### Saliency fallback

When no detection clears threshold (landscapes, food, abstract scenes — a large
share of real photos):

1. Downsample luma to 32×24.
2. `sal(x,y) = |L(x,y) - mean(L, 5×5 neighbourhood)|`
3. Multiply by a centre-weighted Gaussian prior (σ = 0.35 of frame).
4. Threshold at `mean + 1.5·stddev`, take the largest connected component, use
   its bbox.

Mark `source = saliencyFallback`, cap `confidence` at 0.45. Do **not** draw a
solid box for this — dashed, per F4 — and let the sensor rules and horizon
placement carry the coaching here instead of forcing thirds onto a scene that
has no subject.

---

## 3. Rules

Each returns `RuleVerdict(severity, confidence, tip, fix)` or abstains.
`sstep(a, b, x)` is a smoothstep: 0 below `a`, 1 above `b`, smooth between.

### 3.1 Horizon level — sensor only

```
if |pitch| > 60°: abstain           // roll is gimbal-locked shooting up or down
dead zone: |roll| < 1° → severity 0
severity = sstep(1°, 10°, |roll|)
tip = "Tilt right N°" if roll > 0 else "Tilt left N°"
```

Confidence 1.0 always. This rule is never wrong, which is why it ships first.

The tip direction follows from the sign convention. With `roll = atan2(ax, ay)`
over an accelerometer that reads the specific force (upright portrait gives
`(0, +g, 0)`), positive roll is a counter-clockwise rotation, which puts the
**top of the phone to the left**. The correction is therefore clockwise — "tilt
right". Getting this backwards is easy and invisible in a simulator, so the PoC
surfaces raw roll in its HUD to be checked against a spirit level.

### 3.2 Rule of thirds

```
if subject == null: abstain
if subject.area > 0.40: abstain     // meaningless on a close-up
d = min distance from subject centroid to the 4 third intersections
severity = sstep(0.04, 0.18, d / frameDiagonal)
fix = dominant axis of (nearestIntersection - centroid)
tip = "Pan left a little" / "Pan right" / "Tilt up" / "Tilt down"
confidence = subject.confidence
```

### 3.3 Subject size

```
a = subject.area
ideal band 0.12 .. 0.55
a < 0.12 → severity = (0.12 - a) / 0.12, tip "Step closer"
a > 0.55 → severity = (a - 0.55) / 0.45, tip "Step back"
else severity 0
```

### 3.4 Edge clipping

```
margin = 2% of the relevant frame dimension
clipped = any bbox side within margin of that border
if not clipped: severity 0
confidence = 0.9 if class in {person, cat, dog} else 0.3
```

Clipping a landscape or a building is usually intentional; clipping a person is
usually a mistake. The confidence split, not the severity, carries that.

### 3.5 Headroom

```
if subject.face == null: abstain
if face.area < 0.03: abstain        // group shot, not a portrait
eyeY   = mean(leftEye.y, rightEye.y)
target = 0.33
err    = eyeY - target
severity = sstep(0.03, 0.15, |err|)
err > 0 → "Lower the camera"        // eyes too low = dead space above
err < 0 → "Raise the camera"
```

Too much headroom is the single most common amateur portrait mistake, which is
why this carries a high weight despite being simple.

### 3.6 Lead room

```
if face == null or |face.yaw| < 15°: abstain
gaze = sign(face.yaw)
ahead  = distance from face centroid to the frame edge in the gaze direction
behind = distance to the opposite edge
ratio  = ahead / (ahead + behind)
severity = sstep(0.0, 0.40, 0.60 - ratio)    // want ahead ≥ 60% of the width
fix = pan toward the gaze direction            // adds space in front of them
```

### 3.7 Shooting height

```
if subject.label not in {cat, dog, small-person}: abstain
if pitch > -25°: abstain                       // not shooting downward
severity = sstep(25°, 55°, |pitch|)
confidence = 0.6                               // heuristic; no age classifier exists
tip = "Crouch to their level"
```

"Small person" is inferred from a person box whose height is well under the
frame while the camera points steeply down. It is a guess, and the capped
confidence says so.

### 3.8 Backlight

```
needs mask (or bbox as a weaker fallback)
subjL = mean luma inside mask
bgL   = mean luma outside mask
ratio = bgL / max(subjL, 0.02)
if ratio < 1.8 or subjL > 0.35: severity 0
severity = sstep(1.8, 3.3, ratio)
tip = "They're backlit — move around them"
```

### 3.9 Blown highlights

```
clippedInSubject = fraction of subject-region pixels with luma > 250/255
severity = sstep(0.05, 0.25, clippedInSubject)
```

Measured **inside the subject only**. A clipped sky is normal and usually fine;
a clipped face is not. Measuring the whole frame makes this rule fire constantly
outdoors and get muted by the user within a day.

### 3.10 Crushed shadows

```
severity = sstep(0.12, 0.04, subjL)   // inverted: lower luma is worse
tip = "Find more light"
```

### 3.11 Background clutter

```
needs mask + edges
bgDensity   = edge pixels outside mask / area outside mask
subjDensity = edge pixels inside mask / area inside mask
if bgDensity < 0.12: severity 0                  // absolute floor, not just relative
severity = sstep(2.0, 4.0, bgDensity / max(subjDensity, 0.01))
confidence = 0.5
tip = "Step aside for a cleaner background"
```

The absolute floor matters: without it, any subject against a plain wall
produces a huge ratio from near-zero numbers and the rule fires on the cleanest
possible background.

### 3.12 Pole-in-head

```
if face == null: abstain
head = face.bbox expanded ×1.3
band = region from frame top down to head.bottom, head.width ×2.5 wide, head-centred
sobelX over band, then accumulate |gradient| per column
find the peak column; require:
  - continuous strong response from band top into the head box
  - column within head.width × 0.6 of head centre
severity = sstep(0.35, 0.75, normalisedColumnStrength)
tip = "Something's growing out of their head"
```

Column accumulation rather than a full Hough transform, over a small band rather
than the frame. Cheap enough to run every analysed frame.

### 3.13 Shake risk

```
if shakeEnergy < threshold or sceneLuma > 0.25: severity 0
severity = sstep(t, 2t, shakeEnergy)
tip = "Hold still"
```

### 3.14 Horizon placement

```
if subject != null and subject.confidence > 0.5: abstain   // landscape rule
sobelY, accumulate per row, find peak row r
require peak strength above threshold
if |r - 0.5| > 0.12: severity 0                            // already off-centre, fine
severity = sstep(0.12, 0.0, |r - 0.5|)
fix = tilt toward putting r on the nearer third
```

---

## 4. Scoring and arbitration

```
priority(v) = v.severity × v.confidence × weight[v.id]
```

| Rule | Weight |
| --- | --- |
| horizonLevel, edgeClipping | 1.0 |
| subjectSize | 0.9 |
| headroom, backlight | 0.8 |
| thirds | 0.7 |
| blownHighlights, poleInHead | 0.6 |
| shootingHeight, shakeRisk | 0.5 |
| leadRoom, horizonPlacement | 0.4 |
| clutter | 0.3 |

Overall score, abstaining rules excluded from both sums:

```
score = 100 × Σ wᵢ(1 - sevᵢ·confᵢ) / Σ wᵢ
```

Displayed score is EMA-smoothed with α = 0.25, or the ring vibrates.

The displayed tip is the highest-priority verdict, subject to hysteresis.

---

## 5. Hysteresis

Four constants, all exposed in the tuning panel (F19):

| Constant | Start | Meaning |
| --- | --- | --- |
| `entryFrames` | 5 | consecutive wins before a tip is shown |
| `exitFrames` | 5 | consecutive satisfied frames before dismissal |
| `minDwell` | 1.5s | a shown tip can't be replaced before this |
| `postSatisfyGap` | 0.8s | silence after a satisfied tip |

```
each frame:
  candidate = argmax priority, or null if all below 0.15
  if a tip is displayed:
     if its severity×confidence < 0.10 for exitFrames → satisfy it
        (haptic tick, green flash, start postSatisfyGap)
     else if minDwell elapsed and candidate differs and
             candidate.priority > displayed.priority × 1.4 → swap after entryFrames
  else if not in postSatisfyGap:
     if candidate stable for entryFrames → display it
```

The `× 1.4` margin on swaps stops two rules of near-equal priority from trading
places. The `postSatisfyGap` stops the app from chaining tips back to back,
which reads as nagging even when every individual tip is correct.

**Scene change flush:** if the subject IoU against the previous frame drops below
0.1 on a single frame, or `relativeYaw` moves more than 25° in under a second,
clear all hysteresis state. A tip computed for a scene you've turned away from is
always wrong.

An earlier draft required 3 *consecutive* low-overlap frames. That never fires:
after a clean jump the box is stable again from the very next frame, so the
counter resets — it detects a flickering subject, not a changed scene. One frame
is the right trigger, and false positives are cheap, because flushing only costs
the entry window's worth of silence. The sticky term in subject selection (§2)
already suppresses spurious jumps upstream.

---

## 6. Best-frame capture

Ring buffer of the last 12 analysed frames with `(jpegBytes?, score, time)`.
Only the last ~6 hold pixel data; the rest are scores only, to bound memory.

On shutter press: take the max score within ±400ms of the press. If no buffered
frame qualifies or the buffer isn't warm, save the pressed frame immediately.
Shutter latency must not increase — correctness loses to responsiveness here.

---

## 7. Scene Scout

```
on press-and-hold:
  reset relativeYaw to 0, clear sample ring (cap 60 samples ≈ 12s)
  every 200ms: push (relativeYaw, relativePitch, score, 96px thumbnail)

on release:
  smooth scores over a 3-sample window      // one lucky frame shouldn't win
  best = argmax
  if best.score - currentScore < 8: "You're already on the best framing"
  else: show arrow at (best.yaw - currentYaw), updating live as the user turns
        when |Δyaw| < 5°, snap, show the thumbnail, return to Live Coach
```

Yaw comes from gravity-compensated gyro integration, reset per session. Over a
12s session drift is a few degrees — well inside the 5° snap tolerance. No
magnetometer, no GPS, no AR session.

---

## 8. Testability

`CoachEngine` takes `(FrameAnalysis, DeviceAttitude)` and returns `CoachState`.
It holds the hysteresis state but touches no Flutter, no camera and no clock
beyond an injected monotonic time source.

That makes the whole coaching layer replayable: record a sequence of analyses
from a real device, replay it in a unit test, assert on how many times the tip
changed. Since there is no ground truth for the weights and constants, this
replay harness is the only way to tune them without regressing by feel.
