# Live Experiment Results — Amber Knowledge Pack, Before/After Eval

Date: 2026-07-07 (UTC). All numbers below were **measured on this machine in this run**.
Nothing here is estimated or extrapolated. Wall-clock for the whole leg (docs → pack →
baseline eval → train → re-eval → this report): ~55 minutes including exploration.

## Environment

| Item | Value |
|---|---|
| Machine | Apple M1 Max, 32 GB, macOS 26.5 |
| Python | 3.11.13 (uv venv at `recon/mlx_smoke/.venv`) |
| mlx-lm / mlx / transformers | 0.31.3 / 0.31.2 / 4.57.6 (`transformers<5` pin required — 5.x breaks mlx-lm import) |
| Base model | `mlx-community/SmolLM-135M-Instruct-4bit` (HF cache, 75 MB) |
| Sources | `amberframework/docs` @ `3648105` (2024-10-23), 81 markdown files, local clone at `/Users/crimsonknight/open_source_coding_projects/amber_docs` |

## Pack generation (deterministic no-model mode, SPEC §5B)

Generator: `live_run/generate_pack.py` (standalone scratch implementation consistent with the
spec format; the Crystal `packsmith` toolchain supersedes it). Heading-chunked units, cloze
facts = sentences containing exactly one blankable inline-code term.

- Units: 336 total → split BEFORE generation by `sha256(unit_id + "kp-amber-v1")` → 262 train / 74 eval (80/20 by hash)
- Facts: 165 from train units, 68 from eval units (deduped by normalized blanked sentence)
- Training data: 471 train + 24 valid pairs, mlx chat format. 3 pairs per fact: 2 cloze
  phrasings + 1 multiple-choice phrasing (options shuffled with an independent RNG)
- Contamination guard (fail-closed, exit 5): verbatim eval-question-in-train check,
  held-out-unit-ID exclusion, normalized-overlap check — **passed**

### Two eval sets (50 items each: 30 MC + 20 exact-recall, all scored at temp 0)

1. **memorization** — held-out *phrasings* of facts that ARE in the training data.
   Measures fact injection. Question templates never appear in training; MC option
   orderings/distractors are independently sampled.
2. **heldout_sources** — facts from the 74 eval-split units that were NEVER trained in any
   phrasing. This is the leakage/overclaiming control: a memorization-only pack should NOT
   improve here.

Scoring (SPEC §6 strict-parse variant): MC = first standalone A–D letter in the completion,
no parseable letter scores wrong and is counted in the invalid rate; recall = normalized gold
term substring-matched against the temp-0 completion. Identical harness for base and adapter.

## Training (recon-verified mlx_lm path)

```
python -m mlx_lm lora --model mlx-community/SmolLM-135M-Instruct-4bit --train \
  --data data --adapter-path adapters/amber-demo --iters 2000 --batch-size 2 \
  --num-layers 8 --learning-rate 1e-4
```

Measured: **62.77 s wall**, ~33.5 it/s, peak 0.42 GB, val loss 4.939 → 0.530.
Adapter sha256 `8f88465b…deba6c76` (the exact artifact the "after" numbers were run on).

## Before/after results (counts before percentages)

| Eval set | Metric | Base | Adapter (2000 it) |
|---|---|---|---|
| **memorization** | overall | **3/50 (6%)** | **17/50 (34%)** |
| | MC (30) | 2/30 | 6/30 |
| | exact recall (20) | 1/20 | **11/20** |
| | invalid MC rate | 10/50 | 2/50 |
| **heldout_sources** (control) | overall | **9/50 (18%)** | **7/50 (14%)** |
| | MC (30) | 7/30 | 7/30 |
| | exact recall (20) | 2/20 | 0/20 |
| | invalid MC rate | 6/50 | 0/50 |

Per-item records: `reports/base.eval.json`, `reports/adapter.eval.json` (question, gold,
full completion, verdict for every item). Eval passes took 14.6 s (base) / 5.9 s (adapter)
for all 100 items.

### Ablations actually run (all measured)

- **4000 iters** (`reports/adapter-4k.eval.json`, 123.2 s): memorization 18/50, heldout 5/50,
  val loss 0.530 → 0.546. Diminishing returns + val uptick → 2000 iters kept as primary.
- **Cloze-only training data** (first attempt, 1000 iters on 330 pairs, 30.8 s): recall
  improved 1/20 → 7/20 but MC *collapsed* 8/30 → 1/30 with 25/50 invalid — the adapter
  answered every MC question with a term instead of a letter. Fixed by adding the MC-format
  training pairs. This format-brittleness failure is itself publishable material for the
  "did my LoRA actually learn anything?" page.
- (Earlier recon, separate data: default lr 1e-5 trains loss down but injects nothing —
  the silent-failure story. Reconfirmed indirectly here: loss curves alone never predicted
  any of the behavior differences above.)

## Honest read of the numbers

- **Fact injection is real and measured**: exact recall of trained facts went 1/20 → 11/20
  under held-out phrasings, and overall memorization accuracy 3/50 → 17/50 (+14 items).
- **The control behaved exactly as a memorization-only pack predicts**: no improvement on
  never-trained source units (9/50 → 7/50, within noise of a 50-item set; MC flat at 7/30).
  The adapter learned the facts it was trained on — not "the Amber framework."
- **Format compliance improved**: invalid MC responses dropped 10→2 and 6→0.

## Caveats (publish these verbatim alongside any headline)

1. 135M-parameter 4-bit model: floor-level capability; MC even after training (6/30) is at
   or below the 25% guessing chance — only the exact-recall probes show clear signal. The
   headline is the recall delta, not MC.
2. 50-item eval sets: no CI intervals at this n; counts are reported, percentages are
   decoration. SPEC requires 100–200 MC + 30–50 hand-reviewed questions for any public
   headline number — **this run's questions are synthetic and NOT hand-reviewed yet.**
3. Deterministic template generation (mode B): tests memorization/lookup recall only — no
   conceptual synthesis, no troubleshooting judgment (SPEC's stated quality ceiling).
4. The memorization set shares facts with training by design (that is what it measures);
   only phrasings are held out. The heldout_sources set is the guard against overclaiming.
5. Base-vs-adapter heldout differences (recall 2/20 → 0/20) are single-item-scale noise.
6. amberframework/docs has no LICENSE file in the repo (spec assumed MIT — verify the
   license claim before publishing the dataset; framework itself is MIT).
7. `run_eval.py` MC parsing accepts the first standalone A–D letter anywhere in the
   completion — generous to both models equally, but stated for reproducibility.

## Reproduce

```
cd live_run
../recon/mlx_smoke/.venv/bin/python generate_pack.py          # exits 5 on contamination
../recon/mlx_smoke/.venv/bin/python run_eval.py base
../recon/mlx_smoke/.venv/bin/python -m mlx_lm lora --model mlx-community/SmolLM-135M-Instruct-4bit \
  --train --data data --adapter-path adapters/amber-demo --iters 2000 --batch-size 2 \
  --num-layers 8 --learning-rate 1e-4
../recon/mlx_smoke/.venv/bin/python run_eval.py adapter adapters/amber-demo
```

Artifact hashes (sha256):
- `data/train.jsonl` `5cfd5e7d223c6e32407e1d698844ae49177554d84153cab7b4482122c211bd9e`
- `pack/eval/memorization.jsonl` `29e08a2987f0be727117546ceb3783a028166ff72b662d3a9916bdbd1fde8804`
- `pack/eval/heldout_sources.jsonl` `0a4e372e09eb53e1c9eae7f2af94ef9c877836dc6bb698c4fe4a0f732df5dfa3`
- `adapters/amber-demo/adapters.safetensors` `8f88465b98309f4001d85b53eae959e4f22dae3155fc1e43a60f5b90deba6c76`

## HF adapter gate (SPEC §10.2)

The adapter improves the disclosed memorization eval (3/50 → 17/50) and the control set shows
the improvement is honest (no held-out-source gain). Gate **conditionally passed** for the
fact-injection framing — but publish only with the memorization-vs-control distinction stated
plainly, and only after the hand-review requirement (caveat 2) is satisfied or the claim is
framed as "run the harness yourself."
