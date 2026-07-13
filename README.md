# MocksCaml-metrics

Mock of `oxcaml/oxcaml-metrics`, used to prototype a leaner metrics pipeline
before changing the real repos. Pairs with the producer mock in
[`oxcaml/MocksCaml`](https://github.com/oxcaml/MocksCaml) (branch
`metrics-releases-prototype`, `tools/metrics-mock/`).

## Design (the change being prototyped)

The real `oxcaml-metrics` is used as a git-backed file store for raw profiling
data: every commit to `oxcaml/oxcaml` pushes a ~3.5 MB `profiles-*.tar.gz` plus a
raw `artifact-sizes-*.csv` into git, and a second workflow converts them. Git
retains every blob forever, so the checkout is ~1.8 GB and growing, and every CI
run full-clones it.

This repo models the fixed design:

- **`data/`** — small processed per-commit CSVs (`metrics-<date>-<sha>.csv`, ~40
  rows) plus monthly consolidations (`metrics-YYYY-MM.csv`). This is the only
  thing the dashboard reads, and the only thing committed to git.
- **Raw data lives in Release assets, never in git.** The producer archives each
  run's `profiles-*.tar.gz` + `artifact-sizes-*.csv` to a monthly GitHub Release
  (`raw-YYYY-MM`) via `gh release upload`. Durable, browsable, downloadable for
  reprocessing, and out of the git packfile.
- **Processing happens in the producer**, not here. The producer sparse-clones
  this repo (`data/` + `scripts/`), runs `scripts/convert_metrics.py`, and commits
  only the `data/` delta — one commit, no producer→processor ping-pong. There is
  no `process-metrics.yml` here anymore.
- **`docs/`** — the static dashboard, deployed to GitHub Pages by
  `deploy-pages.yml`. It auto-detects the repo from the Pages URL, so it works
  unmodified for `oxcaml.github.io/MocksCaml-metrics/`.

### Why raw goes to Releases (not artifacts/cache)

The processed CSVs are deliberately lossy (per-file sizes → 13 extension sums;
~60 compiler passes/module → 6 summed passes). Any *future, better* analysis needs
the raw, so it must be retained durably. That rules out short-lived Actions
artifacts (≤90 days) and the Actions cache (7-day eviction, 10 GB/repo cap).
Release assets preserve everything the old git history did, without the bloat.

## Invariant, enforced

`.github/workflows/guard-no-raw.yml` fails CI if anything under `raw-data/` is
tracked, or if any tracked file exceeds 1 MiB. Keeps raw/binaries out of git for
good. `.gitignore` also ignores `raw-data/` and archives locally.

## Raw retention

Raw Release assets are the **reprocessing horizon**: how far back a *new* metric
can be re-derived. `.github/workflows/prune-raw-releases.yml` runs weekly and
deletes `raw-YYYY-MM` Releases older than `RETENTION_MONTHS` — a constant
committed in that workflow (default **12**), so changing it goes through review
and history. A manual run can override it for a one-off via the `retention_months`
input. Committed `data/*.csv` are never touched — they remain the permanent, if
lossy, record. Run the workflow manually (`workflow_dispatch`) for a dry-run
preview first.

## `scripts/`

- `convert_metrics.py` — raw → processed CSV (run by the producer).
- `concat_monthly_metrics.py` — fold per-commit CSVs into monthly consolidations.
- `reprocess_all.sh` — rebuild all `data/` from raw (now: raw pulled from Releases,
  e.g. `gh release download raw-YYYY-MM`).

## Known follow-up (not fixed here)

The dashboard lists `data/` via one unauthenticated GitHub API call per file, so
with hundreds of per-commit CSVs it hits the 60 req/hr limit. Consolidating
aggressively into monthly files (or shipping a single `data/index.json` +
concatenated CSV) would fix it. Out of scope for this prototype.
