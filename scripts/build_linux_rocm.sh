#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

SRC="./llama_src"
BUILD_DIR=""
REPO_URL="https://github.com/stew675/llama.cpp.git"
BASE_SHA="555cd5804a0364d0416b0d15779740e77474645e"
STEALS_ONLY=0
NO_FETCH=0
NO_PATCH=0
AMDGPU_TARGETS="auto"
ROCM_PATH=""
USE_VULKAN=1
PORTABLE=0
BUILD_TESTS=1
TARGETS="llama-server test-moe-cache-ops test-backend-ops test-target-greedy-argmax"
INSTALL_DIR=""
CMAKE_EXTRA_ARGS=()
JOBS="$(nproc 2>/dev/null || echo 8)"
DRY_RUN=0

usage() {
  cat <<'EOF'
Usage: build_linux_rocm.sh [options]

Fetch, patch, configure, and build stew675/llama.cpp (rdna-boosts) with the
radpaca.cpp overlay for AMD ROCm/HIP GPUs (modeled on V3sr/chonk.cpp).

Options:
  --src DIR              Source checkout directory (default: ./llama_src)
  --build-dir DIR        CMake build directory (default: <src>/build-rocm)
  --repo URL             Upstream git repository URL
  --base-sha SHA         Base commit SHA to checkout (default: 555cd580...)
  --steals-only          Apply only patches/steals/ (for rebased rdna-boosts)
  --no-fetch             Do not clone or fetch from --repo
  --no-patch             Skip applying radpaca.cpp patches
  --amdgpu-targets ARCH  GPU target arch(s) or 'auto' (default: auto, fallback gfx1201)
  --rocm-path DIR        ROCm root (auto-detects /opt/rocm/core-10.2 or /opt/rocm)
  --no-vulkan            Disable GGML_VULKAN
  --portable             Set -DGGML_NATIVE=OFF
  --no-tests             Set -DLLAMA_BUILD_TESTS=OFF
  --targets LIST         Space-separated build targets (default:
                         "llama-server test-moe-cache-ops test-backend-ops test-target-greedy-argmax")
  --install-dir DIR      Optional side-by-side install (copies lib*.so* + built binaries with cp -a)
  --cmake-arg ARG        Extra CMake argument (repeatable)
  -j, --jobs N           Parallel build jobs (default: nproc)
  --dry-run              Print planned commands without modifying anything
  -h, --help             Show this help message
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --src) SRC="$2"; shift 2 ;;
    --build-dir) BUILD_DIR="$2"; shift 2 ;;
    --repo) REPO_URL="$2"; shift 2 ;;
    --base-sha) BASE_SHA="$2"; shift 2 ;;
    --steals-only) STEALS_ONLY=1; shift ;;
    --no-fetch) NO_FETCH=1; shift ;;
    --no-patch) NO_PATCH=1; shift ;;
    --amdgpu-targets) AMDGPU_TARGETS="$2"; shift 2 ;;
    --rocm-path) ROCM_PATH="$2"; shift 2 ;;
    --no-vulkan) USE_VULKAN=0; shift ;;
    --portable) PORTABLE=1; shift ;;
    --no-tests) BUILD_TESTS=0; shift ;;
    --targets) TARGETS="$2"; shift 2 ;;
    --install-dir) INSTALL_DIR="$2"; shift 2 ;;
    --cmake-arg) CMAKE_EXTRA_ARGS+=("$2"); shift 2 ;;
    -j|--jobs) JOBS="$2"; shift 2 ;;
    --dry-run) DRY_RUN=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *)
      echo "error: unknown option: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

if [[ -z "$BUILD_DIR" ]]; then
  BUILD_DIR="${SRC}/build-rocm"
fi

# Auto-detect ROCm path
if [[ -z "$ROCM_PATH" ]]; then
  if [[ -d "/opt/rocm/core-10.2" ]]; then
    ROCM_PATH="/opt/rocm/core-10.2"
  elif [[ -d "/opt/rocm" ]]; then
    ROCM_PATH="/opt/rocm"
  else
    ROCM_PATH="/opt/rocm"
  fi
fi

HIP_COMPILER="${ROCM_PATH}/lib/llvm/bin/clang"

# Auto-detect AMDGPU_TARGETS via rocminfo, fallback gfx1201
if [[ "$AMDGPU_TARGETS" == "auto" ]]; then
  if command -v rocminfo >/dev/null 2>&1; then
    DETECTED="$(rocminfo 2>/dev/null | awk '/^\s*Name:\s*gfx[0-9]+/{print $2}' | sort -u | paste -sd';' - || true)"
    if [[ -n "$DETECTED" ]]; then
      AMDGPU_TARGETS="$DETECTED"
    else
      AMDGPU_TARGETS="gfx1201"
    fi
  else
    AMDGPU_TARGETS="gfx1201"
  fi
fi

GGML_VULKAN_VAL="ON"
[[ "$USE_VULKAN" -eq 0 ]] && GGML_VULKAN_VAL="OFF"

GGML_NATIVE_VAL="ON"
[[ "$PORTABLE" -eq 1 ]] && GGML_NATIVE_VAL="OFF"

BUILD_TESTS_VAL="ON"
[[ "$BUILD_TESTS" -eq 0 ]] && BUILD_TESTS_VAL="OFF"

PATCH_ARGS=("--src" "$SRC" "--verify-sha256")
if [[ "$STEALS_ONLY" -eq 1 ]]; then
  PATCH_ARGS+=("--steals-only")
else
  PATCH_ARGS+=("--all")
fi

# Split targets into an array
read -r -a TARGET_ARR <<< "$TARGETS"

# Filter test targets automatically when --no-tests is specified
if [[ "$BUILD_TESTS" -eq 0 ]]; then
  FILTERED_TARGETS=()
  for t in "${TARGET_ARR[@]}"; do
    if [[ "$t" == test-* ]]; then
      continue
    fi
    FILTERED_TARGETS+=("$t")
  done
  TARGET_ARR=("${FILTERED_TARGETS[@]}")
fi

CMAKE_CFG=(
  cmake -S "$SRC" -B "$BUILD_DIR" -G Ninja
  -DCMAKE_BUILD_TYPE=Release
  -DGGML_HIP=ON
  "-DGGML_VULKAN=${GGML_VULKAN_VAL}"
  "-DGGML_NATIVE=${GGML_NATIVE_VAL}"
  "-DAMDGPU_TARGETS=${AMDGPU_TARGETS}"
  "-DCMAKE_HIP_COMPILER=${HIP_COMPILER}"
  "-DLLAMA_BUILD_TESTS=${BUILD_TESTS_VAL}"
)
if [[ ${#CMAKE_EXTRA_ARGS[@]} -gt 0 ]]; then
  CMAKE_CFG+=("${CMAKE_EXTRA_ARGS[@]}")
fi

CMAKE_BUILD=(cmake --build "$BUILD_DIR" --config Release -j "$JOBS")
if [[ ${#TARGET_ARR[@]} -gt 0 ]]; then
  CMAKE_BUILD+=(--target "${TARGET_ARR[@]}")
fi

run_cmd() {
  if [[ "$DRY_RUN" -eq 1 ]]; then
    printf '+ '
    printf '%q ' "$@"
    printf '\n'
  else
    "$@"
  fi
}

echo "[radpaca.cpp] SRC=${SRC}"
echo "[radpaca.cpp] BUILD_DIR=${BUILD_DIR}"
echo "[radpaca.cpp] ROCM_PATH=${ROCM_PATH}"
echo "[radpaca.cpp] AMDGPU_TARGETS=${AMDGPU_TARGETS}"
echo "[radpaca.cpp] PATCH_MODE=$([[ "$STEALS_ONLY" -eq 1 ]] && echo steals-only || echo all)"
echo "[radpaca.cpp] TARGETS=${TARGET_ARR[*]:-<all>}"

if [[ "$NO_FETCH" -eq 0 ]]; then
  if [[ ! -d "$SRC/.git" ]]; then
    run_cmd git clone --branch rdna-boosts "$REPO_URL" "$SRC"
  else
    run_cmd git -C "$SRC" fetch origin rdna-boosts
  fi
  run_cmd git -C "$SRC" checkout --detach "$BASE_SHA"
fi

if [[ "$NO_PATCH" -eq 0 ]]; then
  run_cmd "${SCRIPT_DIR}/apply_patches.sh" "${PATCH_ARGS[@]}"
fi

if [[ "$DRY_RUN" -eq 0 ]]; then
  command -v cmake >/dev/null 2>&1 || { echo "error: cmake not found in PATH" >&2; exit 1; }
  command -v ninja >/dev/null 2>&1 || { echo "error: ninja not found in PATH" >&2; exit 1; }
  [[ -x "$HIP_COMPILER" ]] || { echo "error: HIP compiler not executable: $HIP_COMPILER" >&2; exit 1; }
fi

run_cmd "${CMAKE_CFG[@]}"
run_cmd "${CMAKE_BUILD[@]}"

if [[ -n "$INSTALL_DIR" ]]; then
  run_cmd mkdir -p "$INSTALL_DIR/bin" "$INSTALL_DIR/lib"
  if [[ "$DRY_RUN" -eq 1 ]]; then
    echo "+ cp -a ${BUILD_DIR}/bin/lib*.so* ${INSTALL_DIR}/lib/ (and any built target libs)"
    for t in "${TARGET_ARR[@]}"; do
      echo "+ cp -a ${BUILD_DIR}/bin/${t} ${INSTALL_DIR}/bin/"
    done
  else
    shopt -s nullglob
    LIBS=("${BUILD_DIR}"/bin/lib*.so* "${BUILD_DIR}"/src/lib*.so* "${BUILD_DIR}"/ggml/src/lib*.so*)
    for l in "${LIBS[@]}"; do
      cp -a "$l" "${INSTALL_DIR}/lib/"
    done
    shopt -u nullglob
    for t in "${TARGET_ARR[@]}"; do
      if [[ -e "${BUILD_DIR}/bin/${t}" ]]; then
        cp -a "${BUILD_DIR}/bin/${t}" "${INSTALL_DIR}/bin/"
      fi
    done
    echo "[radpaca.cpp] Installed side-by-side artifacts into ${INSTALL_DIR}"
  fi
fi

echo "[radpaca.cpp] Build plan complete."
