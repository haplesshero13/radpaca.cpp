# radpaca.cpp

A standalone **patch-overlay repository** bringing verified **Mistral NemoChonk** + [`V3sr/chonk.cpp`](https://github.com/V3sr/chonk.cpp) performance ports and **Meta's Muse Glimmer 1.5** (`meta-models`) to [`stew675/llama.cpp`](https://github.com/stew675/llama.cpp) (`rdna-boosts`) on AMD RDNA 4 / ROCm (`gfx1201`).

Instead of maintaining a full forked `llama.cpp` tree, `radpaca.cpp` applies 14 atomic, checksum-verified patches directly on top of `rdna-boosts`—modeled directly on `V3sr/chonk.cpp`.

## What Is This For?

Making **Mistral NemoChonk** and **Meta's Muse Glimmer 1.5** run fast on AMD ROCm / RDNA 4 (`gfx1201`) on top of `stew675/llama.cpp` (`rdna-boosts`)—without maintaining a full fork.

Headline results verified on a single **Radeon AI PRO R9700 (32 GiB VRAM)**:

- **NemoChonk Nano 95B (`Q8_0-MXFP4`, tested at `262K` ctx, `1.80 GiB` MTP-2 draft):**
  - **Decode:** **`37.7–39.4 t/s`** (`39.36 t/s` greedy code, `37.66 t/s` sampled code, `37.83 t/s` 4K RAG synthesis) — **`~+33–39%`** over stock `rdna-boosts` with the `3.53 GiB` draft (`28.25 t/s`), and **`+5.5–8.7%`** over `rdna-boosts`'s cache engine even with the same slim draft.
  - **Prefill (4,118-tok RAG prompt):** **`857.3 t/s`** — **`+16.5%`** over `rdna-boosts`'s cache engine (`736.0 t/s`), and **`+85.8%`** over unstreamed upstream MoE cache (`461.3 t/s`) via selective MXFP4 prefill streaming + lookahead prestaging.
  - **Exact parity:** `3/3` byte-for-byte identical greedy outputs (`content` + `reasoning`), `93.6%` MoE cache hit rate, `1.44 GiB` free VRAM headroom.
- **NemoChonk Flash 422B (`IQ2_XXS`):** kept 100% untouched on `rdna-boosts`'s bounded `moe-expert-cache.cu` arena (`0`-diff invariant enforced; `17.48 t/s` verified on R9700).
- **Muse Glimmer 1.5 30B (`INT4-Q4_K` + DFlash2 + vision/video):** brings Meta's official GGUF onto `rdna-boosts` with DFlash2 speculative decoding and multimodal vision/video support (`#35153`), tested at `512K` context on `32 GiB` VRAM (all three models support up to `1M` context with more memory).

## How to Use This

### 1. Clone & Build (ROCm / HIP)

```bash
git clone https://github.com/haplesshero13/radpaca.cpp.git
cd radpaca.cpp

# Fetches stew675/llama.cpp at the pinned base SHA, verifies SHA-256 checksums,
# applies all 14 patches, and builds with Ninja + ROCm
./scripts/build_linux_rocm.sh --amdgpu-targets gfx1201
```

Useful build flags:
- `--rocm-path /opt/rocm` — auto-detects `/opt/rocm/core-10.2` or `/opt/rocm` if omitted.
- `--amdgpu-targets auto` — auto-detects via `rocminfo` (fallback `gfx1201`).
- `--install-dir ./dist` — copies `llama-server`, test binaries, and shared libraries into a side-by-side directory.
- `--steals-only` — applies only `patches/steals/` (for a rebased `rdna-boosts` checkout that already includes NemoChonk bringup).
- `--dry-run` — prints the exact fetch, patch, CMake, and build commands without modifying anything.

Patch-only workflow (no build):

```bash
./scripts/apply_patches.sh --src /path/to/llama.cpp --all --verify-sha256 --check
./scripts/apply_patches.sh --src /path/to/llama.cpp --all --verify-sha256
# Or apply as git commits via git am --3way:
./scripts/apply_patches.sh --src /path/to/llama.cpp --all --verify-sha256 --method am
```

### 2. Download Weights from Hugging Face

**NemoChonk Nano 95B (`Q8_0-MXFP4` + `1.80 GiB` MTP-2 draft)** — from [`V3sr/NemoChonk-Nano-95B-A7B-chonk-GGUF`](https://huggingface.co/V3sr/NemoChonk-Nano-95B-A7B-chonk-GGUF):

```bash
hf download V3sr/NemoChonk-Nano-95B-A7B-chonk-GGUF \
  NemoChonk-Nano-95B-A7B-Preview-Q8_0-MXFP4.gguf \
  mtp-NemoChonk-Nano-Q3Kout-Q2Kexp.gguf \
  --local-dir ./models/nemochonk-nano-95b
```

*(Optional vision projector: `mmproj-BF16.gguf` from [`unsloth/NemoChonk-Nano-95B-A7B-Preview-GGUF`](https://huggingface.co/unsloth/NemoChonk-Nano-95B-A7B-Preview-GGUF).)*

**Muse Glimmer 1.5 30B (straight from Meta)** — from [`meta-models/Muse-Glimmer-1.5-30B-GGUF`](https://huggingface.co/meta-models/Muse-Glimmer-1.5-30B-GGUF) *(enabled by `patches/bringup/0002-muse-glimmer-15-vision-video.patch`)*:

```bash
hf download meta-models/Muse-Glimmer-1.5-30B-GGUF \
  Muse-Glimmer-1.5-30B-INT4-Q4_K.gguf \
  dflash-Muse-Glimmer-1.5-30B-INT4-Q4_K.gguf \
  mmproj-Muse-Glimmer-1.5-30B-INT4.gguf \
  --local-dir ./models/muse-glimmer-1.5-30b
```

### 3. Run

**NemoChonk Nano 95B (verified R9700 defaults):**

```bash
LLAMA_SERVER_BIN=./llama_src/build-rocm/bin/llama-server \
  ./scripts/run_nemochonk_r9700.sh

# Preview exact env vars and command without launching:
./scripts/run_nemochonk_r9700.sh --dry-run
```

Override defaults with flags or env vars: `--models-dir DIR`, `--model PATH`, `--draft PATH`, `--mmproj PATH`, `--chat-template PATH`, `--moe-cache-mib N`, `--ctx N`, `--port N`.

**Muse Glimmer 1.5 30B (DFlash2 + vision/video):**

```bash
./llama_src/build-rocm/bin/llama-server \
  -m ./models/muse-glimmer-1.5-30b/Muse-Glimmer-1.5-30B-INT4-Q4_K.gguf \
  -md ./models/muse-glimmer-1.5-30b/dflash-Muse-Glimmer-1.5-30B-INT4-Q4_K.gguf \
  --mmproj ./models/muse-glimmer-1.5-30b/mmproj-Muse-Glimmer-1.5-30B-INT4.gguf \
  --spec-type draft-dflash2 --spec-draft-n-max 5 \
  -dev ROCm0 -ngl 99 --n-gpu-layers-draft 99 \
  -fa on -c 524288 -ctk f16 -ctv f16 --jinja
```

## Verified R9700 (`gfx1201`) Results

Hardware: AMD Radeon AI PRO R9700 (32,624 MiB VRAM), Ryzen 9 5900X, 121 GiB RAM, ROCm 10.2.0 (`AMD clang 24.0.0git`).  
Model: `NemoChonk-Nano-95B-A7B-Preview-Q8_0-MXFP4.gguf` + `mtp-NemoChonk-Nano-Q3Kout-Q2Kexp.gguf` (1.80 GiB draft), `-c 262144 -ctk q8_0 -ctv q8_0 -b 2048 -ub 1024 --spec-type draft-mtp --spec-draft-n-max 2`.  
Full machine-readable receipt: [`docs/receipts/r9700_nemochonk_nano_receipt.json`](docs/receipts/r9700_nemochonk_nano_receipt.json).

| Run | Cache (MiB) | `quicksort_t0` decode | `quicksort_t1` decode | `rag_synthesis_t0` prefill (4,118 tok) | `rag_synthesis_t0` decode | Hit rate |
|---|---:|---:|---:|---:|---:|---:|
| Core HIP + GPU argmax (`rdna-boosts` cache) | 19,600 | 37.32 t/s | 34.86 t/s | 736.04 t/s | 34.79 t/s | — |
| + Upstream MoE cache (`--upstream-moe-cache`, no prefill stream) | 20,200 | 39.24 t/s | — | 461.31 t/s | 37.73 t/s | — |
| **Full overlay (defaults ON)** | **20,200** | **38.96 t/s** | **36.53 t/s** | **857.28 t/s** | **37.54 t/s** | **93.55%** |
| Full overlay (`LOOKAHEAD=0` ablation) | 20,200 | — | — | 565.94 t/s | 37.21 t/s | 91.37% |
| **Full overlay (`SPLIT_JOIN=0` — recommended)** | **20,200** | **39.36 t/s** | **37.66 t/s** | **763.07 t/s** | **37.83 t/s** | **93.61%** |
| Full overlay (`FILL_CTAS=4` ablation) | 20,200 | 37.82 t/s | 36.20 t/s | 774.17 t/s | 35.89 t/s | 93.61% |
| Full overlay (`20800` MiB cache) | 20,800 | 39.16 t/s | 35.63 t/s | 799.34 t/s | 37.46 t/s | 93.92% |

- **Greedy parity (full overlay defaults):** 3/3 exact byte-for-byte match on both `content` and `reasoning` (`car_wash_t0`, `quicksort_t0`, `rag_synthesis_t0`).
- **`MOE_CACHE_STATS` (full overlay defaults):** `784,972` lookups, `734,308` hits (`93.55%`), `0` CPU misses, `0` prefill fallbacks, `43.24 MiB/tok` H2D, `25,080` prestaged pairs (`19,480` prestage hits).
- **Flash 422B default-path check:** booted cleanly without `--upstream-moe-cache` on `rdna-boosts`'s `moe-expert-cache.cu` (16,000 MiB arena, 31,437.9 / 32,624.0 MiB VRAM), `car_wash_t0` decoded at `17.48 t/s`.

## Patch Architecture

Patches are split into two ordered series in [`patches/`](patches/) and indexed by [`patches/MANIFEST.json`](patches/MANIFEST.json) and [`patches/SHA256SUMS`](patches/SHA256SUMS):

| Series | Count | Range | Purpose |
|---|---:|---|---|
| `patches/bringup/` | 4 | `555cd580..b1360037` | NemoChonk Nano/Flash (#35028), Muse Glimmer 1.5 vision/video (#35153), `LLAMA_UPCAST_BF16_1D` + combined MTP loading, draft-only MTP detection |
| `patches/steals/` | 10 | `b1360037..ef7a2a7f` | HIP/ROCm performance ports from `chonk.cpp` + wave32 upstream MoE cache opt-in |

- **`--all`** (default): applies `patches/bringup/` then `patches/steals/` onto base `555cd5804a0364d0416b0d15779740e77474645e`, producing a tree **byte-for-byte identical** to the verified build (`ef7a2a7f8cc560b99e4b9226590b6cc00c9acd66`).
- **`--steals-only`**: applies only `patches/steals/`, ready for when `stew675/llama.cpp` lands its rebased `rdna-boosts` branch containing NemoChonk bringup.

### What Was Ported vs. Explicitly Skipped

**Ported:**
- **Core HIP & Speculative Decoding:** `float2` staging for non-F16/E4M3 lightning-indexer keys; fused `GATED_DELTA_PRODUCT` + compact state + rollback (`HIP`); token-only GPU argmax for draft & greedy target; `nemochonk.draft_output_vocab_map` reduced draft head.
- **Wave32 Upstream MoE Cache:** `GGML_CUDA_INTERNAL_CACHE_OPS` on HIP wave32 + opt-in `--upstream-moe-cache`; `after_lookup` MoE prefetch overlap + `cache_fill` early ballot.
- **Prefill Streaming, Sync & Telemetry:** `get_value_from_env` negation-guard fix; selective MXFP4 prefill streaming + lookahead prestaging; per-bank split-join `cache_fill` sync; `max-in-graph=32`, JSON `MOE_CACHE_STATS`, NT fill, speculative verify bucketing, and `between_passes` broadening.

**Explicitly Skipped:**
- `LLAMA_CHONK_GRAPH_CACHE` — superseded by `rdna-boosts`'s keyed HIP graph cache.
- `LLAMA_MMVQ_MXFP4_REUSE` — NVIDIA GA10x-specific; not applicable to RDNA 4 / `gfx1201`.
- **`ggml/src/ggml-cuda/moe-expert-cache.cu` (0-diff invariant)** — left completely untouched so NemoChonk Flash 422B continues running on `rdna-boosts`'s default cache engine. `scripts/apply_patches.sh` asserts this invariant on every apply run.

## Runtime Environment Variables

| Variable | Default | Description |
|---|---|---|
| `LLAMA_UPSTREAM_MOE_CACHE` | `0` (set `1` or `--upstream-moe-cache`) | Opt into upstream `llama_moe_cache` and disable `rdna-boosts`'s `moe-expert-cache.cu` arena |
| `LLAMA_UPCAST_BF16_1D` | `0` | Upcast 1D BF16 tensors to F32 on model load |
| `LLAMA_NEMOCHONK_GDP3` | `0` (`padded`) | Set `compact` for fused `GATED_DELTA_PRODUCT` compact state & rollback on HIP |
| `LLAMA_DRAFT_GPU_ARGMAX` | `0` | Set `1` for token-only GPU argmax in greedy MTP drafting |
| `LLAMA_TARGET_GREEDY_ARGMAX` | `0` | Set `1` for token-only GPU argmax in greedy target verification |
| `LLAMA_CHONK_MOE_PREFETCH` | `1` | Overlap `after_lookup` MoE prefetch between cache fill and consumer (alias: `LLAMA_NEMOCHONK_MOE_PREFETCH`) |
| `LLAMA_MOE_CACHE_SPLIT_JOIN` | `1` | Per-bank split-join `cache_fill` sync (`0` wins slightly on R9700 decode in R9700 decode ablations) |
| `LLAMA_MOE_CACHE_FILL_CTAS` | auto | Override cache-fill CTA block count (alias: `LLAMA_CACHE_FILL_BLOCKS`) |
| `LLAMA_MOE_CACHE_MAX_IN_GRAPH` | `32` | Maximum cached layers dispatched inside a single graph |
| `LLAMA_MOE_CACHE_BORROW` | `1` | Set `0` to disable borrowing compute-buffer space for small-ubatch MoE cache banks |
| `LLAMA_MOE_CACHE_STATS` | `0` | Set `1` to emit JSON `MOE_CACHE_STATS` summary on shutdown |
| `LLAMA_MOE_PREFILL_STREAM` | `1` | Enable MXFP4 prefill streaming into leased compute-buffer slots |
| `LLAMA_MOE_PREFILL_STREAM_SELECTIVE` | `1` | Skip cold expert pairs during prefill streaming |
| `LLAMA_MOE_PREFILL_STREAM_LOOKAHEAD` | `1` | Enable lookahead prestaging during selective prefill streaming |
| `LLAMA_MOE_PREFILL_STREAM_MIN_TOKENS` | `128` | Minimum ubatch token count to trigger prefill streaming |
| `LLAMA_MOE_PREFILL_LOOKAHEAD_K` | auto | Override lookahead depth `K` for prefill prestaging |
| `LLAMA_MOE_PREFILL_TRACE` | `0` | Set `1` to log per-batch prefill streaming trace lines |
| `LLAMA_SPEC_VERIFY_BUCKETS` | unset | Comma-separated speculative verify batch-size buckets |

## Attribution

- **[`V3sr/chonk.cpp`](https://github.com/V3sr/chonk.cpp)** (ref `18c72893f4c44b520a93840b260b1ea29c7e1ce7`) — source design for fused `GATED_DELTA_PRODUCT`, compact state/rollback, token-only GPU argmax, reduced draft head, selective MXFP4 prefill streaming + lookahead prestaging, split-join cache-fill sync, and overlay repo structure.
- **[`stew675/llama.cpp`](https://github.com/stew675/llama.cpp)** (`rdna-boosts`, base `555cd5804a0364d0416b0d15779740e77474645e`) — RDNA-optimized `llama.cpp` base with keyed HIP graph caching and Flash 422B's `moe-expert-cache.cu`.
- **[`ggml-org/llama.cpp`](https://github.com/ggml-org/llama.cpp)** — upstream foundation, PR #35028 (NemoChonk Nano/Flash), and PR #35153 (Muse Glimmer 1.5 vision/video).

## Known Issues / Upgrade Checklist

- **NemoChonk Flash 422B multi-ubatch prefill (`> 512` new tokens):** Verified single-ubatch prompts (`<= 512` new tokens) are exact, while multi-ubatch prompts (`699` / `1,718` new tokens with `-b 2048 -ub 512`) currently drop token chunks across ubatch boundaries on Flash 422B (NemoChonk Nano 95B passed `4,118`-token multi-ubatch greedy parity `3/3`). Recheck after isolating `LLAMA_NEMOCHONK_GDP3=compact` vs. `b > ub` and on future `rdna-boosts` rebases.
- **Flash 422B `mmproj` dtype:** Use `ggml-org`'s `Q8_0` `mmproj` (`v.token_embd.img_break = F32`); `BF16` projectors with `BF16` `img_break` hit `GGML_ASSERT(a->type == b->type)` in `pixtral.cpp` `ggml_concat`.

## Verification

```bash
python3 -m unittest discover -s tests -v
```

## License

MIT — see [`LICENSE`](LICENSE). Individual patches preserve upstream attribution for `llama.cpp`, `rdna-boosts`, and `chonk.cpp`.
