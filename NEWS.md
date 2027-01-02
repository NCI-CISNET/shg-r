# SmokingHistoryGenerator

## 7.2.1

- The CPD category values can also be given in a `cpd_category_values.txt` file in the smoking parameter set, one value per category. It takes precedence over the `cpd_categories` block of `metadata.yml`; `cpd_category_values` takes precedence over both. The same checks apply: one positive integer for each CPD category.

## 7.2.0

### Fixes found in pre-release testing

- A data row with a missing or blank value in a CPD, initiation or cessation file now stops the run with an error instead of crashing R. Blank lines are ignored.
- `useConfig()` with a config that has no `cpd_category_values` no longer keeps values set earlier on the object.
- `getReproConfig()` records the CPD values the run used, including those read from `metadata.yml`.
- Saved YAML configs keep large seeds and counts exactly.
- A local parameter zip rebuilt at the same path is extracted again.
- Setting `smok_params_source` or `mort_params_source` without loading the parameter set now warns.
- Large numbers of CPD categories load, and more segments than people no longer divides by zero.
- Clearer error for shorthand `cpd_categories`, and `shg_cpd_to_cigarettes(NA, ...)` returns one `NA`.

### Any number of CPD categories

- CPD files may have any number of categories (one per `CAT` column). The mortality file needs exactly one `CS_CAT` column for each.
- Internally, CPD is now a category index (1, 2, ...). `cpd_format = "runs"` reports the index (`cpd_category`), as before. `"sparse"`, `"legacy"`, file output and legacy XML (`<CPD>`) still report cigarettes per day, unchanged.
- New `cpd_category_values`: cigarettes per day for each category. It is used for the cigarettes per day output and by the former-smoker Burns formula (which needs a person's average CPD). Saved in configs when set.
- The values can instead come from a `cpd_categories` block in the smoking parameter set's `metadata.yml`, which the bundled inputs now have. **There are no default values any more:** they must be positive integers, one per category, from one of these two places, or the run stops with an error. This includes `shg_cpd_to_cigarettes()`, whose `values` argument is now required, and replaying saved configs whose parameter set has no `cpd_categories`.
- `LegacyRunWebVersion()` follows the same rules: it reads `metadata.yml` next to the `CPD_DATA` file unless `cpd_category_values` is set, and writes an error if the number of values or of mortality `CS_CAT` columns differs from the CPD file.
- New `shg_cpd_to_cigarettes()` maps category indexes to cigarettes per day. A `"runs"` result stores the values the simulation used as the `"cpd_category_values"` attribute of its `cpd` data frame, and `shg_join_cpd_runs()` uses them for its `cigarettes_per_day` column.
- Simulated results are unchanged (golden outputs identical).

### Smoker mortality now depends on how much each person smokes (results change)

- **The bug.** Mortality for current and former smokers ignored smoking intensity. The mortality file has a never-smoker column (`NS`) and one current-smoker column per CPD category (`CS_CAT1` = 3 cigarettes per day, ..., `CS_CAT6` = 60). The code that picked a smoker's column was lost when CPD became year-by-year categories, so every smoker's risk came from `CS_CAT1`, read one year of age too late (age + 1), and `CS_CAT6` was never loaded. Present since the 6.3.3.1 engine source.
- **The fix.** Each year, a current smoker's risk comes from the column of their CPD category that year, at their age. A former smoker's Burns excess-risk blend uses the column of their category in the last year they smoked, so their risk continues from where it was when they quit (in the quit year the blend equals that column). Never smokers are unchanged.
- **Average CPD of former smokers.** The Burns formula's average cigarettes per day now stops at the last year smoked, the same age that picks the column. Earlier engines also counted the quit age. The sparse and runs CPD outputs still list that age. In checks with 1M people per sex born 1950, this changes the age at death of about 0.2% of people who quit. `legacy_mortality_lookup = TRUE` keeps the earlier average.
- **Example** (man born 1960, NHIS-2018 all-cause table): he smokes 20/day from 18, 10/day from 40, and quits at 45.

  | Ages | Status | Before (all engines to 6.8.0) | Now |
  |---|---|---|---|
  | 18-39 | smoking 20/day | `CS_CAT1` at age + 1 | `CS_CAT3` at his age |
  | 40-44 | smoking 10/day | `CS_CAT1` at age + 1 | `CS_CAT2` at his age |
  | 45+ | former smoker | `NS` blended with `CS_CAT1` at age + 1 | `NS` blended with `CS_CAT2` at his age |

  His yearly risk at 44 / 45 / 60 goes from 0.0040 / 0.0042 / 0.0088 to 0.0047 / 0.0054 / 0.0100.
- **Effect** (bundled inputs, men born 1950, by average CPD): mean age at death +0.35 years for 3/day smokers, -0.7 for 10/day, -2.2 for 20/day, -3.2 for 30/day, -3.8 for 40/day and -4.4 for 60/day; never smokers unchanged.
- `legacy_mortality_lookup = TRUE` restores the old lookup and reproduces earlier results exactly. Configs with `config_version` 1.0 or 1.1 load with `TRUE`; `getConfig()` now writes `config_version` 1.2 with the new field.
- The number of smoking-status columns is read from the mortality file instead of being fixed at six. With the new lookup the file needs exactly one `CS_CAT` column per CPD category; otherwise the run stops with an error before simulating.
- The script `demo/smoker-mortality-columns.R` in the GitHub repository shows the column each smoker gets and checks the rules by experiment. New tests fail if any column is ignored, read at the wrong age, or read for the wrong people.
- Engine build id is now `6.9.0`.

### Xoshiro256 random number strategy (opt-in)

- New `rng_strategy = "Xoshiro256"` uses xoshiro256++ with per-person streams, so like the default `RngStream` it gives common random numbers: results do not depend on `number_of_segments` or `num_threads`, and a scenario change leaves unaffected people's draws unchanged.
- When added, about 1.8× faster single-threaded than `RngStream` and about 1.3× faster on all cores (about 1.2× in the released 7.2.0, after the speed-ups below) (1M people, averaged over 20-year birth cohorts 1900–2020, NHIS-2018 inputs, 12-core Apple M3 Pro: 2.09 s → 1.16 s single-threaded, 0.51 s → 0.39 s at 10 threads).
- Set the seed with `xoshiro_seed` (a whole number in [0, 2^53), default 12345). It is saved in configs as a single `seeds` value and written as `<XOSHIRO_SEED>` in output file headers.
- Each person's four streams start from consecutive SplitMix64 outputs keyed by the seed, so every stream starts from a different state. Unlike `RngStream` substreams, the streams are not proven non-overlapping; with a period of 2^256 and a few hundred draws per stream, the chance of any overlap is below 1e-50 even for 10 billion people. `RngStream` remains the default for models that need the formal guarantee.
- Results differ from both `RngStream` modes for the same seed. Engine build id is now `6.7.0`.

### CPD runs output and faster simulations

- New `cpd_format = "runs"` returns `list(people, cpd)`. `people` is the usual data frame without the CPD column. `cpd` has one row per run of consecutive ages in one CPD category (`person`, `start_age`, `end_age`, `cpd_category`). Smokers average about two runs each, so this is much smaller than one value per year. It is also nearly as fast as `cpd_format = "none"`, because worker threads build the runs and no R string is created per smoker. `"sparse"` stays the default.
- New `shg_join_cpd_runs()` puts a `"runs"` result back into one data frame, ready to analyse or write to CSV: `shape = "runs"` (default; one row per run with the person's columns), `"years"` (one row per person and smoking age) or `"sparse"` (one row per person with the CPD string, identical to `cpd_format = "sparse"`). Never smokers get one row with `NA` CPD columns unless `keep_never_smokers = FALSE`.
- `"sparse"` stays the default. The README and help pages now recommend `cpd_format = "runs"` with `shg_join_cpd_runs()` for large runs. They also recommend `rng_strategy = "Xoshiro256"` for speed. Per 1M people at 10 threads, `"runs"` takes 0.047 s with `RngStream` and 0.039 s with `Xoshiro256`, against 0.143 s and 0.123 s for `"sparse"`; with the join, 0.113 s and 0.105 s.
- Faster runs with identical output (all golden-output tests unchanged):
  - With per-person streams (`RngStream` by default, and `Xoshiro256`), CPD draws stop at the last age that is output instead of continuing to age 99. Later draws come from the person's own streams and were never used.
  - The per-person `RngStream` generator refills 8 draws at a time instead of 16, wasting fewer draws at the end of each person's streams.
  - `runSimFromFixedValues()` reads the input tables once instead of twice, halving the fixed cost per call (0.09 s → 0.05 s), which matters for many small runs.
- Timings for 1M people, averaged over birth cohorts 1920, 1960 and 2000 (NHIS-2018 inputs, 12-core Apple M3 Pro, R 4.6.2):

  | Strategy | Threads | 7.2.0-rc.1 (`sparse`) | Now (`sparse`) | Now (`runs`) |
  |---|---|---|---|---|
  | `RngStream` (default) | 1 | 2.02 s | 1.47 s | 1.33 s |
  | `RngStream` (default) | 10 | 0.47 s | 0.36 s | 0.22 s |
  | `Xoshiro256` | 1 | 1.07 s | 0.87 s | 0.73 s |
  | `Xoshiro256` | 10 | 0.36 s | 0.30 s | 0.14 s |

  `legacy_rng_streams = TRUE` runs are unchanged apart from the smaller fixed cost.

### Inverse-CDF sampling for per-person streams (results change)

- With per-person streams (`RngStream` by default, and `Xoshiro256`), each event now uses a single random number instead of one per year of age. Initiation, cessation and death each use one uniform u; the event happens at the first age where u exceeds S(a), the probability of no event through age a (the product of 1 − p over the yearly probabilities). CPD uses one draw for how long a person keeps their category and one for the category they move to. Draws per person fall from about 150 to about 7.
- This samples exactly the same distributions as one draw per year. In checks with 400k–4M people per arm, all distributions agreed within sampling error: initiation, cessation and death ages (overall and by smoking status), CPD category by age, average CPD and runs per smoker. New tests in `test-inverse-cdf.R` check this.
- Scenario comparisons keep common random numbers. Each event has its own random number, so a scenario such as `immediate_cessation_year` leaves everything before it unchanged for every person.
- **Results differ for the same seed** from 7.2.0-rc.1 and the 7.1.0 per-person streams. `legacy_rng_streams = TRUE` (one draw per year, shared streams) and `MersenneTwister` are unchanged and still reproduce 7.0.0. Engine build id is now `6.8.0`.
- Faster, most of all for the default `RngStream`. Timings for 1M people, `cpd_format = "runs"`, same setup as above:

  | Strategy | Threads | One draw per year | Inverse CDF |
  |---|---|---|---|
  | `RngStream` (default) | 1 | 1.33 s | 0.66 s |
  | `RngStream` (default) | 10 | 0.21 s | 0.13 s |
  | `Xoshiro256` | 1 | 0.73 s | 0.50 s |
  | `Xoshiro256` | 10 | 0.13 s | 0.11 s |

  With the default `cpd_format = "sparse"`, `RngStream` at 10 threads takes 0.29 s (0.47 s in 7.2.0-rc.1). The per-person `RngStream` buffer is now 4 draws.

### Input tables kept between calls (identical output)

- An `SHGInterface` object now keeps the input tables it loaded and reuses them on later calls (`runSimFromFixedValues()`, `runSimFromDataFrame()`, `get_data_shape()`) while the four input paths and each file's size and modification time stay the same. Changing `input_data_folder` or a file name, or editing a file, loads the tables again.
- This removes the fixed cost of about 0.05 s from every call after the first, which matters for loops of many runs on one object (calibration, scenario sweeps). 1M people, `cpd_format = "runs"`, repeated calls on one object: `RngStream` 0.14 s → 0.09 s and `Xoshiro256` 0.12 s → 0.07 s at 10 threads; a 1,000-person run takes 0.001 s instead of 0.046 s. A new object, or the first call, costs the same as before.

### Faster inverse-CDF event ages (identical output)

- With per-person streams, the initiation age, the cessation age and the never-smoker part of mortality are now found by binary search in precomputed survival rows instead of a year-by-year walk. Each row (by race, sex, birth year and start age) is built once per thread with the same products as the walk, so results are bit-identical. The per-year walk is still used for current- and former-smoker mortality and CPD, whose survival depends on the person's own history. Shared streams (`legacy_rng_streams = TRUE`, `MersenneTwister`) are unchanged.
- The per-person `RngStream` substream jump now reduces each matrix row once instead of once per product (exact integer arithmetic, same numbers).
- Timings for 1M people, `cpd_format = "runs"`, same setup as above:

  | Strategy | Threads | 7.2.0 inverse CDF | Now, new object | Now, repeated calls on one object |
  |---|---|---|---|---|
  | `RngStream` (default) | 1 | 0.68 s | 0.40 s | 0.35 s |
  | `RngStream` (default) | 10 | 0.14 s | 0.10 s | 0.05 s |
  | `Xoshiro256` | 1 | 0.50 s | 0.33 s | 0.28 s |
  | `Xoshiro256` | 10 | 0.12 s | 0.09 s | 0.04 s |

## 7.1.0 (unreleased)

### Common random numbers (RngStream default changes results)

- `RngStream` runs now give each person their own MRG32k3a substreams (person `k`, stream `s` uses substream `4k + s` of the seed). Results no longer depend on `number_of_segments` or `num_threads`, and a scenario change (for example `immediate_cessation_year`) leaves the random draws of people it does not affect unchanged, so scenario comparisons have much lower Monte Carlo noise.
- **Results differ from earlier releases for the same seed.** Set `shg$legacy_rng_streams <- TRUE` (or `legacy_rng_streams: true` in a config) to use the pre-7.1 shared per-segment streams and reproduce results from 7.0.0 and earlier exactly. `MersenneTwister` and `LegacyRunWebVersion()` are unchanged.
- `legacy_rng_streams` applies only to `rng_strategy = "RngStream"`: setting it to `TRUE` with another strategy is an error, and switching away from `RngStream` resets it to `FALSE` with a message.
- Config lists from `getConfig()` are now `config_version` `1.1` and include `legacy_rng_streams`. Saved `1.0` `RngStream` configs without the key load with `legacy_rng_streams = TRUE`, so they still reproduce their original results.
- Engine build id is now `6.6.0`.

### Performance

- Simulations are faster. With `legacy_rng_streams = TRUE`, output is bit-identical to 7.0.0. The default per-person streams run at the same speed as the legacy streams on all cores and up to about 10% slower single-threaded. Averaged over birth cohorts 1900–2020 (1M people, NHIS-2018 inputs, 12-core Apple M-series): 8.8 s → 2.0 s single-threaded (about 4.4×) and 1.43 s → 0.52 s on all cores (about 2.8×).
  - CPD switching tables are built once per race/sex/cohort stratum instead of per person.
  - `RngStream` uses exact integer MRG32k3a arithmetic and fills its buffer in batches.
  - `pow(years_since_cessation, B3)` in former-smoker mortality is tabulated.
- New golden-output tests guard against unintended result changes in both RNG modes.

### Bug fixes

- `rngstream_seed` now rejects values the MRG32k3a generator cannot use (non-finite, negative, fractional or out-of-range values, or an all-zero triple) instead of overflowing.
- In-memory multi-segment runs no longer leak their simulators (about 20 MB per 100k-person run with 50 segments).
- Parameter sets with more than 6 smoking-intensity groups fall back to the per-person CPD routine instead of the CPD cache.

## 7.0.0

### Version numbering

- Package releases now use standard R semver (starting at `7.0.0`). The former `{CLI engine}-{R wrapper}` form (e.g. `6.5.3-1.0.1` on CRAN) is retired.

### Memory safety (CRAN gcc-ASAN / valgrind)

- Fix seed string alloc/dealloc mismatch in `RunWebVersion` (`new[]` / `delete[]` consistently).
- Fix uninitialized error message when the legacy error file cannot be opened.
- Resolve `fast_itoa` ODR conflict between R wrapper and simulation engine.

### Path layout (shorter defaults)

- Default table subfolders renamed from `smoking/` and `mortality/` to **`smok/`** and **`mort/`** under `inst/extdata/2018/` and in factory defaults.
- Test fixtures moved from `tests/testdata/NHIS-1965-2018/` to **`tests/testdata/2018/`**.
- `shg_load_params()` still accepts legacy `smoking/` / `mortality/` layouts in downloaded zips and normalizes them to `smok/` / `mort/` in the cache.

### Race defaults

- Legacy config files may omit `RACE=` (defaults to 0).
- CSV parameter tables may omit a `RACE` column (header starts with `SEX`; all rows treated as race 0).
- `shg_run()` already defaulted omitted `race` and `sex` to 0 in config lists.

### Tooling and docs

- Add `./tools/check-docker-asan.sh` for local CRAN-faithful gcc-ASAN checks (Docker).
- README: CRAN-first install and minimal `shg_run()` quick start with bundled extdata.
- Maintainer docs no longer reference shg-cli sync as source of truth.

## 6.5.3-1.0.1

### Breaking: split parameter bundles (shg-params)

- **Removed** `params_bundle_source` and single-zip `shg_load_params(url = ...)`.
- **Required** separate smoking and mortality releases: `smok_params_source`, `mort_params_source`, and `mort_params_type` (`"acm"` or `"ocm"`; was `params_mortality`).
- `shg_load_params()` downloads/caches each zip, merges `params/` tables into engine layout `smoking/` + `mortality/`.
- Portable YAML and `getConfig()` / `getReproConfig()` use the new provenance field names.

## 6.5.3-1.0.0 (2026-05-18)

- Synced core engine from shg-cli v6.5.3.
- Windows: open bundled CSV tables in binary mode so `ftell`/`fseek` dimension scans work; strip CR/LF on all CSV lines in CPD, initiation/cessation, and mortality loaders so missing `"."` fields parse correctly with CRLF.

## 6.5.2-1.0.0 (2026-05-11)

### Bundled inputs and YAML

- **Bundled inputs:** Default factory `input_data_folder` is `system.file("extdata", "2018", package = "SmokingHistoryGenerator")` (NHIS-1965–2018 csv-partial with cohort columns **1940, 1950, 2010**). Removed transitional `inst/extdata/2016/`, NHIS-1965–2016 test fixtures, and `tests/fixtures/2016/` XML goldens; tests and docs use the 2018 tree only. Regenerate the 2018 partial from `tests/testdata/2018/csv-complete/` using **`Rscript tools/refresh-nhis-2018-csv-partial.R`**.
- **Layout:** Under each year folder, smoking tables live in `smoking/`, mortality in `mortality/`; factory defaults use relative paths (`smoking/initiation.csv`, …).
- Portable / written YAML groups `params_bundle_source`, `params_mortality`, and optional folder paths under a `params:` map; `shg_load_config` / `shg_apply_config` accept nested or flat keys.

### Reproducibility

- `getReproConfig()` / portable YAML omit `num_threads` (effective segment count and seeds define the run; thread count defaults to auto on reload).
- `getReproConfig()` exports `package_repro` as `r_package_version` only (full install metadata remains internal for fingerprint checks).
- Run bundles with `attach_run_info = TRUE` enrich `repro_config` with a nested `results` block (`content_md5`, compact `summary`) and a single `repro_digest` (engine settings plus R session). Legacy flat `results_*` / `repro_engine_md5` / `r_session_md5` keys in YAML are merged or dropped on load.
- Summaries omit sentinel `-999`; `age_at_death` is split for never vs ever death-age stats (`mean`, `sd`, `n_obs`). Top-level `ever_smokers` holds `count`, `fraction`, and integer `cpd_mode` (most common rounded CPD among ever smokers). Keys `count` (never/ever totals) and `n_obs` (rows contributing to each mean/sd) replace bare `n` (YAML 1.1 reserves `n`). Initiation and cessation means use ever smokers only; `age_at_death$ever_smokers` is only death-age statistics (not the same list as top-level `ever_smokers`).
- `shg_save_config(..., results = )` optionally writes those verification fields (including `content_md5` and compact results summary metadata when `results` is supplied).

### Configuration

- CLI sync metadata: `src/shg-cli-info.txt` (YAML map `shg-cli:` with `MostRecentTag`, `CommitHash`, `SrcHash`; listed in `.Rbuildignore` so it is not shipped in CRAN source tarballs); `python tools/shg-sync.py update-description` refreshes it from the sibling shg-cli checkout. R merges these into the `packageDescription()` list as `SHGMostRecentTag`, `SHGCommitHash`, and `SHGsrcHash` when the file is present (for example `devtools::load_all()` from a checkout). The old `RWrapperVersion` field is dropped.
- `shg_load_params()` (URLs): `shg.params.download.timeout_sec` (default 600) and `shg.params.download.connect_sec` (default 60) when httr2 is installed; clearer HTTP/network errors; HTML and non-zip responses detected before unzip.

- `shg_reset_defaults()` / `shg$reset_to_factory_defaults()` restore engine fields to the same defaults as a fresh `SHGInterface`.
- `shg_apply_config(shg, config)` resets defaults, then applies a sparse or full named list via `useConfig()`, so partial YAML/intent configs do not inherit stale instance state.
- `shg_apply_config()` with `params_bundle_source` now calls `shg_load_params()` the same way as `shg_load_config()` (clears derived paths, restores the bundle). Without a bundle, explicit `input_data_folder` / table filenames in the list are still applied.
- `shg_load_config()` now starts from factory defaults before applying the YAML bundle (via `reset_to_factory_defaults()` in the bundle applier).
- `shg_write_config_yaml(config, path)` serializes any config list: drops audit keys, and strips redundant table paths when `params_bundle_source` is present (shape-driven "portable" output).
- Config lists and YAML may use `mortality` as an alias for `params_mortality`. Normalization uses `[[` only so it does not partially match `mortality_filename`.
- **Factory defaults:** mortality file is `mortality/acm.csv`, matching `shg_load_params(..., mortality = "acm")` bundle layout.

### Simulation return value

- `shg$runSimFromFixedValues(..., attach_run_info, original_config)` and `shg$runSimFromDataFrame(..., attach_run_info, original_config)` (6-argument forms): when `attach_run_info` is `TRUE`, the return value is a list with `results`, `original_config` (sparse intent; default for fixed cohort = repeat/race/sex/cohort_year), `repro_config` (post-run `getReproConfig(FALSE)`), and `run_info` (host/software/audit).
- The 4- and 1-argument forms keep the previous behavior: a `data.frame` of simulation output (`attach_run_info = FALSE`).
- `shg_run()` / `shg$runSim()` accept `attach_run_info` (default `TRUE`; set `FALSE` for data-frame-only return).
- `shg_run()` / `shg$runSim()`: if `repeat`, `individuals`, and `N` are all omitted, `repeat` defaults to 1000.

### Note

Direct `shg$useConfig()` without `shg_apply_config()` still overlays on the current instance (legacy). Prefer `shg_apply_config()` for defaults-first semantics.
