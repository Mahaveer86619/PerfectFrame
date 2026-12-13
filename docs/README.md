# PerfectFrame — documentation

A Flutter camera app that coaches composition in real time: it watches the live
preview, tells you one specific thing to do right now, and lights up the shutter
when the frame is actually good.

## Index

| Doc | What's in it |
| --- | --- |
| [concept.md](concept.md) | What the app is, the two modes, who it's for, why it isn't the stock camera |
| [features.md](features.md) | The feature catalogue by priority: behaviour, states, edge cases |
| [coaching-rules.md](coaching-rules.md) | The rule engine at a glance: every signal and the tip it produces |
| [logic.md](logic.md) | The algorithms: subject selection, rule math, scoring, hysteresis, scout |
| [architecture.md](architecture.md) | Frame pipeline, isolates, sensor fusion, state management, packages |
| [poc.md](poc.md) | The three unknowns the PoC must answer, its scope and success criteria |
| [roadmap.md](roadmap.md) | Phased build order, known hard parts, stretch ideas |

Read `concept` → `features` → `logic` for what the app does, `architecture` →
`poc` → `roadmap` for how it gets built. `coaching-rules` is the summary table;
`logic` is the authoritative spec where the two overlap.

## Status

Design stage. No code yet. The [PoC](poc.md) is the next step — it targets the
three open unknowns, chiefly whether detections can be mapped into preview space
correctly across real Android devices.

## Conventions

These docs hold the design, flow and architecture explanations — code carries
comments only for non-obvious constraints. When behaviour changes, update the
relevant doc here in the same change.
