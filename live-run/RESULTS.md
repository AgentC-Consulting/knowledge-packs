# Live Experiment Results — Amber Knowledge Pack, Before/After Eval

Date: 2026-07-07 (UTC). All numbers below were **measured on this machine in this run**.
Nothing here is estimated or extrapolated. Wall-clock for the whole leg (docs → pack →
baseline eval → train → re-eval → this report): ~55 minutes including exploration.

## Environment

| Item | Value |
|---|---|
| Machine | Apple M1 Max, 32 GB, macOS 26.5 |
| Python | 3.11.13 (uv venv) |
| mlx-lm / mlx / transformers | 0.31.3 / 0.31.2 / 4.57.6 (`transformers<5` pin required — with mlx-lm 0.31.3, transformers 5.x broke the import) |
| Base model | `mlx-community/SmolLM-135M-Instruct-4bit` (HF cache, 75 MB) |
| Sources | `amberframework/docs` @ `3648105` (2024-10-23), 81 markdown files, local clone |

## Pack generation (deterministic no-model mode, SPEC §5B)

Generator: `generate_pack.py` (standalone scratch implementation consistent with the
spec format; the Crystal `packsmith` toolchain supersedes it). Heading-chunked units, cloze
facts = sentences containing exactly one blankable inline-code term.

- Units: 336 total → split BEFORE generation by `sha256(unit_id + "kp-amber-v1")` → 262 train / 74 eval (80/20 by hash)
- Facts: 165 from train units, 68 from eval units (deduped by normalized blanked sentence,
  train-first — a sentence appearing in both splits stays in train and is excluded from eval)
- Training data: 471 train + 24 valid pairs, mlx chat format. 3 pairs per fact: 2 cloze
  phrasings + 1 multiple-choice phrasing
- Determinism controls: split salt `kp-amber-v1`, eval RNG seed `20260707`, train-pair RNG
  seed `20260708` (independent, so eval option orderings are never replicated in training) —
  all in `generate_pack.py`
- Contamination guard (fail-closed, exit 5): verbatim eval-question-in-train check,
  held-out-unit-ID exclusion, normalized-overlap check — **passed**

### Two eval sets (50 items each: 30 MC + 20 recall, all scored at temp 0)

1. **memorization** — questions about facts that ARE in the training data, asked through
   question templates that never appear in training. The underlying blanked sentence is shared
   with training *by design*: this is a **trained-fact probe measuring fact injection, not a
   source-held-out eval**. MC gold letters: A 6 / B 13 / C 6 / D 5 (train MC pairs:
   A 37 / B 35 / C 42 / D 44 — roughly uniform, so letter-prior learning can't explain a
   B-heavy gain, and the headline signal is recall, not MC).
2. **heldout_sources** — facts drawn from the 74 eval-split units, which contributed **zero
   training examples** (unit-ID exclusion; exact-duplicate blanked sentences are deduped into
   train, so none of these sentences appear in training in any generated pair). Semantic
   restatements of the same fact worded differently inside a train unit cannot be fully
   excluded by these guards. This is the leakage/overclaiming control: a memorization-only
   pack should NOT improve here. MC gold letters: A 9 / B 7 / C 10 / D 4.

Scoring — a **simplified variant of SPEC §6**, deviations stated plainly: MC = first
standalone A–D letter in the completion (SPEC calls for JSON parsed to a typed enum with one
bounded retry; this run used plain-text parsing and no retry); no parseable letter scores
wrong and is counted in the invalid rate. Recall = normalized gold term **substring-matched**
against the temp-0 completion (SPEC calls for normalized exact match or answer-key regex;
substring matching is more permissive and can in principle credit incidental mentions).
Identical harness and scoring for base and adapter — every comparison below is like-for-like.

## Training (recon-verified mlx_lm path)

```
python -m mlx_lm lora --model mlx-community/SmolLM-135M-Instruct-4bit --train \
  --data data --adapter-path adapters/amber-demo --iters 2000 --batch-size 2 \
  --num-layers 8 --learning-rate 1e-4
```

Measured: **62.77 s wall**, ~33.5 it/s, peak 0.42 GB, val loss 4.939 → 0.530.
Adapter sha256 `8f88465b…deba6c76` (the exact artifact the "after" numbers were run on).
No `--seed` was passed (mlx-lm default), so bit-exact adapter reproduction is not guaranteed;
the hashes below identify the exact artifacts these numbers were measured on.

## Before/after results (counts before percentages; per-probe-type rows are primary, "overall" mixes two scoring mechanics and is secondary)

| Eval set | Metric | Base | Adapter (2000 it) |
|---|---|---|---|
| **memorization** | recall, normalized substring (20) | 1/20 | **11/20** |
| | MC (30) | 2/30 | 6/30 |
| | invalid MC rate | 10/30 | 2/30 |
| | overall (secondary) | 3/50 (6%) | 17/50 (34%) |
| **heldout_sources** (control) | recall, normalized substring (20) | 2/20 | 0/20 |
| | MC (30) | 7/30 | 7/30 |
| | invalid MC rate | 6/30 | 0/30 |
| | overall (secondary) | 9/50 (18%) | 7/50 (14%) |

Per-item records: `reports/base.eval.json`, `reports/adapter.eval.json` (question, gold,
full completion, verdict for every item). Eval passes took 14.6 s (base) / 5.9 s (adapter)
for all 100 items.

### Ablations actually run (all measured; per-item reports checked in unless noted)

- **Learning-rate contrast at matched budget** — same data, same 2000 iterations, only lr
  differs (this is the "silent training failure" measurement, now on the published dataset):
  - lr **1e-5** (mlx-lm default), `reports/adapter-lr1e5-2000.eval.json`, 65.0 s: val loss
    4.939 → 1.960, memorization recall **2/20** (base: 1/20), memorization overall 8/50.
    Loss fell dramatically; almost no facts went in.
  - lr **1e-4** (primary run above): val loss 4.939 → 0.530, memorization recall **11/20**.
  - At 300 iterations (~1 epoch of 471 pairs) neither lr shows much yet: lr 1e-5 recall 1/20
    (`reports/adapter-lr1e5-300.eval.json`), lr 1e-4 recall 2/20
    (`reports/adapter-lr1e4-300.eval.json`). On this dataset, injection needed both the higher
    lr AND more epochs — loss curves alone predicted none of this.
- **4000 iters** (`reports/adapter-4k.eval.json`, 123.2 s): memorization 18/50, heldout 5/50,
  val loss 0.530 → 0.546. Diminishing returns + val uptick → 2000 iters kept as primary.
- **Cloze-only training data** (first attempt, 1000 iters on 330 pairs from an earlier
  generator revision and its own eval set — hence base MC 8/30 here vs 2/30 in the primary
  run; report not retained, numbers transcribed from the run log): recall improved 1/20 →
  7/20 but MC *collapsed* 8/30 → 1/30 with 25/30 invalid — the adapter answered every MC
  question with a term instead of a letter. Fixed by adding the MC-format training pairs.
  This format-brittleness failure is itself publishable material for the "did my LoRA
  actually learn anything?" page.

## Honest read of the numbers

- **Fact injection is real and measured**: recall of trained facts (normalized-substring
  scoring at temp 0) went 1/20 → 11/20 under held-out question templates; overall
  memorization accuracy 3/50 → 17/50 (+14 items, secondary metric).
- **The control set showed no measurable gain** on source units that contributed zero
  training examples (9/50 → 7/50;
  MC flat at 7/30) — consistent with the adapter learning the trained facts rather than "the
  Amber framework." A single 50-item synthetic control bounds that claim; it cannot prove the
  absence of leakage or of subtler transfer.
- **Format compliance improved**: invalid MC responses dropped 10/30 → 2/30 and 6/30 → 0/30
  (under the permissive first-letter parser; a stricter JSON parser would likely show larger
  absolute invalid rates on both sides).

## Caveats (publish these verbatim alongside any headline)

1. 135M-parameter 4-bit model: floor-level capability; MC even after training (6/30) is at
   or below the 25% guessing chance — only the recall probes show clear signal. The
   headline is the recall delta, not MC.
2. 50-item eval sets: no CI intervals at this n; counts are reported, percentages are
   decoration. SPEC requires 100–200 MC + 30–50 hand-reviewed questions for any public
   headline number — **this run's questions are synthetic and NOT hand-reviewed yet.**
   Treat everything here as lab notes.
3. Deterministic template generation (mode B): tests memorization/lookup recall only — no
   conceptual synthesis, no troubleshooting judgment (SPEC's stated quality ceiling).
4. The memorization set shares facts (and the underlying blanked sentences) with training by
   design — that is what a fact-injection probe measures; only the question templates are
   held out. It must never be described as a source-held-out eval. The heldout_sources set
   is the guard against overclaiming.
5. Base-vs-adapter heldout differences (recall 2/20 → 0/20) are single-item-scale noise.
6. amberframework/docs has no LICENSE file in the repo (the framework itself is MIT). The
   pack therefore ships condensed/rewritten source units with attribution, not verbatim
   copies, and the dataset card must state the docs-license situation explicitly.
7. `run_eval.py` MC parsing accepts the first standalone A–D letter anywhere in the
   completion, and recall scoring is normalized-substring — both more permissive than the
   packsmith harness spec (JSON-enum MC with bounded retry; exact/regex recall). Applied
   identically to both models; stated for reproducibility.

## Reproduce

From the repo's `live-run/` directory (paths inside the scripts default to the script's own
directory; override with env vars):

```
cd live-run
uv venv && uv pip install mlx-lm 'transformers<5'
KP_DOCS_ROOT=/path/to/amberframework-docs-clone python generate_pack.py   # exits 5 on contamination
python run_eval.py base
python -m mlx_lm lora --model mlx-community/SmolLM-135M-Instruct-4bit \
  --train --data data --adapter-path adapters/amber-demo --iters 2000 --batch-size 2 \
  --num-layers 8 --learning-rate 1e-4
python run_eval.py adapter adapters/amber-demo
```

`KP_DOCS_ROOT` must point at a clone of `amberframework/docs` at commit `3648105` for the
generated files to hash-match. Generation is fully deterministic (fixed salt + seeds);
training is not seeded, so expect similar — not identical — adapter numbers.

Artifact hashes (sha256):
- `data/train.jsonl` `5cfd5e7d223c6e32407e1d698844ae49177554d84153cab7b4482122c211bd9e`
- `pack/eval/memorization.jsonl` `29e08a2987f0be727117546ceb3783a028166ff72b662d3a9916bdbd1fde8804`
- `pack/eval/heldout_sources.jsonl` `0a4e372e09eb53e1c9eae7f2af94ef9c877836dc6bb698c4fe4a0f732df5dfa3`
- `adapters/amber-demo/adapters.safetensors` `8f88465b98309f4001d85b53eae959e4f22dae3155fc1e43a60f5b90deba6c76`

## HF adapter gate (SPEC §10.2)

The adapter improves the disclosed memorization eval (3/50 → 17/50) and the control set shows
no held-out-source gain, which is consistent with honest fact injection (it does not prove
the absence of subtler effects — see caveats). Gate **conditionally passed** for the
fact-injection framing — but publish only with the memorization-vs-control distinction stated
plainly, and only after the hand-review requirement (caveat 2) is satisfied or the claim is
framed as "run the harness yourself."
