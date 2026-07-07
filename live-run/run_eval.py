#!/usr/bin/env python3
"""Before/after eval harness for the live knowledge-pack experiment.

Scoring per SPEC.md §6, strict-parse variant (no structured decoding on a 135M model):
  - MC: parse the first standalone A-D letter from the completion; anything else
    scores WRONG and is counted in the invalid rate (reported separately).
  - Recall: temp-0 generation; correct iff the normalized gold term is a substring
    of the normalized completion (the recon-verified exact-fact probe pattern).

Usage: run_eval.py <label> [adapter_path]
Writes reports/<label>.eval.json with per-item records (published, not just aggregates).
"""
import json, os, re, sys, time
from pathlib import Path

from mlx_lm import load, generate
from mlx_lm.sample_utils import make_sampler

MODEL = "mlx-community/SmolLM-135M-Instruct-4bit"
# eval-set/report root defaults to this script's directory; override with KP_OUT
OUT = Path(os.environ.get("KP_OUT", Path(__file__).resolve().parent))
EVAL_SETS = {
    "memorization": OUT / "pack/eval/memorization.jsonl",
    "heldout_sources": OUT / "pack/eval/heldout_sources.jsonl",
}

def norm(s: str) -> str:
    return re.sub(r"\s+", " ", s).strip().lower()

MC_LETTER = re.compile(r"\b([A-D])\b")

def score_mc(completion: str, gold: str):
    m = MC_LETTER.search(completion)
    if not m:
        return False, True  # wrong, invalid
    return m.group(1) == gold, False

def score_recall(completion: str, gold: str):
    return norm(gold) in norm(completion), False

def main():
    label = sys.argv[1]
    adapter = sys.argv[2] if len(sys.argv) > 2 else None
    model, tokenizer = load(MODEL, adapter_path=adapter)
    sampler = make_sampler(temp=0.0)

    report = {"model": MODEL, "adapter": adapter, "label": label,
              "temperature": 0.0, "max_tokens": 48, "sets": {}, "items": []}
    t0 = time.time()
    for set_name, path in EVAL_SETS.items():
        items = [json.loads(l) for l in open(path)]
        counts = {"total": 0, "correct": 0, "invalid": 0,
                  "mc_total": 0, "mc_correct": 0, "recall_total": 0, "recall_correct": 0}
        for it in items:
            prompt = tokenizer.apply_chat_template(
                [{"role": "user", "content": it["question"]}],
                tokenize=False, add_generation_prompt=True)
            completion = generate(model, tokenizer, prompt=prompt,
                                  max_tokens=48, sampler=sampler)
            if it["kind"] == "mc":
                ok, invalid = score_mc(completion, it["gold"])
                counts["mc_total"] += 1
                counts["mc_correct"] += int(ok)
            else:
                ok, invalid = score_recall(completion, it["gold"])
                counts["recall_total"] += 1
                counts["recall_correct"] += int(ok)
            counts["total"] += 1
            counts["correct"] += int(ok)
            counts["invalid"] += int(invalid)
            report["items"].append({"set": set_name, "kind": it["kind"],
                                    "question": it["question"], "gold": it["gold"],
                                    "completion": completion, "correct": ok,
                                    "invalid": invalid})
        counts["accuracy"] = round(counts["correct"] / counts["total"], 4)
        report["sets"][set_name] = counts
        print(f"[{label}] {set_name}: {counts['correct']}/{counts['total']} "
              f"(mc {counts['mc_correct']}/{counts['mc_total']}, "
              f"recall {counts['recall_correct']}/{counts['recall_total']}, "
              f"invalid {counts['invalid']})", file=sys.stderr)
    report["wall_seconds"] = round(time.time() - t0, 1)
    out = OUT / f"reports/{label}.eval.json"
    out.write_text(json.dumps(report, indent=2, ensure_ascii=False))
    print(f"wrote {out} in {report['wall_seconds']}s", file=sys.stderr)

if __name__ == "__main__":
    main()
