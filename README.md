# PerfectFrame

A Flutter camera app that coaches composition in real time. It watches the live
preview, tells you *one specific thing* to do right now — "tilt right 3°",
"crouch down", "step closer", "something's growing out of their head" — and
lights up the shutter once the frame is actually good.

It is not a filter app and it does no editing. PerfectFrame ends at the shutter.

The differentiator over the stock camera is that **it explains itself**: every
tip maps to a named compositional rule, so the app can eventually tell you what
you have actually gotten better at.

## Status

Design complete, proof of concept in progress. Android only for now.

## Documentation

Everything lives in [`docs/`](docs/), indexed from [`docs/README.md`](docs/README.md).

| Doc | What's in it |
| --- | --- |
| [concept](docs/concept.md) | What the app is, the two modes, who it's for |
| [features](docs/features.md) | Feature catalogue by priority: behaviour, states, edge cases |
| [coaching-rules](docs/coaching-rules.md) | The rule engine at a glance |
| [logic](docs/logic.md) | The algorithms: subject selection, rule math, scoring, hysteresis |
| [architecture](docs/architecture.md) | Frame pipeline, threading, sensor fusion, packages |
| [poc](docs/poc.md) | The three unknowns the PoC must answer, and its success criteria |
| [roadmap](docs/roadmap.md) | Phased build order, known hard parts, stretch ideas |

Start with `concept` → `features` → `logic` for what the app does, and
`architecture` → `poc` → `roadmap` for how it gets built.

## The two modes

**Live Coach** — point at something. A subject box snaps on, a score ring fills,
and exactly one actionable tip shows at a time with a haptic tick when you
satisfy it.

**Scene Scout** — hold and pan the room. The app scores every direction it sees,
then points you back at the best one: *"best framing was 40° to your left."*
Relative gyro yaw only; no GPS, no AR.

## Proof of concept

The PoC targets three unknowns and nothing else:

1. Can detections be mapped into preview space correctly across real Android
   devices, both cameras, both orientations?
2. Does the analysis loop fit in ~60ms on a weak device without stuttering the
   preview?
3. With hysteresis on, does a single tip feel stable and correct in a real room?

See [`docs/poc.md`](docs/poc.md) for scope, success criteria and pivot triggers.

## Installing a PoC build

Signed debug APKs are published to [Releases](../../releases) for sideloading on
Android. Download the `-universal` APK unless you know your device's ABI.

## Licence

Not yet decided.
