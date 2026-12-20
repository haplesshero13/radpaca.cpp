#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

SRC=""
MODE="all"
METHOD="apply"
CHECK_ONLY=0
VERIFY_SHA256=0

usage() {
  cat <<'EOF'
Usage: apply_patches.sh --src DIR [options]

Apply radpaca.cpp patch series onto a stew675/llama.cpp (rdna-boosts) checkout.

Options:
  --src DIR         Path to target llama.cpp git checkout (required)
  --all             Apply patches/bringup/ then patches/steals/ (default)
  --steals-only     Apply only patches/steals/ (for rebased rdna-boosts)
  --method M        Patch method: apply (default) or am (git am --3way)
  --check           Dry-run using git apply --check (does not modify --src)
  --verify-sha256   Validate patches/SHA256SUMS before touching --src
  -h, --help        Show this help message
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --src)
      [[ $# -ge 2 ]] || { echo "error: --src requires a directory" >&2; exit 2; }
      SRC="$2"
      shift 2
      ;;
    --all)
      MODE="all"
      shift
      ;;
    --steals-only)
      MODE="steals-only"
      shift
      ;;
    --method)
      [[ $# -ge 2 ]] || { echo "error: --method requires 'apply' or 'am'" >&2; exit 2; }
      METHOD="$2"
      shift 2
      ;;
    --check)
      CHECK_ONLY=1
      shift
      ;;
    --verify-sha256)
      VERIFY_SHA256=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "error: unknown option: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

if [[ -z "$SRC" ]]; then
  echo "error: --src DIR is required" >&2
  usage >&2
  exit 2
fi

if [[ "$METHOD" != "apply" && "$METHOD" != "am" ]]; then
  echo "error: invalid --method '$METHOD' (expected 'apply' or 'am')" >&2
  exit 2
fi

if [[ ! -d "$SRC" ]]; then
  echo "error: source directory does not exist: $SRC" >&2
  exit 1
fi

if ! git -C "$SRC" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  echo "error: not a git repository: $SRC" >&2
  exit 1
fi

if [[ "$VERIFY_SHA256" -eq 1 ]]; then
  echo "[radpaca.cpp] Verifying patches/SHA256SUMS..."
  (cd "$REPO_ROOT" && sha256sum -c patches/SHA256SUMS)
fi

shopt -s nullglob
PATCHES=()
if [[ "$MODE" == "all" ]]; then
  BRINGUP=("$REPO_ROOT"/patches/bringup/*.patch)
  if [[ ${#BRINGUP[@]} -eq 0 ]]; then
    echo "error: no patches found in $REPO_ROOT/patches/bringup/" >&2
    exit 1
  fi
  PATCHES+=("${BRINGUP[@]}")
fi

STEALS=("$REPO_ROOT"/patches/steals/*.patch)
if [[ ${#STEALS[@]} -eq 0 ]]; then
  echo "error: no patches found in $REPO_ROOT/patches/steals/" >&2
  exit 1
fi
PATCHES+=("${STEALS[@]}")
shopt -u nullglob

echo "[radpaca.cpp] Mode: $MODE | Method: $METHOD | Patches: ${#PATCHES[@]} | Check: $CHECK_ONLY"

if [[ "$CHECK_ONLY" -eq 1 ]]; then
  if [[ ${#PATCHES[@]} -eq 1 ]]; then
    git -C "$SRC" apply --check "${PATCHES[0]}"
  else
    # git apply --check checks each patch against the unmodified tree rather than
    # cumulatively, so sequential series must be validated in an isolated temp clone.
    TMP_CHECK="$(mktemp -d "${TMPDIR:-/tmp}/radpaca-check.XXXXXX")"
    trap 'rm -rf "$TMP_CHECK"' EXIT
    git clone --quiet --shared --no-checkout "$SRC" "$TMP_CHECK"
    ORIG_CHECK_HEAD="$(git -C "$SRC" rev-parse HEAD)"
    git -C "$TMP_CHECK" checkout --quiet --detach "$ORIG_CHECK_HEAD"
    if [[ -n "$(git -C "$SRC" diff)" ]]; then
      git -C "$SRC" diff --binary | git -C "$TMP_CHECK" apply
    fi
    for p in "${PATCHES[@]}"; do
      git -C "$TMP_CHECK" apply "$p"
    done
    if [[ -n "$(git -C "$TMP_CHECK" diff -- ggml/src/ggml-cuda/moe-expert-cache.cu)" ]]; then
      echo "error: safety invariant violated: patches modify ggml/src/ggml-cuda/moe-expert-cache.cu" >&2
      exit 1
    fi
    rm -rf "$TMP_CHECK"
    trap - EXIT
  fi
  echo "[radpaca.cpp] Dry-run check PASSED (${#PATCHES[@]} patches apply cleanly)."
  exit 0
fi

ORIG_HEAD="$(git -C "$SRC" rev-parse HEAD)"

if [[ "$METHOD" == "apply" ]]; then
  for p in "${PATCHES[@]}"; do
    echo "[radpaca.cpp] apply: ${p#"$REPO_ROOT"/}"
    git -C "$SRC" apply "$p"
  done
else
  echo "[radpaca.cpp] git am --3way (${#PATCHES[@]} patches)"
  git -C "$SRC" am --3way "${PATCHES[@]}"
fi

# Safety invariant: rdna-boosts' Flash 422B MoE expert cache engine must remain untouched.
if [[ -n "$(git -C "$SRC" diff -- ggml/src/ggml-cuda/moe-expert-cache.cu)" ]]; then
  echo "error: safety invariant violated: working tree modifies ggml/src/ggml-cuda/moe-expert-cache.cu" >&2
  exit 1
fi
if [[ -n "$(git -C "$SRC" diff "$ORIG_HEAD" -- ggml/src/ggml-cuda/moe-expert-cache.cu)" ]]; then
  echo "error: safety invariant violated: patches modify ggml/src/ggml-cuda/moe-expert-cache.cu relative to $ORIG_HEAD" >&2
  exit 1
fi

echo "[radpaca.cpp] Applied ${#PATCHES[@]} patches cleanly. Verified 0-diff on ggml/src/ggml-cuda/moe-expert-cache.cu."
