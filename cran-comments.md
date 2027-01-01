## Submission

This is an update from 7.0.0 to 7.2.0.

- Fixes a bug: mortality for current and former smokers ignored how many cigarettes
  they smoked.
- Breaking change: cigarettes per day for each category must now be specified
  (parameter set metadata or `cpd_category_values`). There are no default values.

## R CMD check results

macOS (local), R CMD check --as-cran: Status OK.
GitHub Actions: Ubuntu, Windows (R-release and R-devel) and macOS.
gcc-ASAN (r-hub container): no memory errors.

## Reverse dependencies

There are none on CRAN.
