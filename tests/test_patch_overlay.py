import hashlib
import json
import os
import pathlib
import subprocess
import unittest

REPO_ROOT = pathlib.Path(__file__).resolve().parent.parent
PATCHES_DIR = REPO_ROOT / "patches"
SCRIPTS_DIR = REPO_ROOT / "scripts"
RECEIPT_PATH = REPO_ROOT / "docs" / "receipts" / "r9700_nemochonk_nano_receipt.json"


def sha256_file(path: pathlib.Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


class TestPatchOverlay(unittest.TestCase):
    def _load_manifest(self) -> dict:
        with (PATCHES_DIR / "MANIFEST.json").open("r", encoding="utf-8") as f:
            return json.load(f)

    def test_sha256sums_matches_files_and_manifest(self) -> None:
        manifest = self._load_manifest()
        manifest_hashes = {
            e["path"]: e["sha256"]
            for e in manifest["bringup"] + manifest["steals"]
        }

        sums_path = PATCHES_DIR / "SHA256SUMS"
        self.assertTrue(sums_path.is_file(), "patches/SHA256SUMS missing")

        seen = {}
        for line in sums_path.read_text(encoding="utf-8").splitlines():
            line = line.strip()
            if not line:
                continue
            digest, rel = line.split(None, 1)
            p = REPO_ROOT / rel
            self.assertTrue(p.is_file(), f"Patch listed in SHA256SUMS missing: {rel}")
            actual = sha256_file(p)
            self.assertEqual(actual, digest, f"SHA256 mismatch in SHA256SUMS for {rel}")
            seen[rel] = digest

        self.assertEqual(seen, manifest_hashes, "SHA256SUMS and MANIFEST.json entries/hashes differ")

    def test_all_patch_files_accounted_for_in_manifest(self) -> None:
        manifest = self._load_manifest()
        self.assertEqual(manifest["base_repo"], "https://github.com/stew675/llama.cpp.git")
        self.assertEqual(manifest["base_branch"], "rdna-boosts")
        self.assertEqual(manifest["base_sha"], "8fbfd9baaaae2461f36f7cfd7f5c9d454c668f5c")
        self.assertEqual(manifest["chonk_reference_repo"], "https://github.com/V3sr/chonk.cpp")
        self.assertEqual(manifest["chonk_reference_sha"], "add252e96692b4e4f2159255b27bdae42f1f0229")
        self.assertEqual(manifest["verified_tree_sha"], "0540a4478042e58afd1612c17b5d3b19d9fc708c")
        self.assertEqual(len(manifest["bringup"]), 1)
        self.assertEqual(len(manifest["steals"]), 14)

        expected = {e["path"] for e in manifest["bringup"] + manifest["steals"]}
        actual = set()
        for sub in ("bringup", "steals"):
            for p in (PATCHES_DIR / sub).glob("*.patch"):
                actual.add(str(p.relative_to(REPO_ROOT)))
        self.assertEqual(actual, expected)

    def test_zero_patches_modify_moe_expert_cache_cu(self) -> None:
        for sub in ("bringup", "steals"):
            for p in sorted((PATCHES_DIR / sub).glob("*.patch")):
                text = p.read_text(encoding="utf-8", errors="replace")
                self.assertNotIn(
                    "diff --git a/ggml/src/ggml-cuda/moe-expert-cache.cu",
                    text,
                    f"Patch modifies Flash 422B moe-expert-cache.cu: {p.name}",
                )
                self.assertNotIn(
                    "+++ b/ggml/src/ggml-cuda/moe-expert-cache.cu",
                    text,
                    f"Patch modifies Flash 422B moe-expert-cache.cu: {p.name}",
                )

    def test_scripts_executable_and_bash_syntax(self) -> None:
        scripts = sorted(SCRIPTS_DIR.glob("*.sh"))
        self.assertEqual(
            {s.name for s in scripts},
            {"apply_patches.sh", "build_linux_rocm.sh", "run_nemochonk_r9700.sh"},
        )
        for s in scripts:
            self.assertTrue(os.access(s, os.X_OK), f"Script not executable: {s}")
            res = subprocess.run(["bash", "-n", str(s)], capture_output=True, text=True)
            self.assertEqual(res.returncode, 0, f"bash -n failed for {s}: {res.stderr}")

    def test_build_script_dry_run_default_and_steals_only(self) -> None:
        build_sh = SCRIPTS_DIR / "build_linux_rocm.sh"

        r_default = subprocess.run(
            [str(build_sh), "--dry-run"],
            capture_output=True,
            text=True,
        )
        self.assertEqual(r_default.returncode, 0, r_default.stderr)
        self.assertIn("--all", r_default.stdout)
        self.assertIn("-DGGML_HIP=ON", r_default.stdout)
        self.assertIn("-DGGML_VULKAN=ON", r_default.stdout)
        self.assertIn("-DGGML_NATIVE=ON", r_default.stdout)
        self.assertIn("-DLLAMA_BUILD_TESTS=ON", r_default.stdout)
        self.assertIn("llama-server", r_default.stdout)

        r_steals = subprocess.run(
            [str(build_sh), "--steals-only", "--no-vulkan", "--portable", "--no-tests", "--dry-run"],
            capture_output=True,
            text=True,
        )
        self.assertEqual(r_steals.returncode, 0, r_steals.stderr)
        self.assertIn("--steals-only", r_steals.stdout)
        self.assertIn("-DGGML_VULKAN=OFF", r_steals.stdout)
        self.assertIn("-DGGML_NATIVE=OFF", r_steals.stdout)
        self.assertIn("-DLLAMA_BUILD_TESTS=OFF", r_steals.stdout)

    def test_run_nemochonk_dry_run(self) -> None:
        run_sh = SCRIPTS_DIR / "run_nemochonk_r9700.sh"
        res = subprocess.run([str(run_sh), "--dry-run"], capture_output=True, text=True)
        self.assertEqual(res.returncode, 0, res.stderr)
        for token in (
            "LLAMA_NEMOCHONK_GDP3=compact",
            "LLAMA_DRAFT_GPU_ARGMAX=1",
            "LLAMA_TARGET_GREEDY_ARGMAX=1",
            "LLAMA_MOE_CACHE_SPLIT_JOIN=0",
            "--upstream-moe-cache",
            "--load-mode none",
            "--cpu-moe",
            "--moe-cache-mib 20200",
            "-c 262144",
            "-b 2048",
            "-ub 1024",
            "--spec-type draft-mtp",
            "--spec-draft-n-max 2",
        ):
            self.assertIn(token, res.stdout, f"Missing expected token in dry-run output: {token}")

    def test_receipt_json_metrics(self) -> None:
        with RECEIPT_PATH.open("r", encoding="utf-8") as f:
            data = json.load(f)
        self.assertEqual(data["verified_tree_sha"], "0540a4478042e58afd1612c17b5d3b19d9fc708c")
        self.assertEqual(data["software"]["moe_expert_cache_cu_diff_bytes"], 0)
        self.assertIn("core_hip_rdna_cache_19600", data["stage_comparison"])
        self.assertIn("upstream_moe_cache_20200", data["stage_comparison"])
        self.assertIn("full_overlay_default_20200", data["stage_comparison"])
        self.assertIn("ablation_nosplitjoin_20200", data["ablations"])
        self.assertIn("ablation_nolookahead_20200", data["ablations"])
        self.assertEqual(len(data["greedy_parity"]), 3)
        for name, p in data["greedy_parity"].items():
            self.assertTrue(p["exact_content"], f"Parity content mismatch on {name}")
            self.assertTrue(p["exact_reasoning"], f"Parity reasoning mismatch on {name}")
        self.assertIn("hit_rate_pct", data["moe_cache_stats"])
        self.assertFalse(data["flash_422b_default_path_check"]["upstream_moe_cache"])


if __name__ == "__main__":
    unittest.main()
