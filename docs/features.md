# Feature plan

Features are grouped by whether they are required for a first release. Each one
lists the user-facing behaviour, the states it can be in, and the edge cases that
have to be handled or it will feel broken.

Logic and math live in [logic.md](logic.md); this doc is behaviour only.

---

## Must have — v1

### F1. Preview and capture

Full-bleed camera preview, shutter button, front/back toggle, flash mode cycle.
Portrait and landscape.

- **States:** initialising, permission denied, ready, capturing, error.
- **Edge cases:** permission denied needs a settings deep link, not a dead
  screen. Another app stealing the camera (a call) must recover on resume.
  Rotation must not drop the image stream.

### F2. Horizon level

A level indicator on the overlay: a short line that tilts opposite the device
roll, turning green inside a 1° dead zone. Numeric degrees next to it.

- **Suppressed when** the device pitch is beyond ±60° — roll is meaningless when
  you're shooting straight down at a table or straight up, and showing a wild
  spinning number there destroys trust in the whole app.
- **Edge case:** on a moving vehicle the accelerometer lies. Not worth solving;
  the indicator just has to not be jumpy, which the complementary filter handles.

### F3. Thirds grid

Two-by-two grid lines at the third intersections. Toggleable; off by default
after the first week of use (tracked in prefs).

### F4. Subject detection and box

A box drawn around the chosen primary subject, with a one-word label when the
class is known ("person", "dog").

- **States:** confident subject, low-confidence saliency fallback (box drawn
  dashed), no subject (no box at all).
- **Edge cases:** multiple people — pick one and stick to it (temporal
  stickiness in logic.md), because a box that hops between two faces makes every
  geometry tip flicker. Front camera must un-mirror coordinates or the box lands
  on the wrong side.

### F5. The coach — one tip at a time

A single tip card at the bottom: imperative text plus an optional direction
arrow. Appears after its entry window, dismisses after its exit window, holds a
minimum dwell time.

- **States:** silent (nothing worth saying), showing tip, tip just satisfied
  (brief green flash + haptic, then gap before the next tip).
- **Edge cases:** scene changes completely (you turn around) — flush hysteresis
  state rather than letting a stale tip ride. No subject means geometry rules
  abstain, so the coach may legitimately say nothing for long stretches; that
  must feel intentional, not like a hang.

### F6. Score ring and shutter glow

A ring around the shutter fills 0-100 with the composition score. Past the
threshold (start at 78) the shutter glows.

- **Edge case:** the score must be smoothed or the ring vibrates. Same filter
  family as hysteresis, shorter window.

### F7. Haptic confirmation

A light tick the moment a displayed tip becomes satisfied. This is the main
reward loop — it has to be immediate and must never fire on a false positive,
so it is gated on the same confidence as the tip itself.

### F8. Save to gallery

Saves to the system gallery via `gal`, with EXIF orientation correct.

### F9. Quiet mode

One toggle: score ring only, no tip text, no haptics. For when you know what
you're doing and just want the level and the grid.

---

## Should have — v1.1

### F10. Best-frame capture

The shutter saves the highest-scoring frame in a short window around the press
rather than the exact frame pressed. Invisible when it works.

- **Edge case:** must never add perceptible shutter lag. If the buffer isn't
  ready, save the pressed frame and move on.

### F11. Light rules

Backlight, blown highlights, crushed shadows. Tips are about moving, not about
settings — "move around them" beats "lower exposure" for the target user, though
both exist.

### F12. Pole-in-head

Fires when a strong vertical runs into the subject's head. High delight value;
restricted search region keeps it cheap.

### F13. Background clutter

The noisiest rule and the lowest-weighted. Ships last in this group, muted by
default if it proves unreliable in the field.

### F14. Auto-capture

Optional: fires automatically at a score peak above threshold, with a 2s
cooldown and a visible countdown so it's never a surprise.

### F15. Shot history

A gallery of shots taken in-app, each showing the verdicts at capture time —
"this one worked: level, thirds, clean background". This is the record that
Phase 4 statistics are computed from, so it ships before them even though the
payoff is later.

---

## Could have — v1.2+

### F16. Scene Scout

Hold to pan, release to be pointed back at the best framing seen. The demo
feature. Needs relative yaw only, no GPS or AR.

- **Edge cases:** if the best direction is where you already are, say so rather
  than drawing a meaningless arrow. Sessions cap at ~12s so gyro drift stays
  under a few degrees.

### F17. Per-rule mute and auto back-off

Dismiss a tip as wrong from the history view; three dismissals auto-mutes that
rule and tells the user it did.

### F18. Progress statistics

Weekly: which rules you now satisfy on the first try versus which still need
coaching. The thing that makes the app a tutor.

### F19. Tuning panel

Developer-facing, kept in the shipped build behind a gesture: every rule weight,
every hysteresis constant, live latency numbers. There is no ground truth for
these values, so they have to be tunable on a real device in a real room.

---

## Not in scope

Editing, filters, video, cloud sync, social features, manual exposure controls,
RAW. PerfectFrame ends at the shutter. Learned aesthetic scoring (NIMA) and AR
arrows are deferred, not rejected — see [roadmap.md](roadmap.md).
