# Concept

## Pitch

PerfectFrame is a camera that coaches you. It watches the live preview and tells
you *one specific thing* to do right now — "tilt left 3°", "crouch down", "step
closer", "that pole is growing out of his head" — then lights up the shutter when
the frame is actually good.

It is not a filter app. It is a photography tutor that lives in the viewfinder.

## Why not just use the stock camera

Every phone camera already fixes exposure, focus and colour. None of them fix the
thing that actually separates a good photo from a bad one: **where you are
standing and where you are pointing.** That is a human decision, and it is
learnable — but nothing teaches it at the moment it matters.

PerfectFrame's differentiator is that **it explains itself.** Every tip maps to a
named compositional rule, so after a month of use the app can tell you what you
have actually gotten better at. That turns a one-shot novelty into something
worth opening twice.

## The two modes

### 1. Live Coach — the core

Point at something.

- A score ring fills in the corner.
- A subject box snaps onto whatever the app thinks you're shooting.
- Exactly one tip shows at a time, at the bottom, phrased as an action.
- A haptic tick fires the moment you satisfy it.
- The shutter button glows once the score crosses the threshold.

One tip at a time is a hard rule, not a default. A wall of advice is unusable in
the two seconds you have before the moment passes.

### 2. Scene Scout — the "find a better subject" half

Hold the scout button and slowly pan the room. The app scores every direction it
sees and remembers the peak. Let go, and an arrow points you back:

> best framing was 40° to your left — the window seat

This works off relative device yaw from the gyroscope, so it needs no GPS, no
mapping and no ARCore. It is the feature people will remember from a demo, and
it answers the "give me a better object" half of the idea rather than only the
"better angle" half.

## Who it's for

- People who take a lot of photos and know theirs are mediocre but can't say why.
- Parents and pet owners, who hit the same three mistakes constantly (shooting
  from standing adult height, too much headroom, subject dead-centre).
- Beginners with a decent phone and no interest in reading a photography book.

Not for: professionals, or anyone who wants editing. PerfectFrame ends at the
shutter.

## Design principles

1. **Never block the preview.** A stuttering viewfinder kills the app's
   credibility instantly. Analysis is best-effort and drops frames when behind.
2. **One tip, actionable in under two seconds.** If the fix takes longer than
   that, the moment is gone and the tip is noise.
3. **A wrong tip is worse than no tip.** Gate on confidence; stay silent when
   unsure.
4. **Explain, don't just score.** A bare number teaches nothing.
5. **Heuristics before models.** Explainable rules ship in weeks and produce the
   text you need for coaching. Learned aesthetic scoring comes later, as a
   second opinion.

## Name

Working name: PerfectFrame. Alternatives considered: Framewright, Nudge,
Viewfinder, Second Eye.
