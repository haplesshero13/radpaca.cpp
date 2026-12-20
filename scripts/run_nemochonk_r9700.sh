#!/usr/bin/env bash
set -euo pipefail

# Verified R9700 (gfx1201, 32 GiB) launcher for NemoChonk Nano 95B (Q8_0-MXFP4)
# + V3sr 1.80 GiB MTP draft. All defaults are overrideable via env vars or CLI flags.

BIN="${LLAMA_SERVER_BIN:-llama-server}"
MODELS_DIR="${MODELS_DIR:-./models/nemochonk-nano-95b}"
MODEL="${MODEL:-}"
DRAFT="${DRAFT:-}"
MMPROJ="${MMPROJ:-}"
CHAT_TEMPLATE="${CHAT_TEMPLATE:-}"

DEVICE="${DEVICE:-ROCm0}"
HOST="${HOST:-127.0.0.1}"
PORT="${PORT:-8099}"
CTX_SIZE="${CTX_SIZE:-262144}"
BATCH_SIZE="${BATCH_SIZE:-2048}"
UBATCH_SIZE="${UBATCH_SIZE:-1024}"
MOE_CACHE_MIB="${MOE_CACHE_MIB:-20200}"
SPEC_DRAFT_N_MAX="${SPEC_DRAFT_N_MAX:-2}"
KV_TYPE="${KV_TYPE:-q8_0}"
REASONING_EFFORT="${REASONING_EFFORT:-low}"
TEMP="${TEMP:-1.0}"
TOP_P="${TOP_P:-1.0}"
MIN_P="${MIN_P:-0.005}"
DRY_RUN=0
USE_MMPROJ=1
EXTRA_ARGS=()

usage() {
  cat <<'EOF'
Usage: run_nemochonk_r9700.sh [options] [-- extra llama-server args]

Launch NemoChonk Nano 95B (Q8_0-MXFP4) + V3sr MTP draft on AMD Radeon AI PRO R9700
with verified R9700 radpaca.cpp defaults.

Options:
  --bin PATH            Path to llama-server binary (env: LLAMA_SERVER_BIN)
  --models-dir DIR      Base directory for default model/draft paths (default: ./models/nemochonk-nano-95b; env: MODELS_DIR)
  --model PATH          Base model GGUF path (env: MODEL)
  --draft PATH          MTP draft GGUF path (env: DRAFT)
  --mmproj PATH         Vision projector GGUF path (env: MMPROJ)
  --no-mmproj           Disable mmproj argument
  --chat-template PATH  Chat template jinja file (env: CHAT_TEMPLATE)
  --device DEV          Compute device (default: ROCm0; env: DEVICE)
  --host HOST           Bind host (default: 127.0.0.1; env: HOST)
  --port PORT           Bind port (default: 8099; env: PORT)
  --ctx SIZE            Context size (default: 262144; env: CTX_SIZE)
  --batch SIZE          Batch size -b (default: 2048; env: BATCH_SIZE)
  --ubatch SIZE         Microbatch size -ub (default: 1024; env: UBATCH_SIZE)
  --moe-cache-mib MIB   MoE cache budget in MiB (default: 20200; env: MOE_CACHE_MIB)
  --draft-n-max N       MTP draft depth (default: 2; env: SPEC_DRAFT_N_MAX)
  --dry-run             Print env vars and command without exec
  -h, --help            Show this help message
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --bin) BIN="$2"; shift 2 ;;
    --models-dir) MODELS_DIR="$2"; shift 2 ;;
    --model) MODEL="$2"; shift 2 ;;
    --draft) DRAFT="$2"; shift 2 ;;
    --mmproj) MMPROJ="$2"; shift 2 ;;
    --no-mmproj) USE_MMPROJ=0; shift ;;
    --chat-template) CHAT_TEMPLATE="$2"; shift 2 ;;
    --device) DEVICE="$2"; shift 2 ;;
    --host) HOST="$2"; shift 2 ;;
    --port) PORT="$2"; shift 2 ;;
    --ctx) CTX_SIZE="$2"; shift 2 ;;
    --batch) BATCH_SIZE="$2"; shift 2 ;;
    --ubatch) UBATCH_SIZE="$2"; shift 2 ;;
    --moe-cache-mib) MOE_CACHE_MIB="$2"; shift 2 ;;
    --draft-n-max) SPEC_DRAFT_N_MAX="$2"; shift 2 ;;
    --dry-run) DRY_RUN=1; shift ;;
    -h|--help) usage; exit 0 ;;
    --) shift; EXTRA_ARGS+=("$@"); break ;;
    *) EXTRA_ARGS+=("$1"); shift ;;
  esac
done

MODEL="${MODEL:-${MODELS_DIR}/NemoChonk-Nano-95B-A7B-Preview-Q8_0-MXFP4.gguf}"
DRAFT="${DRAFT:-${MODELS_DIR}/mtp-NemoChonk-Nano-Q3Kout-Q2Kexp.gguf}"

# Verified R9700 environment defaults (overrideable via caller env)
export LLAMA_UPSTREAM_MOE_CACHE="${LLAMA_UPSTREAM_MOE_CACHE:-1}"
export LLAMA_UPCAST_BF16_1D="${LLAMA_UPCAST_BF16_1D:-1}"
export LLAMA_NEMOCHONK_GDP3="${LLAMA_NEMOCHONK_GDP3:-compact}"
export LLAMA_DRAFT_GPU_ARGMAX="${LLAMA_DRAFT_GPU_ARGMAX:-1}"
export LLAMA_TARGET_GREEDY_ARGMAX="${LLAMA_TARGET_GREEDY_ARGMAX:-1}"
export LLAMA_MOE_CACHE_SPLIT_JOIN="${LLAMA_MOE_CACHE_SPLIT_JOIN:-0}"
export ROCBLAS_USE_HIPBLASLT="${ROCBLAS_USE_HIPBLASLT:-0}"

CMD=(
  "$BIN"
  -m "$MODEL"
  -md "$DRAFT"
)
if [[ "$USE_MMPROJ" -eq 1 && -n "$MMPROJ" ]]; then
  CMD+=(--mmproj "$MMPROJ" --no-mmproj-offload)
fi
if [[ -n "$CHAT_TEMPLATE" ]]; then
  CMD+=(--chat-template-file "$CHAT_TEMPLATE")
fi

CMD+=(
  -dev "$DEVICE"
  -ngl 99
  --n-gpu-layers-draft 99
  --spec-type draft-mtp
  --spec-draft-n-max "$SPEC_DRAFT_N_MAX"
  --upstream-moe-cache
  --load-mode none
  --cpu-moe
  --moe-cache-mib "$MOE_CACHE_MIB"
  -c "$CTX_SIZE"
  -ctk "$KV_TYPE"
  -ctv "$KV_TYPE"
  -fa on
  -np 1
  --no-kv-unified
  -b "$BATCH_SIZE"
  -ub "$UBATCH_SIZE"
  --reasoning-effort "$REASONING_EFFORT"
  --temp "$TEMP"
  --top-p "$TOP_P"
  --min-p "$MIN_P"
  --jinja
  --host "$HOST"
  --port "$PORT"
)

if [[ ${#EXTRA_ARGS[@]} -gt 0 ]]; then
  CMD+=("${EXTRA_ARGS[@]}")
fi

if [[ "$DRY_RUN" -eq 1 ]]; then
  echo "env \\"
  echo "  LLAMA_UPSTREAM_MOE_CACHE=${LLAMA_UPSTREAM_MOE_CACHE} \\"
  echo "  LLAMA_UPCAST_BF16_1D=${LLAMA_UPCAST_BF16_1D} \\"
  echo "  LLAMA_NEMOCHONK_GDP3=${LLAMA_NEMOCHONK_GDP3} \\"
  echo "  LLAMA_DRAFT_GPU_ARGMAX=${LLAMA_DRAFT_GPU_ARGMAX} \\"
  echo "  LLAMA_TARGET_GREEDY_ARGMAX=${LLAMA_TARGET_GREEDY_ARGMAX} \\"
  echo "  LLAMA_MOE_CACHE_SPLIT_JOIN=${LLAMA_MOE_CACHE_SPLIT_JOIN} \\"
  echo "  ROCBLAS_USE_HIPBLASLT=${ROCBLAS_USE_HIPBLASLT} \\"
  printf '  '
  printf '%q ' "${CMD[@]}"
  printf '\n'
  exit 0
fi

exec "${CMD[@]}"
