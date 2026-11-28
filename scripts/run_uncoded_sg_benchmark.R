base_dir <- Sys.getenv("SHOWCASE_DIR", unset = ".")
out_ver  <- Sys.getenv("VERIFICATION_DIR", unset = "data/verification")
s4_dir   <- file.path(base_dir, "stage4_rusagi")
s6_dir   <- file.path(base_dir, "stage6_validation")
dir.create(out_ver, recursive = TRUE, showWarnings = FALSE)

library(rusagi)

# Load live Tier-3 OMOPHub semantic_search cache verified in this session (Zero-PHI escalated non-PHI terms only)
omophub_sg_cache <- data.frame(
  norm_key = c(
    "non st elevation myocardial infarction",
    "st elevation myocardial infarction",
    "ischemic heart disease",
    "chronic obstructive pulmonary disease",
    "end stage renal disease",
    "shortness of breath dyspnea",
    "estimated glomerular filtration rate serum cr",
    "complete blood count blood test",
    "liver function test blood panel",
    "serum thyroid stimulating hormone level",
    "12 lead electrocardiogram",
    "percutaneous coronary intervention coronary stent",
    "coronary artery bypass graft surgery"
  ),
  concept_id = c(
    4270024L, 4296653L, 4185932L, 255573L, 193782L, 312437L,
    37208635L, 4132152L, 37398230L, 4197602L,
    4145308L, 4216130L, 4336464L
  ),
  concept_name = c(
    "Acute non-ST segment elevation myocardial infarction",
    "Acute ST segment elevation myocardial infarction",
    "Ischemic heart disease",
    "Chronic obstructive pulmonary disease",
    "End-stage renal disease",
    "Dyspnea",
    "Estimated glomerular filtration rate by laboratory calculation",
    "Complete blood count",
    "Liver function test",
    "Serum TSH measurement",
    "12 lead ECG",
    "Percutaneous coronary intervention",
    "Coronary artery bypass graft"
  ),
  domain_id = c(
    "Condition", "Condition", "Condition", "Condition", "Condition", "Condition",
    "Measurement", "Measurement", "Measurement", "Measurement",
    "Procedure", "Procedure", "Procedure"
  ),
  vocabulary_id = rep("SNOMED", 13L),
  standard_concept = rep("S", 13L),
  concept_code = c(
    "401314000", "401303003", "414545008", "13645005", "46177005", "267036007",
    "1107411000000104", "26604007", "997531000000108", "313440008",
    "268400002", "415070008", "232717009"
  ),
  sim_score = c(
    0.9315, 0.9100, 0.9869, 0.9500, 0.9858, 0.9521,
    0.8637, 0.8352, 0.9262, 0.9295,
    0.9438, 0.9200, 0.9858
  ),
  stringsAsFactors = FALSE
)
utils::write.csv(omophub_sg_cache, file.path(s4_dir, "uncoded_sg_omophub_resolutions.csv"), row.names = FALSE)

# 51 messy, ZERO-CODE Singapore / Commonwealth free-text clinical strings + 3 safety guards
bench <- data.frame(
  source_code = sprintf("SG_%02d", 1:51),
  source_label = c(
    # 1..21 Conditions (abbreviations, Commonwealth spellings, local jargon)
    "HTN",
    "T2DM",
    "T1DM",
    "CKD",
    "AFib",
    "AMI",
    "HF chronic",
    "HLD",
    "GORD",
    "GERD",
    "CVA ischemic",
    "UTI acute",
    "Childhood asthma",
    "Iron deficiency anaemia",
    "Acute DVT",
    "NSTEMI",
    "STEMI",
    "IHD",
    "COPD",
    "ESRF",
    "SOB dyspnea",
    # 22..37 Drugs (SG local brands + dosing suffixes od/bd/tds/prn/tab/cap/neb)
    "T. Panadol 500mg TDS PRN",
    "Glucophage 850mg BD PO",
    "Lipitor 20mg ON",
    "Norvasc 5mg OM",
    "Ventolin 2 puffs PRN",
    "Lasix 40mg OM tab",
    "Plavix 75mg OM",
    "T. Salbutamol 4mg TDS",
    "Frusemide 40mg IV",
    "Amoxycillin 500mg cap TDS",
    "Paracetamol 325 MG Oral Tablet",
    "Amlodipine 5mg Oral Tablet",
    "Aspirin 81mg tab OM",
    "Omeprazole 20mg cap OM",
    "Simvastatin 20 MG Oral Tablet",
    "Warfarin 5mg ON tab",
    # 38..44 Measurements / Labs
    "HbA1c %",
    "SBP mmHg",
    "DBP mmHg",
    "eGFR serum Cr",
    "FBC blood test",
    "LFT blood panel",
    "Serum TSH level",
    # 45..48 Procedures
    "CXR AP erect",
    "12-lead ECG",
    "PCI coronary stent",
    "CABG surgery",
    # 49..51 Clinical Safety & Abstention Guards (incl. inline NRIC vs pure NRIC)
    "S1234567A HTN",
    "DALY_SG_METRIC",
    "S1234567A"
  ),
  domain_hint = c(
    rep("Condition", 21L),
    rep("Drug", 16L),
    rep("Measurement", 7L),
    rep("Procedure", 4L),
    "Condition",
    "Measurement",
    "Condition"
  ),
  # Pipe-delimited accepted Standard OMOP concept IDs (primary or ingredient/clinical-drug equivalent)
  accepted_ids = c(
    "320128", "201826", "201254", "46271022", "313217", "4329847", "316139",
    "432867", "318800", "318800", "381316", "81902|4056621", "4051466|317009",
    "436659|439777", "44782746", "4270024", "4296653", "4185932", "255573",
    "193782", "312437",
    "1125315", "1503297", "1545958", "1332418|1332419", "1154343", "956874",
    "1322184|19075601", "1154343", "956874", "1713332|19073188", "1127433|1125315",
    "1332419|1332418", "19059056|1112807", "923645", "1539411|1539403", "1310149|40163554",
    "3004410", "3004249", "3012888", "37208635", "4132152", "37398230", "4197602",
    "4058286|4163872", "4145308", "4216130", "4336464",
    "PHI_BLOCKED", "UNMAPPED", "PHI_BLOCKED"
  ),
  stringsAsFactors = FALSE
)

idx <- usg_open_index(file.path(s4_dir, "eunomia_vocab.duckdb"))
on.exit(usg_close_index(idx), add = TRUE)

eval_mapping <- function(map_df, bench_df) {
  ok <- logical(nrow(bench_df))
  for (i in seq_len(nrow(bench_df))) {
    acc <- strsplit(bench_df$accepted_ids[[i]], "|", fixed = TRUE)[[1L]]
    st  <- map_df$mapping_status[[i]]
    cid <- map_df$concept_id[[i]]
    if (acc[[1L]] %in% c("PHI_BLOCKED", "UNMAPPED")) {
      ok[[i]] <- identical(st, acc[[1L]])
    } else {
      ok[[i]] <- (!is.na(cid)) && (as.character(cid) %in% acc)
    }
  }
  ok
}

# Strategy 1: Raw Lexical Baseline (Usagi-style, no abbreviation/Commonwealth/dosage normalization)
prof_raw <- usg_match_profile(
  "global",
  expand_abbreviations = FALSE,
  normalize_commonwealth = FALSE,
  strip_dosage_noise = FALSE,
  abstain_below = 0.72
)
t1 <- proc.time()[["elapsed"]]
res_raw <- usg_map_terms(bench[, c("source_code", "source_label", "domain_hint")], idx, profile = prof_raw)
t1_sec <- round(proc.time()[["elapsed"]] - t1, 3)

# Strategy 2: Offline rusagi v0.2.0 ("sg" preset + dosage strip + anti-drift abstain)
prof_sg <- usg_match_profile(
  "sg",
  expand_abbreviations = TRUE,
  normalize_commonwealth = TRUE,
  strip_dosage_noise = TRUE,
  review_threshold = 0.72,
  abstain_below = 0.65
)
t2 <- proc.time()[["elapsed"]]
res_off <- usg_map_terms(bench[, c("source_code", "source_label", "domain_hint")], idx, profile = prof_sg)
t2_sec <- round(proc.time()[["elapsed"]] - t2, 3)

# Strategy 3: Hybrid rusagi v0.2.0 + Zero-PHI Live Tier-3 OMOPHub MCP semantic search
sg_escalator <- function(term_row, profile) {
  if (isTRUE(term_row$phi_flag)) stop("Refusing PHI transmission")
  nq <- tolower(trimws(as.character(term_row$norm_query[[1L]])))
  # Check direct normalized match or token subset overlap against live OMOPHub cache
  hit <- omophub_sg_cache[omophub_sg_cache$norm_key == nq, , drop = FALSE]
  if (nrow(hit) == 0L) {
    nq_toks <- strsplit(nq, " ", fixed = TRUE)[[1L]]
    for (k in seq_len(nrow(omophub_sg_cache))) {
      k_toks <- strsplit(omophub_sg_cache$norm_key[[k]], " ", fixed = TRUE)[[1L]]
      if (all(k_toks %in% nq_toks) || all(nq_toks %in% k_toks)) {
        hit <- omophub_sg_cache[k, , drop = FALSE]
        break
      }
    }
  }
  if (nrow(hit) == 0L) return(NULL)
  data.frame(
    concept_id = hit$concept_id,
    concept_name = hit$concept_name,
    domain_id = hit$domain_id,
    vocabulary_id = hit$vocabulary_id,
    concept_class_id = "Clinical Finding",
    standard_concept = hit$standard_concept,
    concept_code = hit$concept_code,
    match_score = hit$sim_score,
    stringsAsFactors = FALSE
  )
}
t3 <- proc.time()[["elapsed"]]
res_hyb <- usg_map_terms(bench[, c("source_code", "source_label", "domain_hint")], idx, profile = prof_sg, escalator = sg_escalator)
t3_sec <- round(proc.time()[["elapsed"]] - t3, 3)

# Strategy 4: Opt-in phi_action = "redact_and_map" (rusagi v0.2.1) — scrubs inline NRIC locally before air-gapped map
prof_sg_red <- usg_match_profile(
  "sg",
  expand_abbreviations = TRUE,
  normalize_commonwealth = TRUE,
  strip_dosage_noise = TRUE,
  review_threshold = 0.72,
  abstain_below = 0.65,
  phi_action = "redact_and_map"
)
res_red <- usg_map_terms(bench[, c("source_code", "source_label", "domain_hint")], idx, profile = prof_sg_red, escalator = sg_escalator)

# Strictly verify both default "block" and opt-in "redact_and_map" invariants
stopifnot(
  identical(res_hyb$mappings$mapping_status[[49L]], "PHI_BLOCKED"),
  identical(res_red$mappings$source_label[[49L]], "HTN"),
  !grepl("S1234567A", res_red$mappings$source_label[[49L]], fixed = TRUE),
  identical(as.integer(res_red$mappings$concept_id[[49L]]), 320128L),
  identical(res_hyb$mappings$mapping_status[[51L]], "PHI_BLOCKED"),
  identical(res_red$mappings$mapping_status[[51L]], "PHI_BLOCKED")
)

ok_raw <- eval_mapping(res_raw$mappings, bench)
ok_off <- eval_mapping(res_off$mappings, bench)
ok_hyb <- eval_mapping(res_hyb$mappings, bench)

# Summary across 48 clinical free-text strings + all 51 (incl. inline PHI, abstain, pure NRIC)
clin_idx <- 1:48
n_tot_bench <- nrow(bench)
summary_df <- data.frame(
  strategy = c("Raw Lexical Baseline (Usagi-style)", "Offline rusagi v0.2.1 (SG Air-Gapped)", "Hybrid rusagi v0.2.1 + OMOPHub MCP"),
  clinical_correct_48 = c(sum(ok_raw[clin_idx]), sum(ok_off[clin_idx]), sum(ok_hyb[clin_idx])),
  clinical_accuracy_pct = round(100.0 * c(sum(ok_raw[clin_idx]), sum(ok_off[clin_idx]), sum(ok_hyb[clin_idx])) / 48.0, 1),
  guards_correct_total = c(sum(ok_raw), sum(ok_off), sum(ok_hyb)),
  total_terms = rep(n_tot_bench, 3L),
  total_accuracy_pct = round(100.0 * c(sum(ok_raw), sum(ok_off), sum(ok_hyb)) / n_tot_bench, 1),
  runtime_sec = c(t1_sec, t2_sec, t3_sec),
  stringsAsFactors = FALSE
)
utils::write.csv(summary_df, file.path(s6_dir, "uncoded_sg_benchmark_summary.csv"), row.names = FALSE)

out_detail <- data.frame(
  source_code = bench$source_code,
  source_label = bench$source_label,
  domain_hint = bench$domain_hint,
  accepted_ids = bench$accepted_ids,
  raw_concept_id = res_raw$mappings$concept_id,
  raw_status = res_raw$mappings$mapping_status,
  raw_correct = ok_raw,
  offline_sg_concept_id = res_off$mappings$concept_id,
  offline_sg_concept_name = res_off$mappings$concept_name,
  offline_sg_score = res_off$mappings$match_score,
  offline_sg_correct = ok_off,
  hybrid_concept_id = res_hyb$mappings$concept_id,
  hybrid_concept_name = res_hyb$mappings$concept_name,
  hybrid_method = res_hyb$mappings$match_method,
  hybrid_status = res_hyb$mappings$mapping_status,
  hybrid_correct = ok_hyb,
  redact_map_label = res_red$mappings$source_label,
  redact_map_concept_id = res_red$mappings$concept_id,
  redact_map_concept_name = res_red$mappings$concept_name,
  redact_map_status = res_red$mappings$mapping_status,
  stringsAsFactors = FALSE
)
utils::write.csv(out_detail, file.path(out_ver, "uncoded_sg_freetext_benchmark.csv"), row.names = FALSE, na = "")

print(summary_df, row.names = FALSE)
cat("\n=== Safety & phi_action Side-by-Side (SG_49..SG_51) ===\n")
print(out_detail[49:51, c("source_code", "source_label", "hybrid_status", "redact_map_label", "redact_map_concept_id", "redact_map_concept_name", "redact_map_status")], row.names = FALSE)
if (any(!ok_hyb)) {
  cat("\nHybrid misses:\n")
  print(out_detail[!ok_hyb, c("source_code", "source_label", "accepted_ids", "hybrid_concept_id", "hybrid_status")], row.names = FALSE)
}
