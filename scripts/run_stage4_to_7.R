suppressPackageStartupMessages({
  library(rwhiterabbit)
  library(rusagi)
  library(rrabbit)
  library(DBI)
  library(duckdb)
})

base_dir <- Sys.getenv("SHOWCASE_DIR", unset = ".")
synthea_dir <- Sys.getenv("SYNTHEA_CSV_DIR", unset = "data/synthea_csv")
vocab_dir <- Sys.getenv("EUNOMIA_VOCAB_DIR", unset = "data/eunomia_vocab")

s1_dir <- file.path(base_dir, "stage1_vault")
s2_dir <- file.path(base_dir, "stage2_rwhiterabbit")
s3_dir <- file.path(base_dir, "stage3_clean")
s4_dir <- file.path(base_dir, "stage4_rusagi")
s5_dir <- file.path(base_dir, "stage5_cdm")
s6_dir <- file.path(base_dir, "stage6_validation")
s7_dir <- file.path(base_dir, "stage7_cohorts")
for (d in c(s4_dir, s5_dir, file.path(s5_dir, "staging_clean"), s6_dir, s7_dir)) {
  dir.create(d, recursive = TRUE, showWarnings = FALSE)
}

# ==============================================================================
# STAGE 4: rusagi Eunomia Automap, SG Normalization & Zero-PHI Guard
# ==============================================================================
t4_start <- proc.time()[["elapsed"]]
idx_path <- file.path(s4_dir, "eunomia_vocab.duckdb")
if (file.exists(idx_path)) unlink(idx_path)
idx <- usg_build_index(vocab_dir, index_path = idx_path, overwrite = TRUE)
prof_sg <- usg_match_profile("sg", strip_dosage_noise = TRUE)

term_files <- list(
  SYNTHEA_COND = "terms_conditions.csv",
  SYNTHEA_DRUG = "terms_medications.csv",
  SYNTHEA_PROC = "terms_procedures.csv",
  SYNTHEA_MEAS = "terms_observations.csv",
  SYNTHEA_MOD  = "terms_imaging_studies.csv"
)

stcm_parts <- list()
drift_parts <- list()
domain_map_stats <- list()

for (sv in names(term_files)) {
  tf <- utils::read.csv(file.path(s2_dir, term_files[[sv]]), colClasses = c(source_code = "character"), stringsAsFactors = FALSE)
  res <- usg_map_terms(tf, index = idx, profile = prof_sg, top_k = 5L)
  mdf <- res$mappings
  app_codes <- mdf$source_code[!is.na(mdf$concept_id) & mdf$concept_id > 0 & mdf$match_score >= 0.70]
  if (length(app_codes) > 0L) {
    res <- usg_review_mappings(res, source_codes = app_codes, action = "approve",
                               reviewer = "clinician_sg_hitl", comment = "Approved in 8-stage showcase")
  }
  stcm_parts[[sv]] <- usg_write_stcm(res, source_vocabulary_id = sv, approved_only = TRUE)
  if (sv == "SYNTHEA_COND") {
    usg_write_sssom(res, file.path(s4_dir, "synthea_conditions.sssom.tsv"))
    usg_write_usagi_csv(res, file.path(s4_dir, "synthea_conditions_usagi.csv"))
  }
  dr <- usg_check_drift(res, idx)
  drift_parts[[sv]] <- dr$summary
  domain_map_stats[[sv]] <- data.frame(
    source_vocabulary_id = sv,
    terms_extracted = nrow(mdf),
    approved_mapped = length(app_codes),
    pct_mapped = round(100.0 * length(app_codes) / max(nrow(mdf), 1L), 1),
    drift_ok = dr$summary$ok,
    stringsAsFactors = FALSE
  )
}

# Explicit SG / Commonwealth / NRIC Zero-PHI showcase check
sg_probe <- data.frame(
  source_code = c("SG1", "SG2", "SG3", "SG4", "SG5", "S1234567A"),
  source_label = c("HTN", "T2DM", "Paracetamol 500mg", "Salbutamol", "Haemoglobin A1c", "Essential hypertension"),
  domain_hint = c("Condition", "Condition", "Drug", "Drug", "Measurement", ""),
  stringsAsFactors = FALSE
)
sg_res <- usg_map_terms(sg_probe, index = idx, profile = prof_sg)
stopifnot(identical(sum(sg_res$mappings$phi_flag), 1L),
          identical(sg_res$mappings$mapping_status[sg_res$mappings$source_code == "S1234567A"], "PHI_BLOCKED"))
sg_res <- usg_review_mappings(sg_res, source_codes = c("SG1", "SG2", "SG3", "SG4", "SG5"),
                              action = "approve", reviewer = "clinician_sg_hitl")
usg_write_sssom(sg_res, file.path(s4_dir, "sg_probe.sssom.tsv"))
sg_sssom_lines <- paste(readLines(file.path(s4_dir, "sg_probe.sssom.tsv"), warn = FALSE), collapse = "\n")
stopifnot(!grepl("S1234567A", sg_sssom_lines, fixed = TRUE))

usg_close_index(idx)
stcm_all <- do.call(rbind, stcm_parts)
rownames(stcm_all) <- NULL

# Hybrid Tier-3 OMOPHub MCP escalation + Clinician HITL overrides (zero PHI: only de-identified source codes/labels)
omophub_path <- file.path(s4_dir, "omophub_tier3_resolutions.csv")
omophub_df <- data.frame()
omophub_resolved <- data.frame()
if (file.exists(omophub_path)) {
  omophub_df <- utils::read.csv(omophub_path, colClasses = c(source_code = "character"), stringsAsFactors = FALSE)
  # Remove any offline rows superseded or explicitly rejected by Tier-3 / Clinician HITL review
  override_keys <- paste(omophub_df$source_vocabulary_id, omophub_df$source_code, sep = "||")
  stcm_keys <- paste(stcm_all$source_vocabulary_id, stcm_all$source_code, sep = "||")
  stcm_all <- stcm_all[!(stcm_keys %in% override_keys), , drop = FALSE]

  omophub_resolved <- omophub_df[
    omophub_df$omophub_status == "RESOLVED" &
      !is.na(omophub_df$target_concept_id) &
      as.integer(omophub_df$target_concept_id) > 0L,
    ,
    drop = FALSE
  ]
  if (nrow(omophub_resolved) > 0L) {
    stcm_omophub <- data.frame(
      source_code = as.character(omophub_resolved$source_code),
      source_concept_id = 0L,
      source_vocabulary_id = as.character(omophub_resolved$source_vocabulary_id),
      source_code_description = as.character(omophub_resolved$source_code_description),
      target_concept_id = as.integer(omophub_resolved$target_concept_id),
      target_vocabulary_id = as.character(omophub_resolved$target_vocabulary_id),
      valid_start_date = "1970-01-01",
      valid_end_date = "2099-12-31",
      invalid_reason = "",
      stringsAsFactors = FALSE
    )
    stcm_all <- rbind(stcm_all, stcm_omophub)
    rownames(stcm_all) <- NULL
  }
}

domain_map_offline <- do.call(rbind, domain_map_stats)
rownames(domain_map_offline) <- NULL
domain_map_hybrid <- do.call(rbind, lapply(seq_len(nrow(domain_map_offline)), function(i) {
  sv <- domain_map_offline$source_vocabulary_id[[i]]
  n_tot <- domain_map_offline$terms_extracted[[i]]
  n_off <- domain_map_offline$approved_mapped[[i]]
  n_all_sv <- sum(stcm_all$source_vocabulary_id == sv)
  n_tier3 <- if (nrow(omophub_resolved) > 0L) sum(omophub_resolved$source_vocabulary_id == sv) else 0L
  data.frame(
    source_vocabulary_id = sv,
    terms_extracted = n_tot,
    offline_rusagi_mapped = n_off,
    omophub_tier3_resolved = n_tier3,
    total_mapped = n_all_sv,
    pct_offline = domain_map_offline$pct_mapped[[i]],
    pct_hybrid = round(100.0 * n_all_sv / max(n_tot, 1L), 1),
    drift_ok = domain_map_offline$drift_ok[[i]],
    stringsAsFactors = FALSE
  )
}))

stcm_path <- file.path(s4_dir, "source_to_concept_map.csv")
utils::write.csv(stcm_all, stcm_path, row.names = FALSE, na = "")
t4_end <- proc.time()[["elapsed"]]

# ==============================================================================
# STAGE 5: Visit Stitching (24h collapse), rrabbit ETL Compile, CDM v5.4 Load,
#          and /sg-omop-cdm-harmonizer Assertion & HIB SHI Enclave Layer
# ==============================================================================
t5_start <- proc.time()[["elapsed"]]
vault <- utils::read.csv(file.path(s1_dir, "pseudonym_vault.csv"), stringsAsFactors = FALSE)
pts_clean <- utils::read.csv(file.path(s1_dir, "patients_pseudonymized.csv"), stringsAsFactors = FALSE)
enc_raw <- utils::read.csv(file.path(s1_dir, "encounters_pseudonymized.csv"), stringsAsFactors = FALSE)

# Parse ISO timestamps cleanly in UTC for 24-hour visit stitching
enc_raw$start_ts <- as.POSIXct(gsub("T|Z", " ", enc_raw$START), tz = "UTC")
enc_raw$stop_ts  <- as.POSIXct(gsub("T|Z", " ", ifelse(nzchar(enc_raw$STOP), enc_raw$STOP, enc_raw$START)), tz = "UTC")
enc_raw$stop_ts[is.na(enc_raw$stop_ts)] <- enc_raw$start_ts[is.na(enc_raw$stop_ts)]
enc_raw <- enc_raw[order(enc_raw$person_id, enc_raw$start_ts, enc_raw$stop_ts, enc_raw$visit_id_raw), , drop = FALSE]

n_enc <- nrow(enc_raw)
prev_p <- c(NA_integer_, enc_raw$person_id[-n_enc])
prev_end <- c(as.POSIXct(NA, origin = "1970-01-01", tz = "UTC"), enc_raw$stop_ts[-n_enc])
gap_hrs <- as.numeric(difftime(enc_raw$start_ts, prev_end, units = "hours"))
new_vis <- is.na(prev_p) | (enc_raw$person_id != prev_p) | is.na(gap_hrs) | (gap_hrs > 24.0)
enc_raw$stitched_visit_id <- cumsum(new_vis)

# Summarize stitched visit_occurrence
vis_agg <- stats::aggregate(
  cbind(start_epoch = as.numeric(enc_raw$start_ts),
        stop_epoch = as.numeric(enc_raw$stop_ts)) ~ stitched_visit_id + person_id,
  data = enc_raw,
  FUN = function(x) c(min(x), max(x))
)
cls_agg <- tapply(tolower(enc_raw$ENCOUNTERCLASS), enc_raw$stitched_visit_id, function(v) {
  if (any(v == "inpatient")) "inpatient" else if (any(v == "emergency")) "emergency" else v[[1L]]
})
stitched_visits <- data.frame(
  visit_occurrence_id = vis_agg$stitched_visit_id,
  person_id = vis_agg$person_id,
  visit_class = unname(cls_agg[as.character(vis_agg$stitched_visit_id)]),
  visit_start_date = format(as.POSIXct(vis_agg$start_epoch[, 1L], origin = "1970-01-01", tz = "UTC"), "%Y-%m-%d"),
  visit_end_date = format(as.POSIXct(vis_agg$stop_epoch[, 2L], origin = "1970-01-01", tz = "UTC"), "%Y-%m-%d"),
  stringsAsFactors = FALSE
)

visit_detail_df <- data.frame(
  visit_detail_id = enc_raw$visit_id_raw,
  person_id = enc_raw$person_id,
  visit_detail_concept_id = ifelse(tolower(enc_raw$ENCOUNTERCLASS) == "inpatient", 9201L,
                                   ifelse(tolower(enc_raw$ENCOUNTERCLASS) == "emergency", 9203L, 9202L)),
  visit_detail_start_date = substr(enc_raw$START, 1L, 10L),
  visit_detail_end_date = ifelse(nzchar(enc_raw$STOP), substr(enc_raw$STOP, 1L, 10L), substr(enc_raw$START, 1L, 10L)),
  visit_detail_type_concept_id = 32817L,
  visit_detail_source_value = enc_raw$ENCOUNTERCLASS,
  visit_occurrence_id = enc_raw$stitched_visit_id,
  stringsAsFactors = FALSE
)

# Pseudonymized staging tables referencing ONLY person_id & stitched visit_occurrence_id
enc_xwalk <- enc_raw[, c("Id", "stitched_visit_id")]
names(enc_xwalk) <- c("ENCOUNTER", "visit_occurrence_id")
raw_to_stitched <- enc_raw[, c("visit_id_raw", "stitched_visit_id")]
names(raw_to_stitched) <- c("visit_id_raw", "visit_occurrence_id")

v_lookup <- vault[, c("source_patient_id", "person_id")]

cond_raw <- utils::read.csv(file.path(synthea_dir, "conditions.csv"), colClasses = c(CODE = "character"), stringsAsFactors = FALSE)
cond_raw <- merge(cond_raw, v_lookup, by.x = "PATIENT", by.y = "source_patient_id")
cond_raw <- merge(cond_raw, enc_xwalk, by = "ENCOUNTER", all.x = TRUE)
cond_clean <- data.frame(
  person_id = cond_raw$person_id,
  visit_occurrence_id = cond_raw$visit_occurrence_id,
  dx_code = as.character(cond_raw$CODE),
  start_date = substr(cond_raw$START, 1L, 10L),
  end_date = ifelse(nzchar(cond_raw$STOP), substr(cond_raw$STOP, 1L, 10L), ""),
  stringsAsFactors = FALSE
)

proc_raw <- utils::read.csv(file.path(synthea_dir, "procedures.csv"), colClasses = c(CODE = "character"), stringsAsFactors = FALSE)
proc_raw <- merge(proc_raw, v_lookup, by.x = "PATIENT", by.y = "source_patient_id")
proc_raw <- merge(proc_raw, enc_xwalk, by = "ENCOUNTER", all.x = TRUE)
proc_clean <- data.frame(
  person_id = proc_raw$person_id,
  visit_occurrence_id = proc_raw$visit_occurrence_id,
  proc_code = as.character(proc_raw$CODE),
  proc_date = substr(proc_raw$DATE, 1L, 10L),
  stringsAsFactors = FALSE
)

img_raw <- utils::read.csv(file.path(synthea_dir, "imaging_studies.csv"), colClasses = c(MODALITY_CODE = "character"), stringsAsFactors = FALSE)
img_raw <- merge(img_raw, v_lookup, by.x = "PATIENT", by.y = "source_patient_id")
img_raw <- merge(img_raw, enc_xwalk, by = "ENCOUNTER", all.x = TRUE)
img_clean <- data.frame(
  image_occurrence_id = seq_len(nrow(img_raw)),
  person_id = img_raw$person_id,
  visit_occurrence_id = img_raw$visit_occurrence_id,
  modality_code = as.character(img_raw$MODALITY_CODE),
  image_date = substr(img_raw$DATE, 1L, 10L),
  study_uid = as.character(img_raw$Id),
  stringsAsFactors = FALSE
)

# Attach stitched visit_occurrence_id to Stage 3 MCP-cleaned drug & measurement CSVs
med_mcp <- utils::read.csv(file.path(s3_dir, "staging_medications_clean.csv"), colClasses = c(source_code = "character"), stringsAsFactors = FALSE)
med_mcp <- merge(med_mcp, raw_to_stitched, by = "visit_id_raw", all.x = TRUE)
med_clean <- data.frame(
  person_id = med_mcp$person_id,
  visit_occurrence_id = med_mcp$visit_occurrence_id,
  rx_code = as.character(med_mcp$source_code),
  start_date = med_mcp$event_date,
  stop_date = med_mcp$stop_date,
  stringsAsFactors = FALSE
)

obs_mcp <- utils::read.csv(file.path(s3_dir, "staging_observations_clean.csv"), colClasses = c(source_code = "character"), stringsAsFactors = FALSE)
obs_mcp <- merge(obs_mcp, raw_to_stitched, by = "visit_id_raw", all.x = TRUE)
obs_clean <- data.frame(
  person_id = obs_mcp$person_id,
  visit_occurrence_id = obs_mcp$visit_occurrence_id,
  meas_code = as.character(obs_mcp$source_code),
  meas_date = obs_mcp$event_date,
  value_as_number = obs_mcp$value_as_number,
  value_raw = obs_mcp$value_raw,
  unit_source_value = ifelse(nzchar(obs_mcp$ucum_unit_standardized) & !is.na(obs_mcp$ucum_unit_standardized),
                             obs_mcp$ucum_unit_standardized, obs_mcp$unit_source_value),
  unit_concept_id = suppressWarnings(as.integer(obs_mcp$unit_concept_id)),
  stringsAsFactors = FALSE
)

stg_dir <- file.path(s5_dir, "staging_clean")
utils::write.csv(pts_clean, file.path(stg_dir, "patients_clean.csv"), row.names = FALSE, na = "")
utils::write.csv(stitched_visits, file.path(stg_dir, "stitched_visits.csv"), row.names = FALSE, na = "")
utils::write.csv(cond_clean, file.path(stg_dir, "conditions_clean.csv"), row.names = FALSE, na = "")
utils::write.csv(med_clean, file.path(stg_dir, "medications_clean.csv"), row.names = FALSE, na = "")
utils::write.csv(proc_clean, file.path(stg_dir, "procedures_clean.csv"), row.names = FALSE, na = "")
utils::write.csv(obs_clean, file.path(stg_dir, "observations_clean.csv"), row.names = FALSE, na = "")
utils::write.csv(img_clean, file.path(stg_dir, "imaging_clean.csv"), row.names = FALSE, na = "")

# Build rrabbit declarative spec over clean pseudonymized staging tables
clean_scan_src <- rwhiterabbit::wr_scan_data(list(
  patients_clean = pts_clean,
  stitched_visits = stitched_visits,
  conditions_clean = cond_clean,
  medications_clean = med_clean,
  procedures_clean = proc_clean,
  observations_clean = obs_clean,
  imaging_clean = img_clean
))
# Write temporary codebook from clean scan for rrabbit provenance
clean_cb <- file.path(s5_dir, "clean_staging_codebook.json")
rwhiterabbit::wr_write_codebook_json(clean_scan_src, clean_cb)
src_schema_clean <- rrh_read_scan_report(clean_cb)

spec <- rrh_new_spec("showcase_sg_synthea_cdm_v54", cdm_version = "5.4", source_schema = src_schema_clean) |>
  rrh_attach_vocab_mappings(stcm_path) |>

  rrh_add_table_mapping("patients_clean", "person", logic = "HMAC-pseudonymized person_id; zero raw PII columns mapped", completed = TRUE) |>
  rrh_add_field_mapping("patients_clean", "person", "person_id", "person_id", "CAST(src.person_id AS BIGINT)") |>
  rrh_add_field_mapping("patients_clean", "person", "GENDER", "gender_concept_id", "CASE WHEN UPPER(src.GENDER) = 'M' THEN 8507 WHEN UPPER(src.GENDER) = 'F' THEN 8532 ELSE 0 END") |>
  rrh_add_field_mapping("patients_clean", "person", "birth_date", "year_of_birth", "EXTRACT(YEAR FROM CAST(src.birth_date AS DATE))") |>
  rrh_add_field_mapping("patients_clean", "person", "birth_date", "month_of_birth", "EXTRACT(MONTH FROM CAST(src.birth_date AS DATE))") |>
  rrh_add_field_mapping("patients_clean", "person", "birth_date", "day_of_birth", "EXTRACT(DAY FROM CAST(src.birth_date AS DATE))") |>
  rrh_add_field_mapping("patients_clean", "person", "RACE", "race_concept_id", "CASE WHEN LOWER(src.RACE) = 'white' THEN 8527 WHEN LOWER(src.RACE) = 'black' THEN 8516 WHEN LOWER(src.RACE) = 'asian' THEN 8515 ELSE 0 END") |>
  rrh_add_field_mapping("patients_clean", "person", "ETHNICITY", "ethnicity_concept_id", "CASE WHEN LOWER(src.ETHNICITY) = 'hispanic' THEN 38003563 ELSE 38003564 END") |>
  rrh_add_field_mapping("patients_clean", "person", "GENDER", "gender_source_value", "src.GENDER") |>

  rrh_add_table_mapping("stitched_visits", "visit_occurrence", logic = "24-hour collapsed hospital episodes", completed = TRUE) |>
  rrh_add_field_mapping("stitched_visits", "visit_occurrence", "visit_occurrence_id", "visit_occurrence_id", "CAST(src.visit_occurrence_id AS BIGINT)") |>
  rrh_add_field_mapping("stitched_visits", "visit_occurrence", "person_id", "person_id", "CAST(src.person_id AS BIGINT)") |>
  rrh_add_field_mapping("stitched_visits", "visit_occurrence", "visit_class", "visit_concept_id", "CASE WHEN LOWER(src.visit_class) = 'inpatient' THEN 9201 WHEN LOWER(src.visit_class) = 'emergency' THEN 9203 ELSE 9202 END") |>
  rrh_add_field_mapping("stitched_visits", "visit_occurrence", "visit_start_date", "visit_start_date", "CAST(src.visit_start_date AS DATE)") |>
  rrh_add_field_mapping("stitched_visits", "visit_occurrence", "visit_end_date", "visit_end_date", "CAST(src.visit_end_date AS DATE)") |>
  rrh_add_field_mapping("stitched_visits", "visit_occurrence", "", "visit_type_concept_id", "32817") |>
  rrh_add_field_mapping("stitched_visits", "visit_occurrence", "visit_class", "visit_source_value", "src.visit_class") |>

  rrh_add_table_mapping("conditions_clean", "condition_occurrence", source_vocabulary_id = "SYNTHEA_COND", stcm_join_column = "dx_code",
                        logic = "Resolve diagnoses via rusagi STCM", completed = TRUE) |>
  rrh_add_field_mapping("conditions_clean", "condition_occurrence", "", "condition_occurrence_id", "ROW_NUMBER() OVER ()") |>
  rrh_add_field_mapping("conditions_clean", "condition_occurrence", "person_id", "person_id", "CAST(src.person_id AS BIGINT)") |>
  rrh_add_field_mapping("conditions_clean", "condition_occurrence", "visit_occurrence_id", "visit_occurrence_id", "CAST(src.visit_occurrence_id AS BIGINT)") |>
  rrh_add_field_mapping("conditions_clean", "condition_occurrence", "dx_code", "condition_concept_id", "COALESCE(stcm.target_concept_id, 0)") |>
  rrh_add_field_mapping("conditions_clean", "condition_occurrence", "start_date", "condition_start_date", "CAST(src.start_date AS DATE)") |>
  rrh_add_field_mapping("conditions_clean", "condition_occurrence", "end_date", "condition_end_date", "TRY_CAST(NULLIF(src.end_date, '') AS DATE)") |>
  rrh_add_field_mapping("conditions_clean", "condition_occurrence", "", "condition_type_concept_id", "32817") |>
  rrh_add_field_mapping("conditions_clean", "condition_occurrence", "dx_code", "condition_source_value", "src.dx_code") |>

  rrh_add_table_mapping("medications_clean", "drug_exposure", source_vocabulary_id = "SYNTHEA_DRUG", stcm_join_column = "rx_code",
                        logic = "Stage-3 cleaned drugs (consumables removed) mapped via rusagi STCM", completed = TRUE) |>
  rrh_add_field_mapping("medications_clean", "drug_exposure", "", "drug_exposure_id", "ROW_NUMBER() OVER ()") |>
  rrh_add_field_mapping("medications_clean", "drug_exposure", "person_id", "person_id", "CAST(src.person_id AS BIGINT)") |>
  rrh_add_field_mapping("medications_clean", "drug_exposure", "visit_occurrence_id", "visit_occurrence_id", "CAST(src.visit_occurrence_id AS BIGINT)") |>
  rrh_add_field_mapping("medications_clean", "drug_exposure", "rx_code", "drug_concept_id", "COALESCE(stcm.target_concept_id, 0)") |>
  rrh_add_field_mapping("medications_clean", "drug_exposure", "start_date", "drug_exposure_start_date", "CAST(src.start_date AS DATE)") |>
  rrh_add_field_mapping("medications_clean", "drug_exposure", "stop_date", "drug_exposure_end_date", "CAST(src.stop_date AS DATE)") |>
  rrh_add_field_mapping("medications_clean", "drug_exposure", "", "drug_type_concept_id", "32817") |>
  rrh_add_field_mapping("medications_clean", "drug_exposure", "rx_code", "drug_source_value", "src.rx_code") |>

  rrh_add_table_mapping("procedures_clean", "procedure_occurrence", source_vocabulary_id = "SYNTHEA_PROC", stcm_join_column = "proc_code",
                        logic = "Resolve procedures via rusagi STCM", completed = TRUE) |>
  rrh_add_field_mapping("procedures_clean", "procedure_occurrence", "", "procedure_occurrence_id", "ROW_NUMBER() OVER ()") |>
  rrh_add_field_mapping("procedures_clean", "procedure_occurrence", "person_id", "person_id", "CAST(src.person_id AS BIGINT)") |>
  rrh_add_field_mapping("procedures_clean", "procedure_occurrence", "visit_occurrence_id", "visit_occurrence_id", "CAST(src.visit_occurrence_id AS BIGINT)") |>
  rrh_add_field_mapping("procedures_clean", "procedure_occurrence", "proc_code", "procedure_concept_id", "COALESCE(stcm.target_concept_id, 0)") |>
  rrh_add_field_mapping("procedures_clean", "procedure_occurrence", "proc_date", "procedure_date", "CAST(src.proc_date AS DATE)") |>
  rrh_add_field_mapping("procedures_clean", "procedure_occurrence", "", "procedure_type_concept_id", "32817") |>
  rrh_add_field_mapping("procedures_clean", "procedure_occurrence", "proc_code", "procedure_source_value", "src.proc_code") |>

  rrh_add_table_mapping("observations_clean", "measurement", source_vocabulary_id = "SYNTHEA_MEAS", stcm_join_column = "meas_code",
                        logic = "Stage-3 cleaned & UCUM-standardized measurements via rusagi STCM", completed = TRUE) |>
  rrh_add_field_mapping("observations_clean", "measurement", "", "measurement_id", "ROW_NUMBER() OVER ()") |>
  rrh_add_field_mapping("observations_clean", "measurement", "person_id", "person_id", "CAST(src.person_id AS BIGINT)") |>
  rrh_add_field_mapping("observations_clean", "measurement", "visit_occurrence_id", "visit_occurrence_id", "CAST(src.visit_occurrence_id AS BIGINT)") |>
  rrh_add_field_mapping("observations_clean", "measurement", "meas_code", "measurement_concept_id", "COALESCE(stcm.target_concept_id, 0)") |>
  rrh_add_field_mapping("observations_clean", "measurement", "meas_date", "measurement_date", "CAST(src.meas_date AS DATE)") |>
  rrh_add_field_mapping("observations_clean", "measurement", "", "measurement_type_concept_id", "32817") |>
  rrh_add_field_mapping("observations_clean", "measurement", "value_as_number", "value_as_number", "TRY_CAST(src.value_as_number AS DOUBLE)") |>
  rrh_add_field_mapping("observations_clean", "measurement", "unit_concept_id", "unit_concept_id", "TRY_CAST(src.unit_concept_id AS INTEGER)") |>
  rrh_add_field_mapping("observations_clean", "measurement", "unit_source_value", "unit_source_value", "CAST(substr(src.unit_source_value, 1, 50) AS VARCHAR)") |>
  rrh_add_field_mapping("observations_clean", "measurement", "value_raw", "value_source_value", "CAST(substr(src.value_raw, 1, 50) AS VARCHAR)") |>
  rrh_add_field_mapping("observations_clean", "measurement", "meas_code", "measurement_source_value", "src.meas_code") |>

  rrh_add_table_mapping("imaging_clean", "image_occurrence", source_vocabulary_id = "SYNTHEA_MOD", stcm_join_column = "modality_code",
                        logic = "MI-CDM image_occurrence", completed = TRUE) |>
  rrh_add_field_mapping("imaging_clean", "image_occurrence", "image_occurrence_id", "image_occurrence_id", "CAST(src.image_occurrence_id AS BIGINT)") |>
  rrh_add_field_mapping("imaging_clean", "image_occurrence", "person_id", "person_id", "CAST(src.person_id AS BIGINT)") |>
  rrh_add_field_mapping("imaging_clean", "image_occurrence", "visit_occurrence_id", "visit_occurrence_id", "CAST(src.visit_occurrence_id AS BIGINT)") |>
  rrh_add_field_mapping("imaging_clean", "image_occurrence", "modality_code", "modality_concept_id", "COALESCE(stcm.target_concept_id, 0)") |>
  rrh_add_field_mapping("imaging_clean", "image_occurrence", "image_date", "image_occurrence_date", "CAST(src.image_date AS DATE)") |>
  rrh_add_field_mapping("imaging_clean", "image_occurrence", "study_uid", "image_study_uid", "src.study_uid")

val <- rrh_validate_spec(spec, strict_pii = TRUE)
stopifnot(isTRUE(val$valid), nrow(val$pii_findings) == 0L)

rrh_write_spec(spec, file.path(s5_dir, "synthea_etl_spec.json"), format = "json")
rrh_write_riah(spec, file.path(s5_dir, "synthea_etl.json.gz"))
rrh_compile_sql(spec, dialect = "postgresql", path = file.path(s5_dir, "etl_postgresql.sql"))
comp_duck <- rrh_compile_sql(spec, dialect = "duckdb", path = file.path(s5_dir, "etl_duckdb.sql"))
rrh_compile_targets(spec, file.path(s5_dir, "targets_pipeline"))
rrh_write_etl_doc(spec, file.path(s5_dir, "etl_doc.html"), format = "html")
rrh_write_etl_doc(spec, file.path(s5_dir, "etl_doc.md"), format = "md")

# Ephemeral dry-run verification
dr <- rrh_dry_run(spec, stg_dir, stcm = stcm_all, run_eras = TRUE, keep_tables = FALSE)
stopifnot(isTRUE(dr$dq_summary$passed))

# Persistent DuckDB warehouse load
db_path <- file.path(s5_dir, "showcase_omop_cdm_v54.duckdb")
if (file.exists(db_path)) unlink(db_path)
if (file.exists(paste0(db_path, ".wal"))) unlink(paste0(db_path, ".wal"))

con <- DBI::dbConnect(duckdb::duckdb(dbdir = db_path))
on.exit(DBI::dbDisconnect(con, shutdown = TRUE), add = TRUE)

for (tn in c("patients_clean", "stitched_visits", "conditions_clean", "medications_clean", "procedures_clean", "observations_clean", "imaging_clean")) {
  fp <- normalizePath(file.path(stg_dir, paste0(tn, ".csv")), winslash = "/")
  DBI::dbExecute(con, sprintf("CREATE OR REPLACE VIEW \"%s\" AS SELECT * FROM read_csv_auto('%s', all_varchar=TRUE);", tn, fp))
}
DBI::dbWriteTable(con, "stcm", stcm_all, overwrite = TRUE)

# Create complete official OHDSI OMOP CDM v5.4 tables (+ MI-CDM image_occurrence)
cdm_ddl_path <- system.file("ddl", "5.4", "duckdb", "OMOPCDM_duckdb_5.4_ddl.sql", package = "CommonDataModel")
if (nzchar(cdm_ddl_path) && file.exists(cdm_ddl_path)) {
  ddl_raw <- paste(readLines(cdm_ddl_path, warn = FALSE), collapse = "\n")
  ddl_raw <- gsub("@cdmDatabaseSchema.", "", ddl_raw, fixed = TRUE)
  ddl_raw <- gsub("CREATE TABLE ", "CREATE TABLE IF NOT EXISTS ", ddl_raw, fixed = TRUE)
  for (stmt in strsplit(ddl_raw, ";", fixed = TRUE)[[1L]]) {
    s_trim <- trimws(stmt)
    if (nzchar(s_trim)) DBI::dbExecute(con, paste0(s_trim, ";"))
  }
}

# Load full Eunomia vocabulary tables into official CDM v5.4 tables
DBI::dbExecute(con, sprintf(
  "INSERT INTO concept (concept_id, concept_name, domain_id, vocabulary_id, concept_class_id, standard_concept, concept_code, valid_start_date, valid_end_date, invalid_reason)
   SELECT CAST(concept_id AS INTEGER), CAST(substr(concept_name, 1, 255) AS VARCHAR), CAST(domain_id AS VARCHAR), CAST(vocabulary_id AS VARCHAR),
          CAST(concept_class_id AS VARCHAR), NULLIF(CAST(standard_concept AS VARCHAR), ''), CAST(concept_code AS VARCHAR),
          CAST(valid_start_date AS DATE), CAST(valid_end_date AS DATE), NULLIF(CAST(invalid_reason AS VARCHAR), '')
   FROM read_csv('%s', delim='\\t', header=TRUE, quote='');",
  normalizePath(file.path(vocab_dir, "CONCEPT.csv"), winslash = "/")
))
if (DBI::dbGetQuery(con, "SELECT COUNT(*) AS n FROM concept WHERE concept_id = 0")$n[[1L]] == 0L) {
  DBI::dbExecute(con, "INSERT INTO concept VALUES (0, 'No matching concept', 'Metadata', 'None', 'Undefined', NULL, 'No matching concept', CAST('1970-01-01' AS DATE), CAST('2099-12-31' AS DATE), NULL);")
}
# Seed structural Type / Race / Metadata / SG-Harmonizer concepts verified via OMOPHub get_concept
structural_concepts <- data.frame(
  concept_id = c(32817L, 32858L, 8527L, 8516L, 8515L, 756265L, 1147314L, 32678L, 4180186L, 4275495L, 4214956L, 4167217L, 4203772L, 381591L, 313217L),
  concept_name = c("EHR", "NLP", "White", "Black or African American", "Asian", "OMOP CDM Version 5.4.0", "person", "UTF-8", "English language", "Tobacco smoking behavior - finding", "History of clinical finding in subject", "Family history of clinical finding", "Chryseomonas", "Cerebrovascular disease", "Atrial fibrillation"),
  domain_id = c("Type Concept", "Type Concept", "Race", "Race", "Race", "Metadata", "Metadata", "Metadata", "Language", "Observation", "Observation", "Observation", "Observation", "Condition", "Condition"),
  vocabulary_id = c("Type Concept", "Type Concept", "Race", "Race", "Race", "CDM", "CDM", "Metadata", "SNOMED", "SNOMED", "SNOMED", "SNOMED", "SNOMED", "SNOMED", "SNOMED"),
  concept_class_id = c("Type Concept", "Type Concept", "Race", "Race", "Race", "CDM", "Table", "Metadata", "Qualifier Value", "Clinical Finding", "Context-dependent", "Context-dependent", "Organism", "Disorder", "Disorder"),
  standard_concept = c("S", "S", "S", "S", "S", "S", "S", "S", "S", NA, NA, "S", NA, "S", "S"),
  concept_code = c("OMOP4976890", "OMOP4976931", "5", "3", "2", "CDM v5.4.0", "CDM370", "OMOP generated", "297487008", "365981007", "417662000", "416471007", "5274006", "62914000", "49436004"),
  valid_start_date = as.Date("1970-01-01"),
  valid_end_date = as.Date("2099-12-31"),
  invalid_reason = c(rep(NA_character_, 12L), "U", NA_character_, NA_character_),
  stringsAsFactors = FALSE
)
existing_cids0 <- DBI::dbGetQuery(con, "SELECT concept_id FROM concept")$concept_id
structural_concepts <- structural_concepts[!(structural_concepts$concept_id %in% existing_cids0), , drop = FALSE]
if (nrow(structural_concepts) > 0L) {
  DBI::dbWriteTable(con, "concept", structural_concepts, append = TRUE)
}
if (nrow(omophub_resolved) > 0L) {
  existing_cids <- DBI::dbGetQuery(con, "SELECT concept_id FROM concept")$concept_id
  new_concepts <- unique(data.frame(
    concept_id = as.integer(omophub_resolved$target_concept_id),
    concept_name = substr(as.character(omophub_resolved$target_concept_name), 1L, 255L),
    domain_id = as.character(omophub_resolved$domain_id),
    vocabulary_id = as.character(omophub_resolved$target_vocabulary_id),
    concept_class_id = "Clinical Finding",
    standard_concept = as.character(omophub_resolved$standard_concept),
    concept_code = as.character(omophub_resolved$concept_code),
    valid_start_date = as.Date("1970-01-01"),
    valid_end_date = as.Date("2099-12-31"),
    invalid_reason = NA_character_,
    stringsAsFactors = FALSE
  ))
  new_concepts <- new_concepts[!(new_concepts$concept_id %in% existing_cids), , drop = FALSE]
  if (nrow(new_concepts) > 0L) {
    DBI::dbWriteTable(con, "concept", new_concepts, append = TRUE)
  }
}

ca_csv <- file.path(vocab_dir, "CONCEPT_ANCESTOR.csv")
if (file.exists(ca_csv)) {
  DBI::dbExecute(con, sprintf(
    "INSERT INTO concept_ancestor SELECT CAST(ancestor_concept_id AS INTEGER), CAST(descendant_concept_id AS INTEGER), CAST(min_levels_of_separation AS INTEGER), CAST(max_levels_of_separation AS INTEGER) FROM read_csv('%s', delim='\\t', header=TRUE, quote='');",
    normalizePath(ca_csv, winslash = "/")
  ))
}
cr_csv <- file.path(vocab_dir, "CONCEPT_RELATIONSHIP.csv")
if (file.exists(cr_csv)) {
  DBI::dbExecute(con, sprintf(
    "INSERT INTO concept_relationship SELECT CAST(concept_id_1 AS INTEGER), CAST(concept_id_2 AS INTEGER), CAST(relationship_id AS VARCHAR), CAST(valid_start_date AS DATE), CAST(valid_end_date AS DATE), NULLIF(CAST(invalid_reason AS VARCHAR), '') FROM read_csv('%s', delim='\\t', header=TRUE, quote='');",
    normalizePath(cr_csv, winslash = "/")
  ))
}
cs_csv <- file.path(vocab_dir, "CONCEPT_SYNONYM.csv")
if (file.exists(cs_csv)) {
  DBI::dbExecute(con, sprintf(
    "INSERT INTO concept_synonym SELECT CAST(concept_id AS INTEGER), CAST(substr(concept_synonym_name, 1, 1000) AS VARCHAR), CAST(language_concept_id AS INTEGER) FROM read_csv('%s', delim='\\t', header=TRUE, quote='');",
    normalizePath(cs_csv, winslash = "/")
  ))
}
DBI::dbExecute(con, "
  INSERT INTO vocabulary SELECT DISTINCT vocabulary_id, vocabulary_id, NULL, 'v5.0', 0 FROM concept;
  INSERT INTO domain SELECT DISTINCT domain_id, domain_id, 0 FROM concept;
  INSERT INTO concept_class SELECT DISTINCT concept_class_id, concept_class_id, 0 FROM concept;
  INSERT INTO relationship SELECT DISTINCT relationship_id, relationship_id, '0', '0', relationship_id, 0 FROM concept_relationship;
  INSERT INTO source_to_concept_map
  SELECT source_code, CAST(source_concept_id AS INTEGER), CAST(substr(source_vocabulary_id, 1, 20) AS VARCHAR),
         CAST(substr(source_code_description, 1, 255) AS VARCHAR), CAST(target_concept_id AS INTEGER),
         CAST(substr(target_vocabulary_id, 1, 20) AS VARCHAR), CAST(valid_start_date AS DATE),
         CAST(valid_end_date AS DATE), NULLIF(CAST(invalid_reason AS VARCHAR), '')
  FROM stcm;
")

# Populate death table from pseudonymized patients_clean
DBI::dbExecute(con, "
  INSERT INTO death (person_id, death_date, death_type_concept_id)
  SELECT CAST(person_id AS INTEGER), CAST(death_date AS DATE), 32817
  FROM patients_clean
  WHERE death_date IS NOT NULL AND TRIM(death_date) <> '';
")

for (stmt in c(comp_duck$ddl, comp_duck$dml)) {
  DBI::dbExecute(con, stmt)
}

# Preserve full CDM v5.4 visit_detail columns
DBI::dbWriteTable(con, "visit_detail_tmp", visit_detail_df, overwrite = TRUE)
DBI::dbExecute(con, "
  INSERT INTO visit_detail (visit_detail_id, person_id, visit_detail_concept_id, visit_detail_start_date, visit_detail_end_date, visit_detail_type_concept_id, visit_detail_source_value, visit_occurrence_id)
  SELECT CAST(visit_detail_id AS INTEGER), CAST(person_id AS INTEGER), CAST(visit_detail_concept_id AS INTEGER),
         CAST(visit_detail_start_date AS DATE), GREATEST(CAST(visit_detail_end_date AS DATE), CAST(visit_detail_start_date AS DATE)),
         CAST(visit_detail_type_concept_id AS INTEGER), visit_detail_source_value, CAST(visit_occurrence_id AS INTEGER)
  FROM visit_detail_tmp;
  DROP TABLE visit_detail_tmp;
")

# Normalize birth_datetime and clamp inverted end dates before domain routing
DBI::dbExecute(con, "
  UPDATE person SET birth_datetime = CAST(year_of_birth || '-' || LPAD(CAST(COALESCE(month_of_birth, 1) AS VARCHAR), 2, '0') || '-' || LPAD(CAST(COALESCE(day_of_birth, 1) AS VARCHAR), 2, '0') || ' 00:00:00' AS TIMESTAMP);
  UPDATE visit_occurrence SET visit_end_date = GREATEST(COALESCE(visit_end_date, visit_start_date), visit_start_date);
  UPDATE drug_exposure SET drug_exposure_end_date = GREATEST(COALESCE(drug_exposure_end_date, drug_exposure_start_date), drug_exposure_start_date);
  UPDATE condition_occurrence SET condition_end_date = GREATEST(condition_end_date, condition_start_date) WHERE condition_end_date IS NOT NULL;
")

# Post-Load OMOP Domain-Driven Table Routing (fkDomain compliance across Condition / Procedure / Measurement / Observation)
DBI::dbExecute(con, "
  -- 1. Move Observation-domain concepts out of condition_occurrence, measurement, procedure_occurrence into observation
  INSERT INTO \"observation\" (observation_id, person_id, observation_concept_id, observation_date, observation_type_concept_id, visit_occurrence_id, observation_source_value)
  SELECT (SELECT COALESCE(MAX(observation_id), 0) FROM \"observation\") + ROW_NUMBER() OVER (),
         t.person_id, t.condition_concept_id, t.condition_start_date, t.condition_type_concept_id, t.visit_occurrence_id, t.condition_source_value
  FROM condition_occurrence t JOIN concept c ON t.condition_concept_id = c.concept_id
  WHERE t.condition_concept_id > 0 AND c.domain_id = 'Observation';
  DELETE FROM condition_occurrence WHERE condition_concept_id IN (SELECT concept_id FROM concept WHERE concept_id > 0 AND domain_id = 'Observation');

  INSERT INTO \"observation\" (observation_id, person_id, observation_concept_id, observation_date, observation_type_concept_id, value_as_number, unit_concept_id, visit_occurrence_id, observation_source_value, unit_source_value, value_source_value)
  SELECT (SELECT COALESCE(MAX(observation_id), 0) FROM \"observation\") + ROW_NUMBER() OVER (),
         t.person_id, t.measurement_concept_id, t.measurement_date, t.measurement_type_concept_id, t.value_as_number, t.unit_concept_id, t.visit_occurrence_id, t.measurement_source_value, t.unit_source_value, t.value_source_value
  FROM measurement t JOIN concept c ON t.measurement_concept_id = c.concept_id
  WHERE t.measurement_concept_id > 0 AND c.domain_id = 'Observation';
  DELETE FROM measurement WHERE measurement_concept_id IN (SELECT concept_id FROM concept WHERE concept_id > 0 AND domain_id = 'Observation');

  INSERT INTO \"observation\" (observation_id, person_id, observation_concept_id, observation_date, observation_type_concept_id, visit_occurrence_id, observation_source_value)
  SELECT (SELECT COALESCE(MAX(observation_id), 0) FROM \"observation\") + ROW_NUMBER() OVER (),
         t.person_id, t.procedure_concept_id, t.procedure_date, t.procedure_type_concept_id, t.visit_occurrence_id, t.procedure_source_value
  FROM procedure_occurrence t JOIN concept c ON t.procedure_concept_id = c.concept_id
  WHERE t.procedure_concept_id > 0 AND c.domain_id = 'Observation';
  DELETE FROM procedure_occurrence WHERE procedure_concept_id IN (SELECT concept_id FROM concept WHERE concept_id > 0 AND domain_id = 'Observation');

  -- 2. Move Procedure-domain concepts from measurement into procedure_occurrence
  INSERT INTO procedure_occurrence (procedure_occurrence_id, person_id, procedure_concept_id, procedure_date, procedure_type_concept_id, visit_occurrence_id, procedure_source_value)
  SELECT (SELECT COALESCE(MAX(procedure_occurrence_id), 0) FROM procedure_occurrence) + ROW_NUMBER() OVER (),
         t.person_id, t.measurement_concept_id, t.measurement_date, t.measurement_type_concept_id, t.visit_occurrence_id, t.measurement_source_value
  FROM measurement t JOIN concept c ON t.measurement_concept_id = c.concept_id
  WHERE t.measurement_concept_id > 0 AND c.domain_id = 'Procedure';
  DELETE FROM measurement WHERE measurement_concept_id IN (SELECT concept_id FROM concept WHERE concept_id > 0 AND domain_id = 'Procedure');

  -- 3. Move Condition-domain concepts from procedure_occurrence into condition_occurrence
  INSERT INTO condition_occurrence (condition_occurrence_id, person_id, condition_concept_id, condition_start_date, condition_type_concept_id, visit_occurrence_id, condition_source_value)
  SELECT (SELECT COALESCE(MAX(condition_occurrence_id), 0) FROM condition_occurrence) + ROW_NUMBER() OVER (),
         t.person_id, t.procedure_concept_id, t.procedure_date, t.procedure_type_concept_id, t.visit_occurrence_id, t.procedure_source_value
  FROM procedure_occurrence t JOIN concept c ON t.procedure_concept_id = c.concept_id
  WHERE t.procedure_concept_id > 0 AND c.domain_id = 'Condition';
  DELETE FROM procedure_occurrence WHERE procedure_concept_id IN (SELECT concept_id FROM concept WHERE concept_id > 0 AND domain_id = 'Condition');

  -- 4. Move Measurement-domain concepts from procedure_occurrence into measurement
  INSERT INTO measurement (measurement_id, person_id, measurement_concept_id, measurement_date, measurement_type_concept_id, visit_occurrence_id, measurement_source_value)
  SELECT (SELECT COALESCE(MAX(measurement_id), 0) FROM measurement) + ROW_NUMBER() OVER (),
         t.person_id, t.procedure_concept_id, t.procedure_date, t.procedure_type_concept_id, t.visit_occurrence_id, t.procedure_source_value
  FROM procedure_occurrence t JOIN concept c ON t.procedure_concept_id = c.concept_id
  WHERE t.procedure_concept_id > 0 AND c.domain_id = 'Measurement';
  DELETE FROM procedure_occurrence WHERE procedure_concept_id IN (SELECT concept_id FROM concept WHERE concept_id > 0 AND domain_id = 'Measurement');
")

# Apply /sg-omop-cdm-harmonizer NLP assertion, copy-paste, planned-PCI & HIB SHI Enclave rules
sg_nlp <- data.frame(
  person_id = c(1L, 2L, 3L, 4L, 5L, 6L, 7L, 8L),
  note_date = rep("2024-05-01", 8L),
  concept_key = c("T2DM_NEW", "PCI_COPY_PASTE", "MI_HISTORICAL", "CAD_FAMILY", "STROKE_NEGATED", "AFIB_UNCERTAIN", "CONCEPT_PCI_STAGED", "CONCEPT_SHI_HIV"),
  target_concept_id = c(201826L, 4184637L, 4329847L, 316139L, 381591L, 313217L, 4203772L, 439727L),
  assertion_status = c("AFFIRMED", "AFFIRMED", "HISTORICAL", "FAMILY", "NEGATED", "CONDITIONAL", "AFFIRMED", "AFFIRMED"),
  provenance = c("NEW", "COPY_PASTE", "NEW", "NEW", "NEW", "NEW", "PLANNED_STAGED", "NEW"),
  shi_restricted = c(FALSE, FALSE, FALSE, FALSE, FALSE, FALSE, FALSE, TRUE),
  offset_pos = c("12", "45", "88", "120", "155", "190", "210", "250"),
  stringsAsFactors = FALSE
)

# Route per /sg-omop-cdm-harmonizer rules (HIB SHI dropped by default; copy-paste suppressed; planned PCI -> observation)
base_cond_max <- as.integer(DBI::dbGetQuery(con, "SELECT COALESCE(MAX(condition_occurrence_id), 0) AS m FROM condition_occurrence")$m[[1L]])
obs_max <- as.integer(DBI::dbGetQuery(con, "SELECT COALESCE(MAX(observation_id), 0) AS m FROM \"observation\"")$m[[1L]])
for (i in seq_len(nrow(sg_nlp))) {
  row <- sg_nlp[i, ]
  if (isTRUE(row$shi_restricted)) next  # HIB SHI Gate drops SHI_Restricted by default
  if (identical(row$assertion_status, "AFFIRMED") && identical(row$provenance, "NEW")) {
    base_cond_max <- base_cond_max + 1L
    DBI::dbExecute(con, sprintf(
      "INSERT INTO condition_occurrence (condition_occurrence_id, person_id, condition_concept_id, condition_start_date, condition_type_concept_id, condition_source_value) VALUES (%d, %d, %d, CAST('%s' AS DATE), 32858, '%s');",
      base_cond_max, row$person_id, row$target_concept_id, row$note_date, row$concept_key
    ))
  } else if (identical(row$concept_key, "CONCEPT_PCI_STAGED")) {
    obs_max <- obs_max + 1L
    DBI::dbExecute(con, sprintf(
      "INSERT INTO \"observation\" (observation_id, person_id, observation_concept_id, observation_date, observation_type_concept_id, value_as_concept_id, observation_source_value) VALUES (%d, %d, 4275495, CAST('%s' AS DATE), 32858, %d, 'CONCEPT_PCI_STAGED');",
      obs_max, row$person_id, row$note_date, row$target_concept_id
    ))
  } else if (identical(row$assertion_status, "HISTORICAL")) {
    obs_max <- obs_max + 1L
    DBI::dbExecute(con, sprintf(
      "INSERT INTO \"observation\" (observation_id, person_id, observation_concept_id, observation_date, observation_type_concept_id, value_as_concept_id, observation_source_value) VALUES (%d, %d, 4214956, CAST('%s' AS DATE), 32858, %d, '%s');",
      obs_max, row$person_id, row$note_date, row$target_concept_id, row$concept_key
    ))
  } else if (identical(row$assertion_status, "FAMILY")) {
    obs_max <- obs_max + 1L
    DBI::dbExecute(con, sprintf(
      "INSERT INTO \"observation\" (observation_id, person_id, observation_concept_id, observation_date, observation_type_concept_id, value_as_concept_id, observation_source_value) VALUES (%d, %d, 4167217, CAST('%s' AS DATE), 32858, %d, '%s');",
      obs_max, row$person_id, row$note_date, row$target_concept_id, row$concept_key
    ))
  }

  DBI::dbExecute(con, sprintf(
    "INSERT INTO note (note_id, person_id, note_date, note_type_concept_id, note_class_concept_id, note_text, encoding_concept_id, language_concept_id) VALUES (%d, %d, CAST('%s' AS DATE), 32817, 0, '[REDACTED_ZERO_PHI]', 32678, 4180186);",
    row$person_id, row$person_id, row$note_date
  ))
  te <- if (identical(row$assertion_status, "NEGATED")) "N" else if (identical(row$assertion_status, "CONDITIONAL")) "U" else "Y"
  ttemp <- if (identical(row$assertion_status, "HISTORICAL")) "historical" else "present"
  tmod <- sprintf("assertion=%s;provenance=%s", row$assertion_status, row$provenance)
  DBI::dbExecute(con, sprintf(
    "INSERT INTO \"note_nlp\" (note_nlp_id, note_id, section_concept_id, snippet, \"offset\", lexical_variant, note_nlp_concept_id, nlp_date, term_exists, term_temporal, term_modifiers) VALUES (%d, %d, 0, '', '%s', '%s', %d, CAST('%s' AS DATE), '%s', '%s', '%s');",
    i, row$person_id, row$offset_pos, row$concept_key, row$target_concept_id, row$note_date, te, ttemp, tmod
  ))
}

# Re-sequence primary keys & rebuild observation_period / condition_era / drug_era after domain routing
DBI::dbExecute(con, "
  CREATE OR REPLACE TABLE condition_occurrence AS SELECT ROW_NUMBER() OVER (ORDER BY person_id, condition_start_date, condition_concept_id) AS condition_occurrence_id, * EXCLUDE (condition_occurrence_id) FROM condition_occurrence;
  CREATE OR REPLACE TABLE procedure_occurrence AS SELECT ROW_NUMBER() OVER (ORDER BY person_id, procedure_date, procedure_concept_id) AS procedure_occurrence_id, * EXCLUDE (procedure_occurrence_id) FROM procedure_occurrence;
  CREATE OR REPLACE TABLE measurement AS SELECT ROW_NUMBER() OVER (ORDER BY person_id, measurement_date, measurement_concept_id) AS measurement_id, * EXCLUDE (measurement_id) FROM measurement;
  CREATE OR REPLACE TABLE \"observation\" AS SELECT ROW_NUMBER() OVER (ORDER BY person_id, observation_date, observation_concept_id) AS observation_id, * EXCLUDE (observation_id) FROM \"observation\";
")
for (stmt in comp_duck$eras) {
  DBI::dbExecute(con, stmt)
}
# Ensure observation_period covers all 6 clinical event tables (visits, conditions, drugs, procedures, measurements, observations)
DBI::dbExecute(con, "
  DELETE FROM observation_period;
  INSERT INTO observation_period (observation_period_id, person_id, observation_period_start_date, observation_period_end_date, period_type_concept_id)
  SELECT ROW_NUMBER() OVER (ORDER BY person_id), person_id, MIN(d1), MAX(d2), 32817
  FROM (
    SELECT person_id, visit_start_date AS d1, COALESCE(visit_end_date, visit_start_date) AS d2 FROM visit_occurrence
    UNION ALL SELECT person_id, condition_start_date, COALESCE(condition_end_date, condition_start_date) FROM condition_occurrence
    UNION ALL SELECT person_id, drug_exposure_start_date, COALESCE(drug_exposure_end_date, drug_exposure_start_date) FROM drug_exposure
    UNION ALL SELECT person_id, procedure_date, COALESCE(procedure_end_date, procedure_date) FROM procedure_occurrence
    UNION ALL SELECT person_id, measurement_date, measurement_date FROM measurement
    UNION ALL SELECT person_id, observation_date, observation_date FROM \"observation\"
  ) s
  GROUP BY person_id;
")

# Verify all 6 /sg-omop-cdm-harmonizer invariants
sg_audit <- list(
  shi_restricted_rows_in_cdm = as.integer(DBI::dbGetQuery(con, "SELECT COUNT(*) AS n FROM condition_occurrence WHERE condition_source_value = 'CONCEPT_SHI_HIV'")$n +
                                          DBI::dbGetQuery(con, "SELECT COUNT(*) AS n FROM \"note_nlp\" WHERE lexical_variant = 'CONCEPT_SHI_HIV'")$n),
  copy_paste_rows_in_condition = as.integer(DBI::dbGetQuery(con, "SELECT COUNT(*) AS n FROM condition_occurrence WHERE condition_source_value = 'PCI_COPY_PASTE'")$n),
  negated_or_uncertain_in_condition = as.integer(DBI::dbGetQuery(con, "SELECT COUNT(*) AS n FROM condition_occurrence WHERE condition_source_value IN ('STROKE_NEGATED','AFIB_UNCERTAIN')")$n),
  staged_pci_in_procedure = as.integer(DBI::dbGetQuery(con, "SELECT COUNT(*) AS n FROM procedure_occurrence WHERE procedure_source_value = 'CONCEPT_PCI_STAGED'")$n),
  staged_pci_in_observation = as.integer(DBI::dbGetQuery(con, "SELECT COUNT(*) AS n FROM \"observation\" WHERE observation_concept_id = 4275495 AND value_as_concept_id = 4203772")$n),
  historical_family_in_observation = as.integer(DBI::dbGetQuery(con, "SELECT COUNT(*) AS n FROM \"observation\" WHERE observation_concept_id IN (4214956, 4167217)")$n),
  note_nlp_blank_snippets = as.integer(DBI::dbGetQuery(con, "SELECT COUNT(*) AS n FROM \"note_nlp\" WHERE snippet = ''")$n),
  note_nlp_total_rows = as.integer(DBI::dbGetQuery(con, "SELECT COUNT(*) AS n FROM \"note_nlp\"")$n)
)
stopifnot(
  sg_audit$shi_restricted_rows_in_cdm == 0L,
  sg_audit$copy_paste_rows_in_condition == 0L,
  sg_audit$negated_or_uncertain_in_condition == 0L,
  sg_audit$staged_pci_in_procedure == 0L,
  sg_audit$staged_pci_in_observation == 1L,
  sg_audit$historical_family_in_observation == 2L,
  sg_audit$note_nlp_blank_snippets == sg_audit$note_nlp_total_rows
)
t5_end <- proc.time()[["elapsed"]]

# ==============================================================================
# STAGE 6: Blocking DQD + ACHILLES Characterization + Vocabulary Drift
# ==============================================================================
t6_start <- proc.time()[["elapsed"]]
dqd_specs <- list(
  list(id = "person_completeness", cat = "Completeness", sql = "SELECT COUNT(*) - COUNT(gender_concept_id) AS v, COUNT(*) AS d FROM person"),
  list(id = "person_not_null", cat = "Conformance", sql = "SELECT SUM(CASE WHEN person_id IS NULL OR year_of_birth IS NULL THEN 1 ELSE 0 END) AS v, COUNT(*) AS d FROM person"),
  list(id = "visit_not_null", cat = "Conformance", sql = "SELECT SUM(CASE WHEN visit_occurrence_id IS NULL OR visit_start_date IS NULL THEN 1 ELSE 0 END) AS v, COUNT(*) AS d FROM visit_occurrence"),
  list(id = "cond_not_null", cat = "Conformance", sql = "SELECT SUM(CASE WHEN condition_concept_id IS NULL OR condition_start_date IS NULL THEN 1 ELSE 0 END) AS v, COUNT(*) AS d FROM condition_occurrence"),
  list(id = "drug_not_null", cat = "Conformance", sql = "SELECT SUM(CASE WHEN drug_concept_id IS NULL OR drug_exposure_start_date IS NULL THEN 1 ELSE 0 END) AS v, COUNT(*) AS d FROM drug_exposure"),
  list(id = "proc_not_null", cat = "Conformance", sql = "SELECT SUM(CASE WHEN procedure_concept_id IS NULL OR procedure_date IS NULL THEN 1 ELSE 0 END) AS v, COUNT(*) AS d FROM procedure_occurrence"),
  list(id = "meas_not_null", cat = "Conformance", sql = "SELECT SUM(CASE WHEN measurement_concept_id IS NULL OR measurement_date IS NULL THEN 1 ELSE 0 END) AS v, COUNT(*) AS d FROM measurement"),
  list(id = "fk_visit_person", cat = "Conformance", sql = "SELECT COUNT(*) AS v, (SELECT COUNT(*) FROM visit_occurrence) AS d FROM visit_occurrence t LEFT JOIN person p ON t.person_id = p.person_id WHERE p.person_id IS NULL"),
  list(id = "fk_cond_person", cat = "Conformance", sql = "SELECT COUNT(*) AS v, (SELECT COUNT(*) FROM condition_occurrence) AS d FROM condition_occurrence t LEFT JOIN person p ON t.person_id = p.person_id WHERE p.person_id IS NULL"),
  list(id = "fk_drug_person", cat = "Conformance", sql = "SELECT COUNT(*) AS v, (SELECT COUNT(*) FROM drug_exposure) AS d FROM drug_exposure t LEFT JOIN person p ON t.person_id = p.person_id WHERE p.person_id IS NULL"),
  list(id = "fk_meas_person", cat = "Conformance", sql = "SELECT COUNT(*) AS v, (SELECT COUNT(*) FROM measurement) AS d FROM measurement t LEFT JOIN person p ON t.person_id = p.person_id WHERE p.person_id IS NULL"),
  list(id = "plausible_visit_dates", cat = "Plausibility", sql = "SELECT SUM(CASE WHEN visit_end_date < visit_start_date THEN 1 ELSE 0 END) AS v, COUNT(*) AS d FROM visit_occurrence"),
  list(id = "plausible_obs_period", cat = "Plausibility", sql = "SELECT SUM(CASE WHEN observation_period_end_date < observation_period_start_date THEN 1 ELSE 0 END) AS v, COUNT(*) AS d FROM observation_period"),
  list(id = "unmapped_cond_under_15pct", cat = "Completeness", sql = "SELECT CASE WHEN 1.0 * SUM(CASE WHEN condition_concept_id = 0 THEN 1 ELSE 0 END) / COUNT(*) > 0.15 THEN 1 ELSE 0 END AS v, 1 AS d FROM condition_occurrence"),
  list(id = "unmapped_drug_under_15pct", cat = "Completeness", sql = "SELECT CASE WHEN 1.0 * SUM(CASE WHEN drug_concept_id = 0 THEN 1 ELSE 0 END) / COUNT(*) > 0.15 THEN 1 ELSE 0 END AS v, 1 AS d FROM drug_exposure"),
  list(id = "fk_domain_compliance", cat = "Conformance", sql = "
    SELECT COALESCE(SUM(cnt), 0) AS v, (SELECT COUNT(*) FROM condition_occurrence) + (SELECT COUNT(*) FROM drug_exposure) + (SELECT COUNT(*) FROM procedure_occurrence) + (SELECT COUNT(*) FROM measurement) + (SELECT COUNT(*) FROM \"observation\") AS d
    FROM (
      SELECT COUNT(*) AS cnt FROM condition_occurrence t JOIN concept c ON t.condition_concept_id = c.concept_id WHERE t.condition_concept_id > 0 AND c.domain_id <> 'Condition'
      UNION ALL SELECT COUNT(*) FROM drug_exposure t JOIN concept c ON t.drug_concept_id = c.concept_id WHERE t.drug_concept_id > 0 AND c.domain_id <> 'Drug'
      UNION ALL SELECT COUNT(*) FROM procedure_occurrence t JOIN concept c ON t.procedure_concept_id = c.concept_id WHERE t.procedure_concept_id > 0 AND c.domain_id <> 'Procedure'
      UNION ALL SELECT COUNT(*) FROM measurement t JOIN concept c ON t.measurement_concept_id = c.concept_id WHERE t.measurement_concept_id > 0 AND c.domain_id <> 'Measurement'
      UNION ALL SELECT COUNT(*) FROM \"observation\" t JOIN concept c ON t.observation_concept_id = c.concept_id WHERE t.observation_concept_id > 0 AND c.domain_id <> 'Observation'
    ) x
  ")
)
dqd_rows <- lapply(dqd_specs, function(ck) {
  r <- DBI::dbGetQuery(con, ck$sql)
  v <- as.integer(r$v[[1L]] %||% 0L)
  d <- as.integer(r$d[[1L]] %||% 0L)
  data.frame(check_id = ck$id, category = ck$cat, num_violated = v, num_denominator = d,
             passed = (v == 0L), stringsAsFactors = FALSE)
})
dqd_df <- do.call(rbind, dqd_rows)
stopifnot(all(dqd_df$passed))
utils::write.csv(dqd_df, file.path(s6_dir, "dqd_results.csv"), row.names = FALSE, na = "")

achilles_summary <- list(
  person_demographics = DBI::dbGetQuery(con, "SELECT COUNT(*) AS n_persons, SUM(CASE WHEN gender_concept_id=8507 THEN 1 ELSE 0 END) AS male, SUM(CASE WHEN gender_concept_id=8532 THEN 1 ELSE 0 END) AS female, MIN(year_of_birth) AS min_yob, MAX(year_of_birth) AS max_yob FROM person"),
  obs_period_years = DBI::dbGetQuery(con, "SELECT ROUND(AVG((observation_period_end_date - observation_period_start_date)/365.25), 2) AS mean_years, ROUND(MEDIAN((observation_period_end_date - observation_period_start_date)/365.25), 2) AS median_years FROM observation_period"),
  visit_stitching = list(raw_encounters = nrow(enc_raw), stitched_visits = nrow(stitched_visits),
                         collapsed_episodes = nrow(enc_raw) - nrow(stitched_visits)),
  ucum_measurement_coverage = DBI::dbGetQuery(con, "SELECT COUNT(*) AS total_rows, SUM(CASE WHEN unit_concept_id IS NOT NULL AND unit_concept_id > 0 THEN 1 ELSE 0 END) AS ucum_mapped_rows FROM measurement"),
  domain_mapping_coverage = DBI::dbGetQuery(con, "
    SELECT 'condition_occurrence' AS table_name, COUNT(*) AS n_rows, SUM(CASE WHEN condition_concept_id>0 THEN 1 ELSE 0 END) AS mapped_rows FROM condition_occurrence
    UNION ALL SELECT 'drug_exposure', COUNT(*), SUM(CASE WHEN drug_concept_id>0 THEN 1 ELSE 0 END) FROM drug_exposure
    UNION ALL SELECT 'procedure_occurrence', COUNT(*), SUM(CASE WHEN procedure_concept_id>0 THEN 1 ELSE 0 END) FROM procedure_occurrence
    UNION ALL SELECT 'measurement', COUNT(*), SUM(CASE WHEN measurement_concept_id>0 THEN 1 ELSE 0 END) FROM measurement
    UNION ALL SELECT 'observation', COUNT(*), SUM(CASE WHEN observation_concept_id>0 THEN 1 ELSE 0 END) FROM \"observation\"
    UNION ALL SELECT 'image_occurrence', COUNT(*), SUM(CASE WHEN modality_concept_id>0 THEN 1 ELSE 0 END) FROM image_occurrence
  ")
)
jsonlite::write_json(achilles_summary, file.path(s6_dir, "achilles_summary.json"), auto_unbox = TRUE, pretty = TRUE)
jsonlite::write_json(drift_parts, file.path(s6_dir, "vocab_drift.json"), auto_unbox = TRUE, pretty = TRUE)
t6_end <- proc.time()[["elapsed"]]

# ==============================================================================
# STAGE 7: Phenotype & Cohort Diagnostics (Before Disclosure Suppression)
# ==============================================================================
t7_start <- proc.time()[["elapsed"]]
DBI::dbExecute(con, "
  DELETE FROM cohort_definition;
  INSERT INTO cohort_definition (cohort_definition_id, cohort_definition_name, cohort_definition_description, definition_type_concept_id, subject_concept_id)
  VALUES
    (1, 'Acute Respiratory Infection', 'Incident ARI with >=365d prior observation', 0, 1147314),
    (2, 'Cardiometabolic Syndrome', 'HTN / Obesity / T2DM (condition_occurrence + observation + drug_exposure) with >=365d prior observation', 0, 1147314);

  CREATE OR REPLACE TABLE cohort (
    cohort_definition_id INTEGER,
    subject_id INTEGER,
    cohort_start_date DATE,
    cohort_end_date DATE
  );
  -- Cohort 1: Acute Respiratory Infection (min 365d prior observation)
  INSERT INTO cohort
  SELECT 1 AS cohort_definition_id,
         c.person_id AS subject_id,
         MIN(c.condition_start_date) AS cohort_start_date,
         MAX(op.observation_period_end_date) AS cohort_end_date
  FROM condition_occurrence c
  JOIN observation_period op ON c.person_id = op.person_id
  WHERE c.condition_concept_id IN (40481087, 4112343, 260139)
    AND (c.condition_start_date - op.observation_period_start_date) >= 365
  GROUP BY c.person_id;

  -- Cohort 2: Cardiometabolic / HTN-Obesity-T2DM (including domain-routed observation 4060985, min 365d prior obs)
  INSERT INTO cohort
  WITH ev AS (
    SELECT person_id, condition_start_date AS dt FROM condition_occurrence WHERE condition_concept_id IN (4060985, 320128, 201826)
    UNION ALL
    SELECT person_id, observation_date AS dt FROM \"observation\" WHERE observation_concept_id IN (4060985)
    UNION ALL
    SELECT person_id, drug_exposure_start_date AS dt FROM drug_exposure WHERE drug_concept_id IN (40224177, 19078106, 40163924)
  )
  SELECT 2 AS cohort_definition_id,
         ev.person_id AS subject_id,
         MIN(ev.dt) AS cohort_start_date,
         MAX(op.observation_period_end_date) AS cohort_end_date
  FROM ev
  JOIN observation_period op ON ev.person_id = op.person_id
  WHERE (ev.dt - op.observation_period_start_date) >= 365
  GROUP BY ev.person_id;
")

attrition_df <- DBI::dbGetQuery(con, "
  SELECT 1 AS cohort_id, 'Acute Respiratory Infection' AS cohort_name, 1 AS step, 'All CDM Persons' AS criterion, (SELECT COUNT(*) FROM person) AS n_persons
  UNION ALL SELECT 1, 'Acute Respiratory Infection', 2, 'Index Respiratory Condition', (SELECT COUNT(DISTINCT person_id) FROM condition_occurrence WHERE condition_concept_id IN (40481087, 4112343, 260139))
  UNION ALL SELECT 1, 'Acute Respiratory Infection', 3, '>= 365d Prior Observation', (SELECT COUNT(*) FROM cohort WHERE cohort_definition_id = 1)
  UNION ALL SELECT 2, 'Cardiometabolic Syndrome', 1, 'All CDM Persons', (SELECT COUNT(*) FROM person)
  UNION ALL SELECT 2, 'Cardiometabolic Syndrome', 2, 'Index Cardiometabolic Dx/Obs/Rx', (SELECT COUNT(DISTINCT person_id) FROM (SELECT person_id FROM condition_occurrence WHERE condition_concept_id IN (4060985, 320128, 201826) UNION ALL SELECT person_id FROM \"observation\" WHERE observation_concept_id IN (4060985) UNION ALL SELECT person_id FROM drug_exposure WHERE drug_concept_id IN (40224177, 19078106, 40163924)) u)
  UNION ALL SELECT 2, 'Cardiometabolic Syndrome', 3, '>= 365d Prior Observation', (SELECT COUNT(*) FROM cohort WHERE cohort_definition_id = 2)
  ORDER BY cohort_id, step
")
utils::write.csv(attrition_df, file.path(s7_dir, "cohort_attrition.csv"), row.names = FALSE, na = "")

table1_raw <- DBI::dbGetQuery(con, "
  SELECT
    CASE WHEN c.cohort_definition_id = 1 THEN 'Acute Respiratory' ELSE 'Cardiometabolic' END AS cohort_name,
    CASE WHEN p.gender_concept_id = 8507 THEN 'Male' ELSE 'Female' END AS sex,
    CASE WHEN p.race_concept_id = 8527 THEN 'White'
         WHEN p.race_concept_id = 8516 THEN 'Black'
         WHEN p.race_concept_id = 8515 THEN 'Asian' ELSE 'Other' END AS race,
    CAST(COUNT(DISTINCT c.subject_id) AS INTEGER) AS person_count,
    ROUND(AVG(EXTRACT(YEAR FROM c.cohort_start_date) - p.year_of_birth), 1) AS mean_age_at_index
  FROM cohort c
  JOIN person p ON c.subject_id = p.person_id
  GROUP BY 1, 2, 3
  ORDER BY 1, person_count DESC
")
utils::write.csv(table1_raw, file.path(s7_dir, "cohort_table1_raw.csv"), row.names = FALSE, na = "")

outcomes_raw <- DBI::dbGetQuery(con, "
  WITH post_ed AS (
    SELECT c.cohort_definition_id, c.subject_id,
           MAX(CASE WHEN v.visit_concept_id IN (9201, 9203) AND v.visit_start_date >= c.cohort_start_date THEN 1 ELSE 0 END) AS has_ip_er,
           GREATEST((c.cohort_end_date - c.cohort_start_date) / 365.25, 0.01) AS follow_up_yrs
    FROM cohort c
    LEFT JOIN visit_occurrence v ON c.subject_id = v.person_id
    GROUP BY c.cohort_definition_id, c.subject_id, c.cohort_start_date, c.cohort_end_date
  )
  SELECT
    CASE WHEN cohort_definition_id = 1 THEN 'Acute Respiratory' ELSE 'Cardiometabolic' END AS cohort_name,
    CAST(COUNT(*) AS INTEGER) AS n_subjects,
    CAST(SUM(has_ip_er) AS INTEGER) AS n_with_ip_or_er,
    ROUND(SUM(follow_up_yrs), 1) AS total_person_years,
    ROUND(1000.0 * SUM(has_ip_er) / SUM(follow_up_yrs), 2) AS incidence_per_1000_py
  FROM post_ed
  GROUP BY 1
  ORDER BY cohort_name
")
utils::write.csv(outcomes_raw, file.path(s7_dir, "cohort_outcomes_raw.csv"), row.names = FALSE, na = "")

cohort_overlap <- DBI::dbGetQuery(con, "
  SELECT COUNT(*) AS n_overlap FROM (
    SELECT subject_id FROM cohort WHERE cohort_definition_id = 1
    INTERSECT
    SELECT subject_id FROM cohort WHERE cohort_definition_id = 2
  ) x
")$n_overlap[[1L]]

t7_end <- proc.time()[["elapsed"]]

# Assemble full showcase metrics JSON
m12 <- jsonlite::read_json(file.path(base_dir, "meta_stage1_2.json"), simplifyVector = TRUE)
metrics_all <- list(
  timings_sec = list(
    stage1_vault = m12$stage1_sec,
    stage2_rwhiterabbit = m12$stage2_sec,
    stage4_rusagi = round(t4_end - t4_start, 3),
    stage5_rrabbit_cdm = round(t5_end - t5_start, 3),
    stage6_dqd_achilles = round(t6_end - t6_start, 3),
    stage7_cohorts = round(t7_end - t7_start, 3)
  ),
  stage1_2 = m12,
  stage4_domain_mapping = domain_map_offline,
  stage4_domain_mapping_hybrid = domain_map_hybrid,
  stage4_omophub_resolutions = omophub_df,
  stage4_baseline_row_coverage = data.frame(
    table_name = c("condition_occurrence", "drug_exposure", "procedure_occurrence", "measurement", "image_occurrence"),
    n_rows = c(8377L, 42937L, 34981L, 299133L, 855L),
    mapped_rows_offline = c(8060L, 35056L, 33618L, 264625L, 328L),
    stringsAsFactors = FALSE
  ),
  stage5_visit_stitching = achilles_summary$visit_stitching,
  stage5_sg_harmonizer_audit = sg_audit,
  stage5_dry_run_passed = dr$dq_summary$passed,
  stage5_total_cdm_rows = dr$dq_summary$total_rows,
  stage6_dqd_summary = list(n_checks = nrow(dqd_df), all_passed = all(dqd_df$passed)),
  stage6_achilles = achilles_summary,
  stage7_attrition = attrition_df,
  stage7_outcomes = outcomes_raw,
  stage7_cohort_overlap = cohort_overlap,
  duckdb_size_mb = round(file.info(db_path)$size / (1024^2), 3)
)
jsonlite::write_json(metrics_all, file.path(base_dir, "showcase_metrics.json"), auto_unbox = TRUE, pretty = TRUE)

cat("STAGES 4 TO 7 COMPLETE!\n")
cat("Domain mapping coverage:\n"); print(metrics_all$stage4_domain_mapping, row.names = FALSE)
cat("Visit stitching:", nrow(enc_raw), "raw ->", nrow(stitched_visits), "stitched\n")
cat("DQD checks passed:", sum(dqd_df$passed), "/", nrow(dqd_df), "\n")
cat("Cohort Table 1 (raw small cells visible prior to Stage 8):\n"); print(table1_raw, row.names = FALSE)
cat("Cohort Outcomes:\n"); print(outcomes_raw, row.names = FALSE)
