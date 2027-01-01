#define STRICT_R_HEADERS
#include <Rcpp.h>
#include "smoking_sim.h"
using namespace std;

// Note that the CLI SHG version might specify default paths differently
#define R_DEFAULT_DATA_DIR "./extdata/"
#define R_INITIATION_DATA_FILE "smok/initiation.csv"
#define R_CESSATION_DATA_FILE "smok/cessation.csv"
#define R_ACM_DATA_FILE "mort/acm.csv"
#define R_OTHER_COD_DATA_FILE "mort/ocm-excl-lung-cancer.csv"
#define R_CPD_DATA_FILE "smok/cpd.csv"

std::string find_default_data_path() {
    Rcpp::Environment base("package:base");
    Rcpp::Function sys_file = base["system.file"];
    Rcpp::StringVector path = "";
    std::string default_data_path = R_DEFAULT_DATA_DIR;

    // Depending on local testing environment or installed package environment, the path to the default data will vary
    // TODO: review
 
    // Installed layout: inst/extdata/2018/{smok,mort}/ -> .../extdata/2018/ (default bundle)
    path = sys_file("extdata", "2018", Rcpp::_["package"] = "SmokingHistoryGenerator");
    default_data_path = Rcpp::as<std::string>(path);

    if (default_data_path.length() == 0) {
        // pkgload::load_all() / devtools sometimes resolves inst/ before install
        path = sys_file("inst", "extdata", "2018", Rcpp::_["package"] = "SmokingHistoryGenerator");
        default_data_path = Rcpp::as<std::string>(path);
    }
    if (default_data_path.length() == 0) {
        // Pre-2018 split: tables under extdata/smoking/... (no year subfolder)
        path = sys_file("extdata", Rcpp::_["package"] = "SmokingHistoryGenerator");
        default_data_path = Rcpp::as<std::string>(path);
    }
    if (default_data_path.length() == 0) {
        path = sys_file("inst", "extdata", Rcpp::_["package"] = "SmokingHistoryGenerator");
        default_data_path = Rcpp::as<std::string>(path);
    }
    if (default_data_path.length() == 0) {
        // Older installs may still have inputs/default
        path = sys_file("inputs", "default", Rcpp::_["package"] = "SmokingHistoryGenerator");
        default_data_path = Rcpp::as<std::string>(path);
    }
    if (default_data_path.length() == 0) {
        default_data_path = R_DEFAULT_DATA_DIR;
    }

    return default_data_path;
}

// cpd_format = "runs": one segment's CPD runs (a run is consecutive ages in one CPD category).
// Filled by a worker thread; the main thread concatenates segments in order.
struct CpdRunsBuffer {
    std::vector<int> person;      // 1-based row in the people data frame
    std::vector<int> start_age;
    std::vector<int> end_age;     // inclusive
    std::vector<int> category;    // 1, 2, ...: CPD category
};

class SHGInterface {
public:
    SHGInterface();
    SHGInterface(Rcpp::List config);
    ~SHGInterface();
    // Owns references to cached input tables; copying would release them twice.
    SHGInterface(const SHGInterface&) = delete;
    SHGInterface& operator=(const SHGInterface&) = delete;
    // Function to run simulations in parallel and combine results
    bool isValidDataFrame(Rcpp::DataFrame& dfPopulation);
    Rcpp::RObject runSimFromFixedValues(int repeat, short wRace, short wSex, short wYearBirth);
    Rcpp::RObject runSimFromFixedValues(int repeat, short wRace, short wSex, short wYearBirth,
                                       std::string output_file_path);
    Rcpp::RObject runSimFromFixedValues(int repeat, short wRace, short wSex, short wYearBirth,
                                       bool attach_run_info,
                                       Rcpp::Nullable<Rcpp::List> original_config);
    Rcpp::RObject runSimFromFixedValues(int repeat, short wRace, short wSex, short wYearBirth,
                                       bool attach_run_info,
                                       Rcpp::Nullable<Rcpp::List> original_config,
                                       std::string output_file_path);
    Rcpp::RObject runSimFromDataFrame(Rcpp::DataFrame dfPopulation);
    Rcpp::RObject runSimFromDataFrame(Rcpp::DataFrame dfPopulation,
                                      std::string output_file_path);
    Rcpp::RObject runSimFromDataFrame(Rcpp::DataFrame dfPopulation,
                                      bool attach_run_info,
                                      std::string output_file_path);
    Rcpp::RObject runSimFromDataFrame(Rcpp::DataFrame dfPopulation,
                                      bool attach_run_info,
                                      Rcpp::Nullable<Rcpp::List> original_config);
    Rcpp::RObject runSimFromDataFrame(Rcpp::DataFrame dfPopulation,
                                      bool attach_run_info,
                                      Rcpp::Nullable<Rcpp::List> original_config,
                                      std::string output_file_path);

    string input_data_folder = find_default_data_path();
    string initiation_filename = R_INITIATION_DATA_FILE;
    string cessation_filename = R_CESSATION_DATA_FILE;
    string mortality_filename_ = R_ACM_DATA_FILE;
    string cpd_filename = R_CPD_DATA_FILE;
    /** Last load_params() smoking zip URL or path (R package only; empty if unset). */
    string smok_params_source_ = "";
    /** Last load_params() mortality zip URL or path (empty if unset). */
    string mort_params_source_ = "";
    /** Last load_params() mortality table: "acm" or "ocm" (empty if unset). */
    string mort_params_type_ = "";
    int immediate_cessation_year = 0;

    bool fileExists(const char* filename);
    Smoking_Simulator* loadSimulator();
    // Installs the configured RNG on qSimulator and positions it for segmentNumber.
    // Returns the per-person strategy (call beginPerson(k) before each person) or nullptr.
    RNG_Strategy* setupRNGStrategy(Smoking_Simulator* qSimulator, int segmentNumber);

    int number_of_segments = -1;  // -1 = auto-calculate when multi-threaded
    int num_threads = -1;         // -1 = auto (all cores), 1 = single-threaded, N = N threads
    string rng_strategy = "RngStream";
    // RngStream only: true = pre-7.1 shared per-segment streams with oversampling;
    // false = per-person substreams (common random numbers).
    bool legacy_rng_streams = false;
    // true = pre-6.9.0 smoker mortality lookup (CS_CAT1 at age + 1 for every smoker).
    bool legacy_mortality_lookup = false;
    // Cigarettes per day for each CPD category, used only by the former-smoker Burns formula.
    // Empty = taken from the parameter set's metadata.yml (required then; see R/cpd_values.R).
    vector<double> cpd_category_values;
    vector<double> run_cpd_values; // the values the current run uses
    string cpd_format = "sparse"; // "none", "sparse" (default), "legacy" (age (value) pairs), "runs" (category runs)
    string output_file = "";      // Empty = return DataFrame; set path = write to disk like CLI
    
    // Seed storage for RNG strategies (store MT seeds as double for exact R round-trip on all platforms).
    vector<double> mt_seeds;  // 4 seeds for MersenneTwister (initiation, cessation, life table, individual)
    vector<unsigned long> rngstream_seed;  // 6-element seed array for RngStream
    double xoshiro_seed = 12345;  // Xoshiro256 seed: whole number in [0, 2^53)
    // Effective runtime settings captured from the most recent simulation call.
    bool has_effective_runtime_config_ = false;
    int last_effective_number_of_segments_ = -1;
    int last_effective_num_threads_ = -1;
    // Last inferred single-cohort simulation context (if available).
    bool has_last_cohort_year_ = false;
    int last_cohort_year_ = 0;
    // Last runSimFromFixedValues request (if available).
    bool has_last_fixed_run_ = false;
    int last_fixed_repeat_ = 0;
    short last_fixed_race_ = 0;
    short last_fixed_sex_ = 0;
    /** runSimFromFixedValues sets this true immediately before delegating to runSimFromDataFrame. */
    bool next_dataframe_call_is_fixed_cohort_ = false;
    bool last_completed_sim_was_fixed_cohort_ = false;

    bool last_completed_sim_was_fixed_cohort() const { return last_completed_sim_was_fixed_cohort_; }

    // Getters and Setters
    int get_number_of_segments() {return number_of_segments;};
    void set_number_of_segments(int n);

    int get_num_threads() {return num_threads;};
    void set_num_threads(int n);

    string get_rng_strategy() {return rng_strategy;};
    void set_rng_strategy(string strategy);

    bool get_legacy_rng_streams() {return legacy_rng_streams;};
    void set_legacy_rng_streams(bool v);

    bool get_legacy_mortality_lookup() {return legacy_mortality_lookup;};
    void set_legacy_mortality_lookup(bool v) {legacy_mortality_lookup = v;};

    Rcpp::NumericVector get_cpd_category_values();
    void set_cpd_category_values(Rcpp::NumericVector values);

    string get_cpd_format() {return cpd_format;};
    void set_cpd_format(string format);
    
    string get_output_file() {return output_file;};
    void set_output_file(string path) {output_file = path;};

    string get_input_data_folder() {return input_data_folder;};
    void set_input_data_folder(string folder) {input_data_folder = folder;};

    string get_initiation_filename() {return initiation_filename;};
    void set_initiation_filename(string filename) { initiation_filename = filename;};

    string get_cessation_filename() {return cessation_filename;};
    void set_cessation_filename(string filename) {cessation_filename = filename;};

    string get_mortality_filename() {return mortality_filename_;};
    void set_mortality_filename(string filename) {mortality_filename_ = filename;};

    string get_smok_params_source() { return smok_params_source_; };
    void set_smok_params_source(string s) { smok_params_source_ = s; };
    string get_mort_params_source() { return mort_params_source_; };
    void set_mort_params_source(string s) { mort_params_source_ = s; };
    string get_mort_params_type() { return mort_params_type_; };
    void set_mort_params_type(string s) { mort_params_type_ = s; };

    /** Root directory for load_params() zip cache (R tools::R_user_dir); read-only from R. */
    std::string get_params_cache_dir();

    string get_cpd_filename() { return cpd_filename;};
    void set_cpd_filename(string filename) {cpd_filename = filename;};

    int get_immediate_cessation_year() {return immediate_cessation_year;};
    void set_immediate_cessation_year(int n) {immediate_cessation_year = n;};

    Rcpp::NumericVector get_mt_seeds();
    void set_mt_seeds(Rcpp::NumericVector seeds);

    Rcpp::NumericVector get_rngstream_seed();
    void set_rngstream_seed(Rcpp::NumericVector seed);

    double get_xoshiro_seed() {return xoshiro_seed;};
    void set_xoshiro_seed(double seed);

    Rcpp::NumericVector get_current_seeds();
    void reset_seeds_to_defaults();
    Rcpp::NumericVector get_rng_state_fingerprint();
    
    // Data shape info (populated after data is loaded)
    Rcpp::List get_data_shape();
    
    // Data shape storage (updated when simulator loads data)
    int last_num_races = 0;
    int last_num_sexes = 0;
    int last_num_cohorts = 0;
    int last_min_init_age = 0;
    int last_max_init_age = 0;
    int last_min_cess_age = 0;
    int last_max_cess_age = 0;
    long last_cpd_min_age = 0;
    long last_cpd_max_age = 0;
    int last_num_intensity_grps = 0;
    int last_first_cohort_start = 0;
    int last_first_cohort_end = 0;
    int last_last_cohort_start = 0;
    int last_last_cohort_end = 0;

    void runSimSegment(int repeat, 
                       vector<short>& wRaces,
                       vector<short>& wSexes,
                       vector<short>& wYearBirths,
                       vector<short>& initiationAge,
                       vector<short>& cessationAge,
                       vector<short>& ageAtDeath,
                       vector<string>& cpdString,
                       CpdRunsBuffer* cpdRuns,
                       int offset,
                       SmokingSimulatorSharedData* pSharedData);


    // File output mode - writes directly to disk like CLI (DRY: reuses WriteAsData)
    void runSimSegmentToFile(int repeat,
                             vector<short>& wRaces,
                             vector<short>& wSexes,
                             vector<short>& wYearBirths,
                             int offset,
                             const string& tempFilePath,
                             SmokingSimulatorSharedData* pSharedData,
                             int segmentNumber);
    void assembleSegmentFiles(const vector<string>& tempFiles, const string& outputFile,
                               int repeat, int race, int sex, int yob,
                               int effectiveSegments, bool bMultiThreaded, bool bAutoSegments);

    void LegacyRunWebVersion(const char *sInputFileName);

    // Configuration management
    Rcpp::List getConfig(bool debug);
    Rcpp::List getConfig();  // Wrapper without debug parameter (defaults to false)
    Rcpp::List getReproConfig(bool debug);
    Rcpp::List getReproConfig();  // Wrapper without debug parameter (defaults to false)
    void useConfig(Rcpp::List config);
    void reset_to_factory_defaults();
    std::string get_shg_core_version() const;
    Rcpp::List buildConfig(bool debug, bool use_effective_runtime, bool require_effective_runtime);

private:
    // Tables loaded by runSimFromFixedValues (to validate the request) and handed to the
    // runSimFromDataFrame call it makes, so the input files are parsed once per run.
    SmokingSimulatorSharedData* preloaded_shared_data_ = nullptr;

    // Input tables from the last load, kept between calls. They are reused while the four
    // input paths and each file's size and modification time stay the same.
    SmokingSimulatorSharedData* cached_shared_data_ = nullptr;
    std::string cached_shared_key_;
    // Returns the tables for the current input files (one reference, owned by the caller):
    // the cached ones when the files are unchanged, otherwise freshly loaded.
    SmokingSimulatorSharedData* acquireSharedData();

    Rcpp::RObject finalizeSimOutput(Rcpp::RObject results,
                                    bool attach_run_info,
                                    const Rcpp::List& original_config);
};


