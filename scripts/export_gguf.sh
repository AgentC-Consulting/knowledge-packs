#!/usr/bin/env bash
# Fuse an MLX LoRA adapter into its base model and convert to GGUF for
# llama.cpp runtimes.
#
#   scripts/export_gguf.sh <model-id> <adapter-dir> <fused-dir> <out.gguf> [llama-cpp-dir]
#
# Measured path notes (M1 Max, mlx-lm 0.31.x, llama.cpp 2026-01):
#   - the flag is `--dequantize`  (NOT `--de-quantize`)
#   - do NOT use `mlx_lm fuse --export-gguf`: it truncates on current models
#   - convert with llama.cpp's convert_hf_to_gguf.py --outtype f16
#     (SmolLM-135M: ~9 s, valid 258 MB GGUF on the reference machine)
#   - test inference with llama-simple-chat / llama-completion
#     (llama-cli is gated behind LLAMA_BUILD_SERVER=ON in current builds)
set -euo pipefail

MODEL="${1:?usage: export_gguf.sh <model-id> <adapter-dir> <fused-dir> <out.gguf> [llama-cpp-dir]}"
ADAPTER_DIR="${2:?missing adapter dir}"
FUSED_DIR="${3:?missing fused output dir}"
OUT_GGUF="${4:?missing output .gguf path}"
LLAMA_CPP_DIR="${5:-${LLAMA_CPP_DIR:-}}"

VENV_DIR="${KP_VENV_DIR:-.venv-mlx}"
if [ -d "$VENV_DIR" ]; then
  # shellcheck disable=SC1091
  source "$VENV_DIR/bin/activate"
fi

if [ -z "$LLAMA_CPP_DIR" ] || [ ! -f "$LLAMA_CPP_DIR/convert_hf_to_gguf.py" ]; then
  echo "error: pass a llama.cpp checkout (arg 5 or LLAMA_CPP_DIR) containing convert_hf_to_gguf.py" >&2
  exit 3
fi

echo "fusing $MODEL + $ADAPTER_DIR -> $FUSED_DIR (dequantized)" >&2
python -m mlx_lm fuse \
  --model "$MODEL" \
  --adapter-path "$ADAPTER_DIR" \
  --save-path "$FUSED_DIR" \
  --dequantize

echo "converting to GGUF: $OUT_GGUF" >&2
python "$LLAMA_CPP_DIR/convert_hf_to_gguf.py" "$FUSED_DIR" \
  --outfile "$OUT_GGUF" \
  --outtype f16

echo "wrote $OUT_GGUF" >&2
echo "smoke it: $LLAMA_CPP_DIR/build/bin/llama-simple-chat -m $OUT_GGUF" >&2
