# radpaca.cpp

A standalone **patch-overlay repository** bringing verified **Mistral NemoChonk** + [`V3sr/chonk.cpp`](https://github.com/V3sr/chonk.cpp) performance ports, upstream DFlash2 (`#35371`) and MoE cache warmup (`#35301`) improvements, and **ROCm 10.2** large-N tiling fixes to [`stew675/llama.cpp`](https://github.com/stew675/llama.cpp) (`rdna-boosts` `r581`, `8fbfd9ba`) on AMD RDNA 4 / ROCm (`gfx1201`).

Instead of maintaining a full forked `llama.cpp` tree, `radpaca.cpp` applies 15 atomic, checksum-verified patches (`1` bringup + `14` steals) directly on top of `rdna-boosts`—modeled directly on `V3sr/chonk.cpp`.

## What Is This For?

Making **Mistral NemoChonk** and **Meta's Muse Glimmer 1.5** run fast and reliably on AMD ROCm / RDNA 4 (`gfx1201`) on top of `stew675/llama.cpp` (`rdna-boosts` `r581`)—without maintaining a full fork.

Headline results verified on a single **Radeon AI PRO R9700 (32 GiB VRAM)** (`r581` overlay `0540a447`):

- **NemoChonk Nano 95B (`Q8_0-MXFP4`, tested at `262K` ctx, `ub=1024`, `1.80 GiB` MTP-2 draft):**
  - **Decode:** **`36.10–39.62 t/s`** (`36.10 t/s` car wash, `39.62 t/s` greedy code, `37.97 t/s` sampled code, `38.40 t/s` 4K RAG synthesis) with **`3.5 GiB` VRAM headroom** (`29,067.6` MiB after load, `28,457.6` MiB after run out of `32,624.0` MiB).
  - **Warmup on load (`#35301`):** `6,336/6,336` MoE cache slots (`19.72 GiB`) populated in **`0.75 s`** before the first request.
  - **Prefill (4,118-tok RAG prompt):** **`599.98 t/s`** on `r581` (`prefill_fallback_count=1` with `n_splits_pp=58` borrow guard); historical peak **`857.28 t/s`** prior to `r581` borrow safety guard.
  - **Exact parity:** `3/3` byte-for-byte identical greedy outputs (`content` + `reasoning`), `92.56%` MoE cache hit rate, `rs_replay = false`.
- **NemoChonk Flash 422B (`Xylolabs GSQ-RCO IQ2_XXS` + `ggml-org Q8_0 mmproj`, `262K` ctx, `ub=1024`):** kept 100% untouched on `rdna-boosts`'s bounded `moe-expert-cache.cu` arena (`0`-diff invariant enforced; `12.75 GiB` arena, Prompt A `699` tok & Prompt B `1,718` tok PASS, `9.55–13.70 t/s` decode).
- **Muse Glimmer 1.5 30B (`INT4-Q4_K` + `#35371` DFlash2 + vision/video):** `#35153` is now upstream in `r581`; verified at `512K` `f16` KV context on `32 GiB` VRAM with **`74.66–79.81 t/s`** decode and `0` DFlash2 errors (all three models support up to `1M` context with more memory).

## How to Use This

### 1. Clone & Build (ROCm / HIP)

```bash
git clone https://github.com/haplesshero13/radpaca.cpp.git
cd radpaca.cpp

# Fetches stew675/llama.cpp at the pinned r581 base SHA, verifies SHA-256 checksums,
# applies all 15 patches, and builds with Ninja + ROCm
./scripts/build_linux_rocm.sh --amdgpu-targets gfx1201
```

Useful build flags:
- `--rocm-path /opt/rocm` — auto-detects `/opt/rocm/core-10.2` or `/opt/rocm` if omitted.
- `--amdgpu-targets auto` — auto-detects via `rocminfo` (fallback `gfx1201`).
- `--install-dir ./dist` — copies `llama-server`, test binaries, and shared libraries into a side-by-side directory.
- `--steals-only` — applies only `patches/steals/` (for a rebased `rdna-boosts` checkout that already includes `LLAMA_UPCAST_BF16_1D` and nextn partial load).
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

**Muse Glimmer 1.5 30B (straight from Meta)** — from [`meta-models/Muse-Glimmer-1.5-30B-GGUF`](https://huggingface.co/meta-models/Muse-Glimmer-1.5-30B-GGUF) *(support is now upstream in `rdna-boosts` `r581` via `#35153`)*:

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
Verified build: `version: 1.2.0-dev (build 198, commit 0540a447)` on `rdna-boosts` `r581` (`8fbfd9ba`).  
Full machine-readable receipt: [`docs/receipts/r9700_nemochonk_nano_receipt.json`](docs/receipts/r9700_nemochonk_nano_receipt.json).

### `r581` (`0540a447`) Verification

#### NemoChonk Nano 95B (`c=262144`, `ub=1024`, `--upstream-moe-cache`, `20200 MiB`, `SPLIT_JOIN=0`)

- **Load & Warmup:** `load_s=91.37`, `populated 6336/6336 MoE cache slots, 19.72 GiB in 0.75 s`, `rs_replay = false`, `sched_reserve: skipping MoE cache borrowing because pp graph has splits = 58 > 1`.
- **VRAM:** `29,067.6 MiB` after load, `28,457.6 MiB` after run (`32,624.0 MiB` total — `~3.5 GiB` headroom after load).

| Prompt | Prompt Tok | Prefill | Predicted Tok | Decode | Draft Accept | Greedy Parity |
|---|---:|---:|---:|---:|---:|---|
| `car_wash_t0` | 37 | 26.21 t/s | 108 | 36.10 t/s | 56/104 (53.85%) | exact (`content [78,78]`, `reasoning [351,351]`) |
| `quicksort_t0` | 32 | 107.82 t/s | 1024 | 39.62 t/s | 562/919 (61.15%) | exact (`content [0,0]`, `reasoning [4045,4045]`) |
| `quicksort_t1` | 4 | 60.83 t/s | 1024 | 37.97 t/s | 539/967 (55.74%) | — (sampled) |
| `rag_synthesis_t0` | 4,118 | 599.98 t/s | 512 | 38.40 t/s | 283/456 (62.06%) | exact (`content [377,377]`, `reasoning [1548,1548]`) |

- **`MOE_CACHE_STATS` (`0540a447`):** `784,972` lookups, `726,601` hits (`92.56%`), `58,371` GPU misses, `0` CPU misses, `49.81 MiB/tok` H2D, `3` prefill stream batches (`84` layers staged), `prefill_fallback_count=1`, `18,618` prestaged pairs (`14,272` prestage hits).

#### NemoChonk Flash 422B Default-Path Check (`Xylolabs/NemoChonk-Flash-422B-A24B-Preview-GSQ-RCO-GGUF` `IQ2_XXS` + `ggml-org Q8_0 mmproj`)

- **Config:** `c=262144`, `ub=1024`, `--moe-cache-mib 16000 --limit-host-experts 92`, **no** `--upstream-moe-cache`.
- **Load & VRAM:** `load_s=44.77`, `12.75 GiB` (`12,795.0 MiB`) arena, `31,314.4 MiB` after load, `31,565.8 MiB` after run (`32,624.0 MiB` total).

| Test | Prompt Tok | Prefill | Predicted Tok | Decode | Arena Hit | Result |
|---|---:|---:|---:|---:|---:|---|
| Prompt A (`ZEBRA-111, ZEBRA-2220, ZEBRA-3885`) | 699 | 103.55 t/s | 60 | 9.55 t/s | 65.79% | PASS |
| Prompt B (`42`, `Alpha-44`) | 1,718 | 196.29 t/s | 80 | 13.70 t/s | 68.73% | PASS |

#### Muse Glimmer 1.5 30B (`512K` `f16` KV + `#35371` DFlash2 `n_max=5` + `mmproj`)

Verified on `80a3b20e` (differs from `0540a447` only in NemoChonk `rs_replay` exclusion and large-N rocBLAS tiling):

- **Load & VRAM:** `load_s=19.03`, `27,160.0 MiB` after load, `27,214.8 MiB` after run (`32,624.0 MiB` total), `0` DFlash2 errors.

| Prompt | Prompt Tok | Prefill | Predicted Tok | Decode | Draft Accept |
|---|---:|---:|---:|---:|---:|
| `car_wash_t0` | 174 | 535.18 t/s | 512 | 74.66 t/s | 342/841 (40.67%) |
| `quicksort_t0` | 23 | 181.22 t/s | 512 | 79.81 t/s | 353/788 (44.80%) |

#### Unit Tests (`ROCm0`, `ROCBLAS_USE_HIPBLASLT=0`)

- `test-target-greedy-argmax <nano.gguf>`: **ALL PASSED** (`17` `ok` checks)
- `test-moe-cache-ops`: **24/25** (fill `5/5`, cache `15/15`, host-call `4/4` PASS; synthetic `borrow` probe mismatch is a known benign `rdna-boosts` Issue #323 quirk)
- `test-backend-ops -b ROCm0 -o GATED_DELTA_PRODUCT`: **35/35 PASS**
- `test-backend-ops -b ROCm0 -o ARGMAX`: **12/12 PASS**
- `test-backend-ops -b ROCm0 -o LIGHTNING_INDEXER`: **374/374 PASS**
- `test-backend-ops -b ROCm0 -o MUL_MAT` (60s run after `mm.cu` tiling): **1,071 OK, 0 FAIL**

### Historical Stage Comparison & Ablations (pre-`r581` baseline)

Model: `NemoChonk-Nano-95B-A7B-Preview-Q8_0-MXFP4.gguf` + `mtp-NemoChonk-Nano-Q3Kout-Q2Kexp.gguf` (1.80 GiB draft), `-c 262144 -ctk q8_0 -ctv q8_0 -b 2048 -ub 1024 --spec-type draft-mtp --spec-draft-n-max 2`.

| Run | Cache (MiB) | `quicksort_t0` decode | `quicksort_t1` decode | `rag_synthesis_t0` prefill (4,118 tok) | `rag_synthesis_t0` decode | Hit rate |
|---|---:|---:|---:|---:|---:|---:|
| Core HIP + GPU argmax (`rdna-boosts` cache) | 19,600 | 37.32 t/s | 34.86 t/s | 736.04 t/s | 34.79 t/s | — |
| + Upstream MoE cache (`--upstream-moe-cache`, no prefill stream) | 20,200 | 39.24 t/s | — | 461.31 t/s | 37.73 t/s | — |
| Full overlay (defaults ON) | 20,200 | 38.96 t/s | 36.53 t/s | 857.28 t/s | 37.54 t/s | 93.55% |
| Full overlay (`LOOKAHEAD=0` ablation) | 20,200 | — | — | 565.94 t/s | 37.21 t/s | 91.37% |
| Full overlay (`SPLIT_JOIN=0` — recommended) | 20,200 | 39.36 t/s | 37.66 t/s | 763.07 t/s | 37.83 t/s | 93.61% |
| Full overlay (`FILL_CTAS=4` ablation) | 20,200 | 37.82 t/s | 36.20 t/s | 774.17 t/s | 35.89 t/s | 93.61% |
| Full overlay (`20800` MiB cache) | 20,800 | 39.16 t/s | 35.63 t/s | 799.34 t/s | 37.46 t/s | 93.92% |

## Patch Architecture

Patches are split into two ordered series in [`patches/`](patches/) and indexed by [`patches/MANIFEST.json`](patches/MANIFEST.json) and [`patches/SHA256SUMS`](patches/SHA256SUMS):

| Series | Count | Range | Purpose |
|---|---:|---|---|
| `patches/bringup/` | 1 | `8fbfd9ba..a9e6c432` | `LLAMA_UPCAST_BF16_1D` and partial load for nextn GGUFs |
| `patches/steals/` | 14 | `a9e6c432..0540a447` | HIP/ROCm ports from `chonk.cpp` (incl. `v1.2.2` Issue #9 borrow/realloc guards), wave32 upstream MoE cache opt-in, ROCm 10.2 `<= 2^19`-col rocBLAS tiling, `#35371` DFlash2 optimization, and `#35301` MoE cache warmup |

- **`--all`** (default): applies `patches/bringup/` then `patches/steals/` onto base `8fbfd9baaaae2461f36f7cfd7f5c9d454c668f5c`, producing a tree **byte-for-byte identical** to the verified build (`0540a4478042e58afd1612c17b5d3b19d9fc708c`).
- **`--steals-only`**: applies only `patches/steals/` onto a tree that already provides `LLAMA_UPCAST_BF16_1D` and nextn partial load.

### Retired Bringup Patches (Upstream in `rdna-boosts` `r581`)

- PR `#35028` — Mistral NemoChonk Nano and Flash support.
- PR `#35153` — Muse Glimmer 1.5 vision and video support.
- Draft-only NemoChonk MTP detection by missing `output_norm`.

### What Was Ported vs. Explicitly Skipped

**Ported (`patches/steals/` `0001`–`0014`):**
- **Core HIP & Speculative Decoding:**
  - `0001` — `float2` staging for non-F16/E4M3 lightning-indexer keys.
  - `0002` — fused `GATED_DELTA_PRODUCT`, compact state, and rollback on HIP; **excludes NemoChonk from `rs_replay`** because fused compact `build_gdp` uses snapshot planes (`1 + n_rs_seq`) rather than pending-input replay.
  - `0003` — token-only GPU argmax for draft and greedy target.
  - `0004` — `nemochonk.draft_output_vocab_map` reduced draft head.
  - `0011` — ROCm 10.2 large-N tiling (`ne11 > 2^19` chunked into `<= 2^19`-col tiles) for **both** `rocblas_sgemm` (`>= 2^22` silent column truncation) and `rocblas_gemm_ex` (`>= 2^21` silent column truncation), plus NemoChonk Hyper-Connection residual mixing kept in F32 (`nemochonk.cpp`).
- **Wave32 Upstream MoE Cache & Warmup:**
  - `0005` — `GGML_CUDA_INTERNAL_CACHE_OPS` on HIP wave32 + opt-in `--upstream-moe-cache`.
  - `0006` — `after_lookup` MoE prefetch overlap + `cache_fill` early ballot.
  - `0012` — `chonk.cpp` `v1.2.2` borrow/realloc safety guards (Issue #9): `moe_borrow_margin` / `moe_borrow_budget`, skip borrowing when `n_splits_pp > 1`, unconditional `borrow_invalidate()` on `sched_graph_realloc`, and atomic rollback if borrowed group `init_dev()` fails.
  - `0014` — upstream `#35301` MoE cache warmup on load (`LLAMA_MOE_CACHE_WARMUP=0` disables).
- **Prefill Streaming, Sync & Telemetry:**
  - `0007` — `get_value_from_env` negation-guard fix.
  - `0008` — selective MXFP4 prefill streaming + lookahead prestaging.
  - `0009` — per-bank split-join `cache_fill` sync.
  - `0010` — `max-in-graph=32`, JSON `MOE_CACHE_STATS`, NT fill, speculative verify bucketing, and `between_passes` broadening.
- **DFlash2:**
  - `0013` — upstream `#35371` removing redundant DFlash2 copies and repeats.

**Explicitly Skipped:**
- `LLAMA_CHONK_GRAPH_CACHE` (and `v1.2.2` `graph.cuh`/`ggml-cuda.cu` watch hunks) — superseded by `rdna-boosts`'s keyed HIP graph cache.
- `LLAMA_MMVQ_MXFP4_REUSE` — NVIDIA GA10x-specific; not applicable to RDNA 4 / `gfx1201`.
- **`ggml/src/ggml-cuda/moe-expert-cache.cu` (0-diff invariant)** — left completely untouched so NemoChonk Flash 422B continues running on `rdna-boosts`'s default cache engine. `scripts/apply_patches.sh` asserts this invariant on every apply run.

## Runtime Environment Variables

| Variable | Default | Description |
|---|---|---|
| `LLAMA_UPSTREAM_MOE_CACHE` | `0` (set `1` or `--upstream-moe-cache`) | Opt into upstream `llama_moe_cache` and disable `rdna-boosts`'s `moe-expert-cache.cu` arena |
| `LLAMA_MOE_CACHE_WARMUP` | `1` | Populate MoE cache during model load (`#35301`; set `0` to disable) |
| `LLAMA_UPCAST_BF16_1D` | `0` | Upcast 1D BF16 tensors to F32 on model load |
| `LLAMA_NEMOCHONK_GDP3` | `0` (`padded`) | Set `compact` for fused `GATED_DELTA_PRODUCT` compact state & rollback on HIP |
| `LLAMA_DRAFT_GPU_ARGMAX` | `0` | Set `1` for token-only GPU argmax in greedy MTP drafting |
| `LLAMA_TARGET_GREEDY_ARGMAX` | `0` | Set `1` for token-only GPU argmax in greedy target verification |
| `LLAMA_CHONK_MOE_PREFETCH` | `1` | Overlap `after_lookup` MoE prefetch between cache fill and consumer (alias: `LLAMA_NEMOCHONK_MOE_PREFETCH`) |
| `LLAMA_MOE_CACHE_SPLIT_JOIN` | `1` | Per-bank split-join `cache_fill` sync (`0` wins slightly on R9700 decode ablations) |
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

- **[`V3sr/chonk.cpp`](https://github.com/V3sr/chonk.cpp)** (ref `add252e96692b4e4f2159255b27bdae42f1f0229`) — source design for fused `GATED_DELTA_PRODUCT`, compact state/rollback, token-only GPU argmax, reduced draft head, selective MXFP4 prefill streaming + lookahead prestaging, split-join cache-fill sync, `v1.2.2` borrow/realloc safety guards, and overlay repo structure.
- **[`stew675/llama.cpp`](https://github.com/stew675/llama.cpp)** (`rdna-boosts` `r581`, base `8fbfd9baaaae2461f36f7cfd7f5c9d454c668f5c`) — RDNA-optimized `llama.cpp` base with keyed HIP graph caching and Flash 422B's `moe-expert-cache.cu`.
- **[`ggml-org/llama.cpp`](https://github.com/ggml-org/llama.cpp)** — upstream foundation, PR `#35028` (NemoChonk Nano/Flash), PR `#35153` (Muse Glimmer 1.5 vision/video), PR `#35301` (MoE cache warmup), and PR `#35371` (DFlash2 redundant copies/repeats removal).

## Known Issues / Upgrade Checklist

- **Flash 422B `mmproj` dtype:** Use `ggml-org`'s `Q8_0` `mmproj` (`v.token_embd.img_break = F32`); `BF16` projectors with `BF16` `img_break` hit `GGML_ASSERT(a->type == b->type)` in `pixtral.cpp` `ggml_concat`.
- **Upstream `test-moe-cache-ops` borrow probe:** Synthetic `borrow` probe mismatch (`24/25`, while fill `5/5`, cache `15/15`, and host-call `4/4` pass) is a known benign `rdna-boosts` Issue #323 quirk.

## Verification

```bash
python3 -m unittest discover -s tests -v
```

## License

MIT — see [`LICENSE`](LICENSE). Individual patches preserve upstream attribution for `llama.cpp`, `rdna-boosts`, and `chonk.cpp`.
