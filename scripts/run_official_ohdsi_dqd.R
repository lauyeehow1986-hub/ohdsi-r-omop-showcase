suppressPackageStartupMessages({
  library(DataQualityDashboard)
  library(DatabaseConnector)
  library(jsonlite)
})

base_dir <- Sys.getenv("SHOWCASE_DIR", unset = Sys.getenv("SHOWCASE_DIR", unset = "."))
db_path  <- file.path(base_dir, "stage5_cdm", "showcase_omop_cdm_v54.duckdb")
s6_dir   <- file.path(base_dir, "stage6_validation")
dir.create(s6_dir, recursive = TRUE, showWarnings = FALSE)

cd <- DatabaseConnector::createConnectionDetails(
  dbms = "duckdb",
  server = db_path
)

t0 <- proc.time()[["elapsed"]]
dqd_res <- DataQualityDashboard::executeDqChecks(
  connectionDetails = cd,
  cdmDatabaseSchema = "main",
  resultsDatabaseSchema = "main",
  vocabDatabaseSchema = "main",
  cdmSourceName = "OHDSI Pure-R Synthea CDM v5.4",
  numThreads = 1L,
  sqlOnly = FALSE,
  outputFolder = s6_dir,
  outputFile = "ohdsi_dqd_results.json",
  verboseMode = FALSE,
  writeToTable = FALSE,
  cdmVersion = "5.4"
)
t1 <- proc.time()[["elapsed"]]

js <- jsonlite::read_json(file.path(s6_dir, "ohdsi_dqd_results.json"), simplifyVector = TRUE)
cr <- js$CheckResults
cr$category_clean <- ifelse(is.na(cr$category), "Unknown", cr$category)

n_total <- nrow(cr)
n_pass  <- sum(cr$passed == 1L, na.rm = TRUE)
n_fail  <- sum(cr$failed == 1L, na.rm = TRUE)
n_na    <- sum(cr$notApplicable == 1L, na.rm = TRUE)
n_err   <- sum(cr$isError == 1L, na.rm = TRUE)
n_eval  <- n_total - n_na

pct_all  <- round(100.0 * (n_pass + n_na) / n_total, 2)
pct_eval <- round(100.0 * n_pass / max(n_eval, 1L), 2)

cat(sprintf("\n=== OFFICIAL OHDSI DataQualityDashboard (v%s) ===\n", as.character(packageVersion("DataQualityDashboard"))))
cat(sprintf("Elapsed: %.2fs | Total: %d | Evaluated: %d | Passed: %d | Failed: %d | NotApplicable: %d | Errors: %d\n",
            t1 - t0, n_total, n_eval, n_pass, n_fail, n_na, n_err))
cat(sprintf("Pass Rate (Evaluated): %.2f%% (%d / %d) | Pass Rate incl. N/A: %.2f%%\n",
            pct_eval, n_pass, n_eval, pct_all))

sum_df <- data.frame(
  dqd_version = as.character(packageVersion("DataQualityDashboard")),
  cdm_version = "5.4",
  runtime_sec = round(t1 - t0, 2),
  total_checks = n_total,
  evaluated_checks = n_eval,
  passed_checks = n_pass,
  failed_checks = n_fail,
  not_applicable_checks = n_na,
  error_checks = n_err,
  pct_passed_evaluated = pct_eval,
  pct_passed_all = pct_all,
  stringsAsFactors = FALSE
)
utils::write.csv(sum_df, file.path(s6_dir, "ohdsi_dqd_summary.csv"), row.names = FALSE, na = "")

cats <- sort(unique(cr$category_clean))
by_cat <- do.call(rbind, lapply(cats, function(ct) {
  sub <- cr[cr$category_clean == ct, , drop = FALSE]
  na_c <- sum(sub$notApplicable == 1L, na.rm = TRUE)
  ev_c <- nrow(sub) - na_c
  pa_c <- sum(sub$passed == 1L, na.rm = TRUE)
  fa_c <- sum(sub$failed == 1L, na.rm = TRUE)
  er_c <- sum(sub$isError == 1L, na.rm = TRUE)
  data.frame(
    category = ct,
    total = nrow(sub),
    evaluated = ev_c,
    passed = pa_c,
    failed = fa_c,
    not_applicable = na_c,
    errors = er_c,
    pct_passed_evaluated = if (ev_c > 0L) round(100.0 * pa_c / ev_c, 2) else NA_real_,
    stringsAsFactors = FALSE
  )
}))
utils::write.csv(by_cat, file.path(s6_dir, "ohdsi_dqd_by_category.csv"), row.names = FALSE, na = "")
cat("\nBy Category:\n"); print(by_cat, row.names = FALSE)

fails <- cr[cr$failed == 1L | cr$isError == 1L, c("checkName", "cdmTableName", "cdmFieldName", "category", "context", "numViolatedRows", "pctViolatedRows", "failed", "isError", "notApplicableReason"), drop = FALSE]
utils::write.csv(fails, file.path(s6_dir, "ohdsi_dqd_failures_errors.csv"), row.names = FALSE, na = "")
if (nrow(fails) > 0L) {
  cat("\nFailed/Error Checks (up to 40):\n")
  print(utils::head(fails, 40L), row.names = FALSE)
}
