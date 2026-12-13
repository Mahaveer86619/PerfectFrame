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
| [poc-findings.md](poc-findings.md) | Measured results against those criteria |
| [roadmap.md](roadmap.md) | Phased build order, known hard parts, stretch ideas |

Read `concept` → `features` → `logic` for what the app does, `architecture` →
`poc` → `roadmap` for how it gets built. `coaching-rules` is the summary table;
`logic` is the authoritative spec where the two overlap.

## Status

The [PoC](poc.md) is built and lives in [`../poc/`](../poc). It analyses clean,
passes its test suite and produces a release APK. What remains is the part only a
physical device can answer: the Q1/Q2/Q3 measurements, per the protocol in
[`../poc/README.md`](../poc/README.md). Results go in `poc-findings.md`.

Three things found while building contradicted this design and have been
corrected in place: the horizon tip direction ([logic](logic.md) §3.1), the
absence of a person class in ML Kit's base detector ([logic](logic.md) §2), and
the scene-change trigger ([logic](logic.md) §5).

## Conventions

These docs hold the design, flow and architecture explanations — code carries
comments only for non-obvious constraints. When behaviour changes, update the
relevant doc here in the same change.
