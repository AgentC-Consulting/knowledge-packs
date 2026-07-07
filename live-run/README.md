# live-run/ — the measured before/after run on record

This directory is the evidence behind every number quoted on the
[Pages site](https://agentc-consulting.github.io/knowledge-packs/) and in
[`RESULTS.md`](RESULTS.md). It was produced in one sitting on 2026-07-07 on a single
M1 Max (32 GB) and is checked in **verbatim** — including the caveats and the ablation
that failed.

Contents:

- `RESULTS.md` — the full write-up: environment, exact commands, before/after table,
  ablations, honest read, caveats, artifact hashes. Paths inside it refer to the working
  directory the run happened in; the files they point to are the ones checked in here.
- `reports/base.eval.json`, `reports/adapter.eval.json`, `reports/adapter-4k.eval.json` —
  per-item eval reports (question, gold answer, full model completion, verdict for every
  one of the 100 items). Published per-item, not just aggregates, per the project's rules.
- `pack/eval/memorization.jsonl`, `pack/eval/heldout_sources.jsonl` — the two 50-item
  eval sets (30 MC + 20 exact-recall each). `heldout_sources` is the overclaiming control.
- `data/train.jsonl`, `data/valid.jsonl` — the 471 + 24 training pairs (mlx chat format).
- `generate_pack.py`, `run_eval.py` — the standalone Python generator/harness used for
  this run. It predates the Crystal `packsmith` toolchain in this repo and is kept as-is
  for reproducibility of these exact numbers; new packs should use `packsmith`.

Not checked in: the adapter safetensors (156 MB). Its sha256 is recorded in `RESULTS.md`
(`8f88465b…deba6c76`) and in the reports that were run against it.

One-line honest read: exact recall of trained facts went **1/20 → 11/20** under held-out
phrasings, while the never-trained control set stayed flat (9/50 → 7/50) — fact injection
is real, and the adapter learned the facts, not the framework. The eval questions are
synthetic and not yet hand-reviewed, so these are lab notes, not a product headline.
