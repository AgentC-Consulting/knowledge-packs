#!/usr/bin/env bash
# Train an MLX LoRA adapter on a knowledge pack's generated data.
#
# Called by `packsmith train`, or directly:
#   scripts/train_mlx.sh <model-id> <data-dir> <adapter-dir> [iters] [lr] [batch-size] [num-layers]
#
# The defaults are the MEASURED starting point on an M1 Max 32 GB with
# mlx-community/SmolLM-135M-Instruct-4bit: 300 iters, lr 1e-4, batch 2,
# 8 layers -> 11.3 s wall, ~0.22 GB peak on that machine. They are a measured
# starting point, not universal truths — always run before/after eval.
#
# WARNING (the whole reason this toolchain exists): mlx_lm's default
# lr 1e-5 trains loss down convincingly while injecting NO facts. If you
# change --learning-rate, prove it with `packsmith eval` + `packsmith diff`.
set -euo pipefail

MODEL="${1:?usage: train_mlx.sh <model-id> <data-dir> <adapter-dir> [iters] [lr] [batch] [layers]}"
DATA_DIR="${2:?missing data dir (generated/formats/mlx)}"
ADAPTER_DIR="${3:?missing adapter output dir}"
ITERS="${4:-300}"
LR="${5:-1e-4}"
BATCH="${6:-2}"
LAYERS="${7:-8}"

VENV_DIR="${KP_VENV_DIR:-.venv-mlx}"

if ! command -v uv >/dev/null 2>&1; then
  echo "error: uv not found. Install it first: https://docs.astral.sh/uv/ (brew install uv)" >&2
  exit 3
fi

if [ ! -d "$VENV_DIR" ]; then
  echo "creating venv at $VENV_DIR (mlx-lm + transformers<5; transformers 5.x breaks mlx-lm imports)" >&2
  uv venv "$VENV_DIR"
  # shellcheck disable=SC1091
  source "$VENV_DIR/bin/activate"
  uv pip install mlx-lm 'transformers<5'
else
  # shellcheck disable=SC1091
  source "$VENV_DIR/bin/activate"
fi

echo "training: $MODEL  data=$DATA_DIR  out=$ADAPTER_DIR  iters=$ITERS lr=$LR batch=$BATCH layers=$LAYERS" >&2

python -m mlx_lm lora \
  --model "$MODEL" \
  --train \
  --data "$DATA_DIR" \
  --adapter-path "$ADAPTER_DIR" \
  --iters "$ITERS" \
  --batch-size "$BATCH" \
  --num-layers "$LAYERS" \
  --learning-rate "$LR"

echo "adapter written to $ADAPTER_DIR" >&2
echo "now prove it: packsmith eval <pack> --model $MODEL --adapter $ADAPTER_DIR --out reports/adapter.eval.json" >&2
