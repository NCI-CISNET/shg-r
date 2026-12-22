#ifndef SHG_VERSION_H
#define SHG_VERSION_H

// Simulation engine build id (legacy XML <VERSION> and get_shg_core_version()).
// Bump when engine behavior changes; not the CRAN package version (see DESCRIPTION).
#define SHG_CORE_VERSION "6.9.0"

// getConfig()/useConfig() list format. 1.1 added legacy_rng_streams; 1.0 configs
// without it load with legacy_rng_streams = TRUE. 1.2 added legacy_mortality_lookup;
// 1.0 and 1.1 configs without it load with legacy_mortality_lookup = TRUE.
#define SHG_CONFIG_VERSION "1.2"

#endif // SHG_VERSION_H

