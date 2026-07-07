#!/usr/bin/env python3
"""Minimal standalone knowledge-pack generator (deterministic no-model mode).

Consistent with SPEC.md §5 mode B: paragraph/heading chunker + template synthesis
(cloze from sentences containing code terms). Split-BEFORE-generate by source-unit
hash (SPEC §3), fail-closed contamination guard (exit 5 on violation).

This is the live-experiment scratch generator; the Crystal `packsmith` toolchain
being built in parallel supersedes it. Outputs:
  data/train.jsonl, data/valid.jsonl        mlx_lm chat format {"messages":[...]}
  pack/generated/train.jsonl                spec-format records w/ source_unit_ids
  pack/eval/memorization.jsonl              held-out PHRASINGS of trained facts
  pack/eval/heldout_sources.jsonl           facts from eval-split units (never trained)
  pack/eval/stats.json                      counts + split stats
"""
import hashlib, json, os, random, re, sys
from pathlib import Path

# amberframework/docs clone @ 3648105 (see RESULTS.md); override with KP_DOCS_ROOT
DOCS_ROOT = Path(os.environ.get("KP_DOCS_ROOT",
                                "/Users/crimsonknight/open_source_coding_projects/amber_docs"))
# output root defaults to this script's directory; override with KP_OUT
OUT = Path(os.environ.get("KP_OUT", Path(__file__).resolve().parent))
SALT = "kp-amber-v1"
TRAIN_PCT = 80          # unit-hash split: <80 train, else eval
SEED = 20260707

EXCLUDE = {"code-of-conduct.md", "contributing.md", "SUMMARY.md"}

def unit_hash_bucket(unit_id: str) -> int:
    return int(hashlib.sha256((unit_id + SALT).encode()).hexdigest()[:8], 16) % 100

def norm(s: str) -> str:
    return re.sub(r"\s+", " ", s).strip().lower()

def load_units():
    """Split every markdown file into heading-delimited units."""
    units = []  # (unit_id, title, text)
    for path in sorted(DOCS_ROOT.rglob("*.md")):
        if path.name in EXCLUDE:
            continue
        rel = path.relative_to(DOCS_ROOT).as_posix()
        raw = path.read_text(encoding="utf-8", errors="replace")
        raw = re.sub(r"\A---\n.*?\n---\n", "", raw, flags=re.S)  # frontmatter
        # split on level-1/2/3 headings
        parts = re.split(r"(?m)^(#{1,3} .+)$", raw)
        cur_title, buf = rel, []
        pending = [(cur_title, parts[0])] if parts and parts[0].strip() else []
        i = 1
        while i < len(parts):
            title = parts[i].lstrip("#").strip()
            body = parts[i + 1] if i + 1 < len(parts) else ""
            pending.append((title, body))
            i += 2
        for idx, (title, body) in enumerate(pending):
            body = body.strip()
            if len(body) < 120:
                continue
            slug = re.sub(r"[^a-z0-9]+", "-", title.lower()).strip("-")[:60]
            unit_id = f"{rel}#{idx}-{slug}"
            units.append((unit_id, title, body))
    return units

CODE_BLOCK = re.compile(r"```.*?```", re.S)
INLINE_TERM = re.compile(r"`([A-Za-z0-9_.:/#@?!\[\]{}<>=~%\-]{2,40})`")

def extract_facts(unit_id, title, body):
    """Facts = (sentence containing exactly-blankable inline-code term, term)."""
    prose = CODE_BLOCK.sub(" ", body)
    prose = re.sub(r"\{%.*?%\}", " ", prose)  # gitbook template tags
    prose = re.sub(r"\s+", " ", prose)
    facts = []
    for sent in re.split(r"(?<=[.!?])\s+", prose):
        sent = sent.strip()
        if not (50 <= len(sent) <= 240):
            continue
        terms = INLINE_TERM.findall(sent)
        if not terms:
            continue
        term = terms[0]
        if term.isdigit() or len(term) < 3:
            continue
        blanked = sent.replace(f"`{term}`", "____", 1)
        if "____" not in blanked or f"`{term}`" in blanked:
            continue  # term appears twice; ambiguous cloze
        facts.append({"unit_id": unit_id, "title": title, "sentence": sent,
                      "term": term, "blanked": blanked})
    return facts

# --- phrasing templates -------------------------------------------------------
def train_pairs(fact, all_terms, rng):
    """Two cloze pairs + one MC-format pair (teaches the answer-with-letter task).

    Training phrasings are distinct from eval phrasings; MC options are shuffled
    with an independent RNG so eval option orderings are never replicated.
    """
    t, b, term = fact["title"], fact["blanked"], fact["term"]
    distractors = rng.sample([x for x in all_terms if x != term], 3)
    options = distractors + [term]
    rng.shuffle(options)
    letter = "ABCD"[options.index(term)]
    opts = "\n".join(f"{'ABCD'[i]}) {o}" for i, o in enumerate(options))
    return [
        {"messages": [
            {"role": "user", "content": f"Fill in the blank from the Amber framework docs ({t}): {b}"},
            {"role": "assistant", "content": term}]},
        {"messages": [
            {"role": "user", "content": f"In the Amber docs section '{t}', complete this statement: {b}"},
            {"role": "assistant", "content": f"The missing term is {term}."}]},
        {"messages": [
            {"role": "user", "content": (f"Choose the correct option to complete this Amber docs "
                                          f"statement ({t}): {b}\nOptions:\n{opts}\n"
                                          f"Reply with the letter of the correct option.")},
            {"role": "assistant", "content": letter}]},
    ]

def eval_recall_q(fact):
    t, b = fact["title"], fact["blanked"]
    return (f"According to the Amber web framework documentation ({t}), "
            f"which term completes this statement: {b} Answer with just the term.")

def eval_mc_q(fact, options):
    t, b = fact["title"], fact["blanked"]
    letters = "ABCD"
    opts = "\n".join(f"{letters[i]}) {o}" for i, o in enumerate(options))
    return (f"Amber framework docs ({t}): {b}\nWhich term fills the blank?\n{opts}\n"
            f"Answer with a single letter (A, B, C, or D).")

def main():
    rng = random.Random(SEED)
    units = load_units()
    train_units, eval_units = [], []
    for u in units:
        (train_units if unit_hash_bucket(u[0]) < TRAIN_PCT else eval_units).append(u)

    train_facts, eval_facts = [], []
    seen = set()
    for pool, dst in ((train_units, train_facts), (eval_units, eval_facts)):
        for uid, title, body in pool:
            for f in extract_facts(uid, title, body):
                key = norm(f["blanked"])
                if key in seen:
                    continue
                seen.add(key)
                dst.append(f)

    rng.shuffle(train_facts)
    rng.shuffle(eval_facts)
    all_terms = sorted({f["term"] for f in train_facts + eval_facts})

    # --- training data (mlx chat format) + spec-format records ---
    train_rng = random.Random(SEED + 1)  # independent: keeps eval sets byte-stable
    mlx_rows, spec_rows = [], []
    for f in train_facts:
        for pair in train_pairs(f, all_terms, train_rng):
            mlx_rows.append(pair)
            spec_rows.append({"type": "cloze", "source_unit_ids": [f["unit_id"]],
                              "messages": pair["messages"]})
    rng.shuffle(mlx_rows)
    n_valid = max(8, len(mlx_rows) // 20)
    valid_rows, train_rows = mlx_rows[:n_valid], mlx_rows[n_valid:]

    # --- eval sets ---
    def build_eval(facts, n_mc, n_recall):
        items, used = [], 0
        for f in facts[: n_mc + n_recall]:
            if used < n_mc:
                distractors = rng.sample([t for t in all_terms if t != f["term"]], 3)
                options = distractors + [f["term"]]
                rng.shuffle(options)
                gold = "ABCD"[options.index(f["term"])]
                items.append({"kind": "mc", "question": eval_mc_q(f, options),
                              "gold": gold, "term": f["term"],
                              "source_unit_ids": [f["unit_id"]]})
            else:
                items.append({"kind": "recall", "question": eval_recall_q(f),
                              "gold": f["term"], "source_unit_ids": [f["unit_id"]]})
            used += 1
        return items

    memorization = build_eval(train_facts, n_mc=30, n_recall=20)
    heldout = build_eval(eval_facts, n_mc=30, n_recall=20)

    # --- contamination guard (fail-closed, SPEC exit code 5) ---
    train_blob = "\n".join(json.dumps(r) for r in train_rows + valid_rows)
    train_unit_ids = {f["unit_id"] for f in train_facts}
    for item in memorization + heldout:
        if item["question"] in train_blob:
            print(f"CONTAMINATION: eval question verbatim in training data: {item['question'][:80]}", file=sys.stderr)
            sys.exit(5)
    for item in heldout:
        for uid in item["source_unit_ids"]:
            if uid in train_unit_ids:
                print(f"CONTAMINATION: held-out eval cites train unit {uid}", file=sys.stderr)
                sys.exit(5)
        # normalized-sentence overlap check
        # (the blanked sentence of a held-out fact must not appear in training)
    heldout_sents = {norm(i["question"]) for i in heldout}
    for row in train_rows + valid_rows:
        if norm(row["messages"][0]["content"]) in heldout_sents:
            print("CONTAMINATION: normalized overlap train vs held-out", file=sys.stderr)
            sys.exit(5)

    # --- write outputs ---
    def wjsonl(path, rows):
        path.parent.mkdir(parents=True, exist_ok=True)
        with open(path, "w") as fh:
            for r in rows:
                fh.write(json.dumps(r, ensure_ascii=False) + "\n")

    wjsonl(OUT / "data/train.jsonl", train_rows)
    wjsonl(OUT / "data/valid.jsonl", valid_rows)
    wjsonl(OUT / "pack/generated/train.jsonl", spec_rows)
    wjsonl(OUT / "pack/eval/memorization.jsonl", memorization)
    wjsonl(OUT / "pack/eval/heldout_sources.jsonl", heldout)

    stats = {
        "docs_root": str(DOCS_ROOT), "salt": SALT, "seed": SEED,
        "units_total": len(units), "units_train": len(train_units),
        "units_eval": len(eval_units),
        "facts_train": len(train_facts), "facts_eval": len(eval_facts),
        "train_pairs": len(train_rows), "valid_pairs": len(valid_rows),
        "eval_memorization": len(memorization), "eval_heldout": len(heldout),
    }
    (OUT / "pack/eval/stats.json").write_text(json.dumps(stats, indent=2))
    print(json.dumps(stats, indent=2))

if __name__ == "__main__":
    main()
