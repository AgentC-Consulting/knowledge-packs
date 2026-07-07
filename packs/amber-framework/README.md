# Amber Framework Knowledge Pack

Teach your local model the [Amber web framework](https://amberframework.org).

This is the flagship demo pack for the [knowledge-packs toolchain](../../README.md): curated
source markdown about Amber's routing, pipelines, controllers, CLI, configuration, views,
WebSocket channels and models, compiled into schema-validated training JSONL plus a
contamination-guarded held-out eval set.

## What's inside

```text
pack.manifest.json          format, provenance, split recipe, file hashes
sources/curated/*.md        curated source material (condensed/rewritten from the Amber docs)
sources/source_index.jsonl  every source unit with raw + normalized sha256
generated/                  training JSONL (canonical records + mlx/alpaca/sharegpt views)
eval/                       held-out questions + answer key (never seen by training)
reports/                    eval reports produced by `packsmith eval` / `diff`
```

## Rebuild it yourself

```bash
packsmith build packs/amber-framework            # deterministic mode, no model needed
packsmith verify packs/amber-framework           # hashes, schemas, contamination guard
```

The checked-in build uses **deterministic mode**: template synthesis with a stated quality
ceiling — it tests memorization and lookup-like recall only, no conceptual synthesis, no
troubleshooting judgment. It exists so the pack builds and evaluates end-to-end with zero
models or API keys.

## Honesty notes

- The split happens BEFORE generation, by source-unit hash. Eval questions come only from
  source sections that training never saw. `packsmith verify` re-checks this and fails
  closed (exit 5) on any contamination.
- Base models are declared with role `target` until a before/after eval run on record
  flips them to `tested`. No `tested` flag without a checked-in report.
- This pack does not turn a small model into a reliable framework expert. It tests whether
  a local adapter measurably improves source-specific recall and simple usage knowledge
  under a disclosed eval harness.

## Sources & license

Curated, condensed and rewritten from the Amber Framework documentation
([amberframework/docs](https://github.com/amberframework/docs)) — attribution recorded in
`pack.manifest.json` under `sources.attribution`. The Amber framework itself is MIT; its docs
repository carries no explicit LICENSE file, which is why this pack ships rewritten source
units rather than verbatim copies. Pack contents (the rewritten units, generated data, eval
sets) are MIT.

---

Built by the team at AgentC Consulting — https://agentc.consulting?ref=kp-demo
