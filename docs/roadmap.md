# Roadmap

## Phases

### Phase 0 — a weekend

Camera preview, thirds-grid overlay, IMU horizon level indicator, capture, save
to gallery.

No image analysis at all. This proves the overlay and capture pipeline end to
end, and the horizon level alone is already genuinely useful. Everything after
this builds on a pipeline that is known to work.

**Done when:** you can shoot a level photo and find it in the system gallery.

### Phase 1 — the actual product

Image stream wired up, ML Kit subject and face detection, subject box on the
overlay, the geometry rules (thirds, subject size, edge clipping, headroom),
score ring, shutter glow, and hysteresis.

Most of the schedule risk lives here, in the image-format work rather than in the
rules. The rules are a few hundred lines of arithmetic.

**Done when:** the coach gives a correct, stable, single tip on a real subject in
a real room, and the preview never stutters.

### Phase 2 — smart rather than geometric

Histogram rules (backlight, blown highlights, crushed shadows), background
clutter from the segmentation mask, pole-in-head, best-frame buffer and optional
auto-capture.

This is where tips stop feeling like a protractor and start feeling like advice.

### Phase 3 — the memorable feature

Scene Scout: pan-to-find with relative yaw, peak memory, arrow back. Plus the
gallery that shows each saved shot with the verdicts it was captured under.

### Phase 4 — a reason to open it twice

NIMA aesthetic scoring as a second opinion, and progress statistics — "you've
improved at headroom; horizons are still your weak spot." This is what makes the
app a tutor rather than a gadget.

Phases 0 and 1 together are a shippable app. Everything after is upside, and the
order of 2-4 can change freely based on what feels weakest in use.

## Known hard parts

### 1. YUV420 → ML Kit conversion on Android

The classic Flutter camera tar pit. Plane strides, row padding, rotation and
front-camera mirroring all vary by device, and a mistake produces either a
garbled detection input or silently mirrored advice.

*Mitigation:* isolate it behind one adapter with a tested coordinate transform
(see `architecture.md`), and test on at least two physically different Android
phones before trusting any rule output. iOS gives BGRA and is much easier —
don't let iOS-only testing hide this.

### 2. Low-end Android latency

ML Kit stream mode is fast, but a budget device plus segmentation plus Hough
lines will overrun the frame budget.

*Mitigation:* the three-level degradation ladder, driven by measured latency.

### 3. Being annoying

A wrong tip is worse than silence, and a flickering tip reads as a broken app.

*Mitigation:* confidence gating, hysteresis with a minimum dwell time, one tip
at a time, quiet mode, per-rule mute, and automatic back-off after repeated
dismissals.

### 4. Scenes with no clear subject

ML Kit's generic object detector is coarse and will abstain on landscapes, food
and abstract scenes — a large share of real photos.

*Mitigation:* fall back to a saliency-ish heuristic (centre-weighted contrast
plus edge density) to pick a region of interest, and lower the confidence on
geometry rules when operating on it. Do not force a box onto a scene that
doesn't have one; prefer the sensor rules and horizon placement there.

### 5. Tuning with no ground truth

There is no objective answer to how much a headroom violation should weigh.

*Mitigation:* a debug panel exposing every weight and hysteresis constant, plus a
recorded-frame harness so `CoachEngine` can be replayed against saved sequences
in unit tests. Tune against your own photo library first.

## Stretch ideas

- **Angle Explorer** — after a shot, propose three alternate angles as small
  diagram cards: "from knee height", "step 2m left", "closer, fill the frame".
- **Golden hour and sun direction** from time, GPS and compass: "sun's behind
  your left shoulder — good, keep it there."
- **Shot recipes** — share a framing as a reusable overlay so someone else can
  reproduce the composition.
- **AR arrows** via ARCore/ARKit for Scene Scout, replacing the 2D compass arrow.
- **On-device caption** of the scene for the gallery.
