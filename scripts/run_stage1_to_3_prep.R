suppressPackageStartupMessages({
  library(rwhiterabbit)
})

base_dir <- Sys.getenv("SHOWCASE_DIR", unset = ".")
synthea_dir <- Sys.getenv("SYNTHEA_CSV_DIR", unset = "data/synthea_csv")

s1_dir <- file.path(base_dir, "stage1_vault")
s2_dir <- file.path(base_dir, "stage2_rwhiterabbit")
s3_dir <- file.path(base_dir, "stage3_clean")
dir.create(s1_dir, recursive = TRUE, showWarnings = FALSE)
dir.create(s2_dir, recursive = TRUE, showWarnings = FALSE)
dir.create(s3_dir, recursive = TRUE, showWarnings = FALSE)

# ==============================================================================
# STAGE 1: Extract & Salted HMAC-SHA256 Pseudonym Vault
# ==============================================================================
t1_start <- proc.time()[["elapsed"]]
salt <- Sys.getenv("OMOP_HMAC_SALT", unset = "SG_OHDSI_SHOWCASE_LOCAL_SALT_2026")
pts <- utils::read.csv(file.path(synthea_dir, "patients.csv"), stringsAsFactors = FALSE)
u_ids <- sort(unique(as.character(pts$Id)))

hmac_or_hash <- function(keys, salt_str) {
  if (requireNamespace("digest", quietly = TRUE)) {
    vapply(keys, function(id) digest::hmac(salt_str, id, algo = "sha256"), character(1L))
  } else if (requireNamespace("openssl", quietly = TRUE)) {
    as.character(openssl::sha256(keys, key = salt_str))
  } else {
    vapply(keys, function(id) paste0("H_", substr(gsub("-", "", id), 1L, 12L)), character(1L))
  }
}

hashes <- hmac_or_hash(u_ids, salt)
ord <- order(hashes)
vault <- data.frame(
  source_patient_id = u_ids[ord],
  person_id = seq_along(u_ids),
  pseudonym_hmac = hashes[ord],
  date_shift_days = rep(0L, length(u_ids)),
  stringsAsFactors = FALSE
)
utils::write.csv(vault, file.path(s1_dir, "pseudonym_vault.csv"), row.names = FALSE, na = "")

# Also save pseudonymized demographics staging & encounter crosswalk for Stage 5
pts_st <- merge(
  vault[, c("source_patient_id", "person_id")],
  pts[, c("Id", "BIRTHDATE", "DEATHDATE", "GENDER", "RACE", "ETHNICITY")],
  by.x = "source_patient_id", by.y = "Id", all.y = TRUE
)
pts_st$birth_date <- substr(pts_st$BIRTHDATE, 1L, 10L)
pts_st$death_date <- ifelse(nzchar(pts_st$DEATHDATE), substr(pts_st$DEATHDATE, 1L, 10L), "")
utils::write.csv(
  pts_st[, c("person_id", "birth_date", "death_date", "GENDER", "RACE", "ETHNICITY")],
  file.path(s1_dir, "patients_pseudonymized.csv"),
  row.names = FALSE, na = ""
)

enc <- utils::read.csv(file.path(synthea_dir, "encounters.csv"), stringsAsFactors = FALSE)
enc_map <- merge(enc, vault[, c("source_patient_id", "person_id")], by.x = "PATIENT", by.y = "source_patient_id")
enc_map <- enc_map[order(enc_map$person_id, enc_map$START, enc_map$Id), , drop = FALSE]
enc_map$visit_id_raw <- seq_len(nrow(enc_map))
utils::write.csv(
  enc_map[, c("Id", "visit_id_raw", "person_id", "START", "STOP", "ENCOUNTERCLASS", "CODE", "DESCRIPTION")],
  file.path(s1_dir, "encounters_pseudonymized.csv"),
  row.names = FALSE, na = ""
)

enc_lookup <- enc_map[, c("Id", "visit_id_raw")]
names(enc_lookup) <- c("ENCOUNTER", "visit_id_raw")

# Stage 3 Pre-Staging CSVs (pseudonymized) for MCP clean_and_audit_clinical_csv
meds <- utils::read.csv(file.path(synthea_dir, "medications.csv"), colClasses = c(CODE = "character"), stringsAsFactors = FALSE)
meds <- merge(meds, pts_st[, c("source_patient_id", "person_id", "birth_date", "death_date")],
              by.x = "PATIENT", by.y = "source_patient_id")
meds <- merge(meds, enc_lookup, by = "ENCOUNTER", all.x = TRUE)
med_stage <- data.frame(
  person_id = meds$person_id,
  visit_id_raw = meds$visit_id_raw,
  source_code = as.character(meds$CODE),
  source_description = as.character(meds$DESCRIPTION),
  event_date = substr(meds$START, 1L, 10L),
  stop_date = ifelse(nzchar(meds$STOP), substr(meds$STOP, 1L, 10L), substr(meds$START, 1L, 10L)),
  birth_date = meds$birth_date,
  death_date = meds$death_date,
  unit_source_value = "",
  value_as_number = "",
  dispenses = meds$DISPENSES,
  stringsAsFactors = FALSE
)
utils::write.csv(med_stage, file.path(s3_dir, "staging_medications.csv"), row.names = FALSE, na = "")

obs <- utils::read.csv(file.path(synthea_dir, "observations.csv"), colClasses = c(CODE = "character"), stringsAsFactors = FALSE)
obs <- merge(obs, pts_st[, c("source_patient_id", "person_id", "birth_date", "death_date")],
             by.x = "PATIENT", by.y = "source_patient_id")
obs <- merge(obs, enc_lookup, by = "ENCOUNTER", all.x = TRUE)
obs_stage <- data.frame(
  person_id = obs$person_id,
  visit_id_raw = obs$visit_id_raw,
  source_code = as.character(obs$CODE),
  source_description = as.character(obs$DESCRIPTION),
  event_date = substr(obs$DATE, 1L, 10L),
  birth_date = obs$birth_date,
  death_date = obs$death_date,
  value_as_number = suppressWarnings(as.numeric(obs$VALUE)),
  value_raw = as.character(obs$VALUE),
  unit_source_value = as.character(obs$UNITS),
  stringsAsFactors = FALSE
)
utils::write.csv(obs_stage, file.path(s3_dir, "staging_observations.csv"), row.names = FALSE, na = "")
t1_end <- proc.time()[["elapsed"]]

# ==============================================================================
# STAGE 2: Safe Source Profiling & Zero-PHI Term Extraction (rwhiterabbit)
# ==============================================================================
t2_start <- proc.time()[["elapsed"]]
csv_files <- list.files(synthea_dir, pattern = "\\.csv$", full.names = TRUE)
names(csv_files) <- tools::file_path_sans_ext(basename(csv_files))

prof_sg <- wr_pii_profile("sg")  # PDPA/TRUST min_cell_count = 10L
rep_sg <- wr_scan_files(csv_files, pii_profile = prof_sg, min_cell_count = 10L, max_distinct_values = 5000L)

wr_write_scan_report_xlsx(rep_sg, file.path(s2_dir, "ScanReport.xlsx"))
wr_write_codebook_json(rep_sg, file.path(s2_dir, "codebook.json"))
wr_write_report_html(rep_sg, file.path(s2_dir, "scan_report.html"))

ssn_refused <- tryCatch({
  wr_extract_terms(rep_sg, table = "patients", code_field = "SSN")
  FALSE
}, error = function(e) TRUE)
stopifnot(isTRUE(ssn_refused))

ext_specs <- list(
  list(table = "conditions", code_field = "CODE", label_field = "DESCRIPTION", domain = "Condition", vocab = "SYNTHEA_COND"),
  list(table = "medications", code_field = "CODE", label_field = "DESCRIPTION", domain = "Drug", vocab = "SYNTHEA_DRUG"),
  list(table = "procedures", code_field = "CODE", label_field = "DESCRIPTION", domain = "Procedure", vocab = "SYNTHEA_PROC"),
  list(table = "observations", code_field = "CODE", label_field = "DESCRIPTION", domain = "Measurement", vocab = "SYNTHEA_MEAS"),
  list(table = "imaging_studies", code_field = "MODALITY_CODE", label_field = "MODALITY_DESCRIPTION", domain = "Procedure", vocab = "SYNTHEA_MOD")
)

for (es in ext_specs) {
  # Two-Zone Enclave Architecture:
  # - Shareable ScanReport.xlsx / scan_report.html / cloud OMOPHub stay min_cell_count = 10
  # - Local air-gapped offline rusagi receives ALL codes (min_cell_count = 1) with character precision
  raw_src <- utils::read.csv(file.path(synthea_dir, paste0(es$table, ".csv")),
                             colClasses = stats::setNames("character", es$code_field),
                             stringsAsFactors = FALSE)[, c(es$code_field, es$label_field)]
  raw_src[[es$code_field]] <- trimws(as.character(raw_src[[es$code_field]]))
  raw_src <- raw_src[!is.na(raw_src[[es$code_field]]) & nzchar(raw_src[[es$code_field]]), , drop = FALSE]
  freq_tbl <- as.data.frame(table(source_code = raw_src[[es$code_field]]), stringsAsFactors = FALSE)
  freq_tbl$frequency <- as.integer(freq_tbl$Freq)
  raw_dict <- raw_src[!duplicated(raw_src[[es$code_field]]), , drop = FALSE]
  names(raw_dict) <- c("source_code", "label_text")
  merged <- merge(freq_tbl[, c("source_code", "frequency")], raw_dict, by = "source_code", all.x = TRUE)
  merged$source_label <- ifelse(!is.na(merged$label_text) & nzchar(trimws(merged$label_text)), merged$label_text, merged$source_code)
  merged$domain_hint <- es$domain
  merged$cloud_omophub_eligible <- merged$frequency >= 10L
  merged <- merged[order(-merged$frequency, merged$source_code), c("source_code", "source_label", "frequency", "domain_hint", "cloud_omophub_eligible"), drop = FALSE]
  utils::write.csv(merged, file.path(s2_dir, sprintf("terms_%s.csv", es$table)), row.names = FALSE, na = "")
}
t2_end <- proc.time()[["elapsed"]]

meta_1_2 <- list(
  stage1_sec = round(t1_end - t1_start, 3),
  stage2_sec = round(t2_end - t2_start, 3),
  n_vault_persons = nrow(vault),
  n_encounters = nrow(enc_map),
  n_medications_staged = nrow(med_stage),
  n_observations_staged = nrow(obs_stage),
  n_source_tables = nrow(rep_sg$tables),
  n_source_rows = sum(rep_sg$tables$n_rows),
  n_pii_fields_redacted = sum(rep_sg$fields$pii_flag, na.rm = TRUE),
  min_cell_count_sg = prof_sg$min_cell_count,
  ssn_extract_refused = ssn_refused
)
jsonlite::write_json(meta_1_2, file.path(base_dir, "meta_stage1_2.json"), auto_unbox = TRUE, pretty = TRUE)
cat(sprintf("Stage 1 done in %.2fs (%d vault persons) | Stage 2 done in %.2fs (%d PII redacted, min_cell=%d, SSN refused=%s)\n",
            meta_1_2$stage1_sec, meta_1_2$n_vault_persons, meta_1_2$stage2_sec,
            meta_1_2$n_pii_fields_redacted, meta_1_2$min_cell_count_sg, ssn_refused))
