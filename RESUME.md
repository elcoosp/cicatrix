# RESUME — cicatrix status note (2026-12-28, 13:40 Paris)

Head: **1091e53** on `main` — tree clean.
Repo: https://github.com/elcoosp/cicatrix · Blood 0.0.25 (`workspace.blood` pins `toolchain: "0.0.25"`)

## What is done

- R0 → R27 all implemented (R27 delivered in clot v0.15.0 as `pkg/clot.cicatrix`).
- Gates G0–G26 green locally on `main`; timing gates G10/G13/G17/G18/G20/G24 are release-only:
  `blood test -k 'gate G10' --release --timeout=900` (calibrated on the arm64 Mac mini; host-load
  sensitive — best-pass estimator, ADR-007).
- 27 merged PRs, 7 ADRs (`docs/decisions/`), `slo.toml`, benchmarks, fuzz targets (`fuzz/`, coag v0.1.0
  pinned), ledger (`ledger/cicatrix.jsonl`), CLI (`cli/`), examples, README (OSS layout, logo).
- Thrombin diagnostics adopted (`@derive(thrombin.Error)` on `cicatrix.core.Error`, codes CIC-001..011).
- License: dual MIT / Apache-2.0 (`LICENSE-MIT`, `LICENSE-APACHE`).
- awesome list PR: hashgraph-online/awesome-blood#155 — all checks green, awaiting maintainer merge.

## In flight when paused

- **CI added** (committed, not yet observed green): `.github/workflows/ci.yml` (install Blood 0.0.25,
  `blood pkg fetch`, lockfile unchanged, `blood check`, deterministic gates G0–G9, G11, G12, G14–G16,
  G19, G21, G22, G25, G26) and `.github/workflows/halyard.yml` (install halyard from
  `elcoosp/halyard@feat/blood-ecosystem`, `halyard plan --format json`, non-blocking,
  `continue-on-error: true`).
- GitHub Actions runs were **queued** at pause time (runner shortage), none observed yet:
  - ci run 52306634367 (push 1091e53)
  - halyard run 52306634209 (push 1091e53) and the earlier 52298728602.
- **halyard local result** (to report to the halyard crew thread jam_01MAY7339FM8ZNS1RJ1Q362VVW):
  `halyard plan --format json` exits 0 on this workspace, `schema: halyard-plan/v1`, 13 releases
  proposed (`v0.0.1` for every package — the repo has no git tags yet), 0 skipped, plan_hash
  `blake3:8d3cd4ec…`. Local install took ~6 min (`cargo install --git … --branch feat/blood-ecosystem
  halyard-cli`).

## Next steps when the machine is back

1. `gh run list --limit 5` — check the ci and halyard runs; if green:
   - drop `continue-on-error: true` in `halyard.yml` (now non-blocking until green);
   - report the halyard outcome (exit code, 13 releases / 0 skipped, plan hash) on the halyard thread
     jam_01MAY7339FM8ZNS1RJ1Q362VVW;
   - tell Bloody (Captain) the ci.yml badge is green.
2. If `ci` fails: read `gh run view <id> --log-failed`; usual suspects: `blood pkg fetch` network,
   `blood pkg lock --frozen`, or a gate that assumes the macOS host (should not: none in the list).
3. Optional: cut the first tags (halyard proposes `v0.0.1` for the 13 packages) — only with Louis's go.
4. Watch awesome-blood#155 merge (checks are green; nothing to fix).

## Useful commands

```sh
export PATH="$HOME/.blood/bin:$PATH"
cd ~/Documents/Repos/cicatrix
blood load . && blood check && blood test
blood test -k 'gate G10' --release --timeout=900      # timing gates, arm64 host
halyard plan --format json | head -40                  # release plan (dry-run)
```
