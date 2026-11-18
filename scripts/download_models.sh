#!/usr/bin/env bash
# Downloads the local PII detection models into ./models (gitignored).
# Pinned to exact revisions from the official publishers only. Beware look-alike
# repos (e.g. a malicious "Open-OSS/privacy-filter" typosquat was reported in 2026).
set -euo pipefail
cd "$(dirname "$0")/.."
HF="uvx --from huggingface_hub hf"

# GLiNER2-PII (Fastino, Apache-2.0): ~0.3B params, 42 PII types, multilingual. ~1.25 GB
$HF download fastino/gliner2-privacy-filter-PII-multi \
  --revision 1cb4166094dc58fa8d836429f060d6c95f62b495 \
  --exclude "*.png" \
  --local-dir models/gliner2-pii

# OpenAI Privacy Filter (Apache-2.0): 1.5B total / ~50M active (MoE) token classifier. ~3.7 GB
# Main safetensors weights + 4-bit ONNX for in-app inference (the full repo is 17 GB of ONNX variants).
$HF download openai/privacy-filter \
  --revision 7ffa9a043d54d1be65afb281eddf0ffbe629385b \
  --include "README.md" "config.json" "model.safetensors" "model.sig" "tokenizer.json" "tokenizer_config.json" \
            "viterbi_calibration.json" "onnx/model_q4.onnx" "onnx/model_q4.onnx_data" \
  --local-dir models/openai-privacy-filter

du -sh models/*
