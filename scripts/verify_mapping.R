# Standalone base-R verification script (no external packages required)
# Verifies exported OMOP CDM v5.4 tables under data/mapped_omop_cdm/ and data/verification/

repo_root <- if (dir.exists("data/mapped_omop_cdm")) "." else if (dir.exists("../data/mapped_omop_cdm")) ".." else "ohdsi-r-omop-showcase"
cdm_dir <- file.path(repo_root, "data/mapped_omop_cdm")
src_dir <- file.path(repo_root, "data/source_synthea")
ver_dir <- file.path(repo_root, "data/verification")

read_gz <- function(path) {
  con <- gzfile(path, "rt", encoding = "UTF-8")
  on.exit(close(con), add = TRUE)
  utils::read.csv(con, stringsAsFactors = FALSE)
}

cat("=== 1. Inspecting Unmapped Synthea Source Files ===\n")
stopifnot(dir.exists(src_dir), length(list.files(src_dir, pattern = "\\.csv\\.gz$")) == 16L)
cat("Confirmed 16 unmapped Synthea .csv.gz files present.\n\n")

cat("=== 2. Loading Mapped OMOP CDM v5.4 Tables ===\n")
person <- read_gz(file.path(cdm_dir, "person.csv.gz"))
visit  <- read_gz(file.path(cdm_dir, "visit_occurrence.csv.gz"))
vdet   <- read_gz(file.path(cdm_dir, "visit_detail.csv.gz"))
cond   <- read_gz(file.path(cdm_dir, "condition_occurrence.csv.gz"))
drug   <- read_gz(file.path(cdm_dir, "drug_exposure.csv.gz"))
proc   <- read_gz(file.path(cdm_dir, "procedure_occurrence.csv.gz"))
meas   <- read_gz(file.path(cdm_dir, "measurement.csv.gz"))
obs    <- read_gz(file.path(cdm_dir, "observation.csv.gz"))
nnlp    <- read_gz(file.path(cdm_dir, "note_nlp.csv.gz"))
img     <- read_gz(file.path(cdm_dir, "image_occurrence.csv.gz"))
concept <- read_gz(file.path(cdm_dir, "concept.csv.gz"))
stcm    <- read_gz(file.path(cdm_dir, "stcm.csv.gz"))
cohort  <- read_gz(file.path(cdm_dir, "cohort.csv.gz"))

# Referential integrity, primary key & post-fkDomain row-count checks
stopifnot(
  nrow(person) == 1171L,
  !anyNA(person$person_id),
  nrow(visit) == 50169L,
  nrow(vdet) == 53346L,
  nrow(cond) == 7761L,
  nrow(drug) == 42937L,
  nrow(proc) == 27246L,
  nrow(meas) == 293678L,
  nrow(obs) == 13809L,
  nrow(img) == 855L,
  nrow(cohort) == 1456L,
  all(visit$person_id %in% person$person_id),
  all(cond$person_id %in% person$person_id),
  all(drug$person_id %in% person$person_id),
  all(proc$person_id %in% person$person_id),
  all(meas$person_id %in% person$person_id),
  all(obs$person_id %in% person$person_id),
  all(img$person_id %in% person$person_id),
  nrow(stcm) == 525L,
  identical(sum(cond$condition_concept_id > 0, na.rm = TRUE), nrow(cond)),
  identical(sum(drug$drug_concept_id > 0, na.rm = TRUE), nrow(drug)),
  identical(sum(proc$procedure_concept_id > 0, na.rm = TRUE), nrow(proc)),
  identical(sum(obs$observation_concept_id > 0, na.rm = TRUE), nrow(obs)),
  identical(sum(img$modality_concept_id > 0, na.rm = TRUE), nrow(img)),
  identical(as.integer(stcm$target_concept_id[stcm$source_vocabulary_id == "SYNTHEA_DRUG" & stcm$source_code == "141918"]), 1150837L),
  identical(as.integer(stcm$target_concept_id[stcm$source_vocabulary_id == "SYNTHEA_PROC" & stcm$source_code == "16335031000119103"]), 36713048L),
  identical(as.integer(stcm$target_concept_id[stcm$source_vocabulary_id == "SYNTHEA_MOD" & stcm$source_code == "US"]), 4037672L),
  identical(as.integer(stcm$target_concept_id[stcm$source_vocabulary_id == "SYNTHEA_MOD" & stcm$source_code == "CR"]), 4056681L),
  sum(meas$measurement_source_value == "DALY" & meas$measurement_concept_id > 0L, na.rm = TRUE) == 0L
)

# Strictly verify fkDomain compliance across all 5 Clinical/Observation tables
dom_map <- stats::setNames(concept$domain_id, as.character(concept$concept_id))
check_fk_domain <- function(cids, expected) {
  nz <- cids[!is.na(cids) & cids > 0L]
  doms <- unname(dom_map[as.character(nz)])
  mismatches <- sum(!is.na(doms) & doms != expected)
  missing_c  <- sum(is.na(doms))
  c(mismatches = mismatches, missing = missing_c)
}
fk_res <- rbind(
  condition_occurrence = check_fk_domain(cond$condition_concept_id, "Condition"),
  drug_exposure        = check_fk_domain(drug$drug_concept_id, "Drug"),
  procedure_occurrence = check_fk_domain(proc$procedure_concept_id, "Procedure"),
  measurement          = check_fk_domain(meas$measurement_concept_id, "Measurement"),
  observation          = check_fk_domain(obs$observation_concept_id, "Observation")
)
print(fk_res)
stopifnot(all(fk_res[, "mismatches"] == 0L), all(fk_res[, "missing"] == 0L))
cat("fkDomain Compliance Check (0 cross-domain mismatches): ALL PASSED\n\n")

# Standard concept coverage across all 6 clinical/imaging tables (post-fkDomain routing)
cov <- data.frame(
  cdm_table = c("condition_occurrence", "drug_exposure", "procedure_occurrence", "measurement", "observation", "image_occurrence"),
  total_rows = c(nrow(cond), nrow(drug), nrow(proc), nrow(meas), nrow(obs), nrow(img)),
  mapped_rows = c(
    sum(cond$condition_concept_id > 0, na.rm = TRUE),
    sum(drug$drug_concept_id > 0, na.rm = TRUE),
    sum(proc$procedure_concept_id > 0, na.rm = TRUE),
    sum(meas$measurement_concept_id > 0, na.rm = TRUE),
    sum(obs$observation_concept_id > 0, na.rm = TRUE),
    sum(img$modality_concept_id > 0, na.rm = TRUE)
  ),
  stringsAsFactors = FALSE
)
cov$pct_mapped <- round(100.0 * cov$mapped_rows / cov$total_rows, 2)
print(cov, row.names = FALSE)

tot_all <- sum(cov$total_rows)
map_all <- sum(cov$mapped_rows)
cat(sprintf("\nOverall Standard Concept Coverage: %d / %d (%.2f%%)\n",
            map_all, tot_all, 100.0 * map_all / tot_all))

# SG-MEDIATOR Harmonizer Clinical Safety & HIB SHI Invariants
stopifnot(
  sum(cond$condition_source_value == "CONCEPT_SHI_HIV", na.rm = TRUE) == 0L,
  sum(nnlp$lexical_variant == "CONCEPT_SHI_HIV", na.rm = TRUE) == 0L,
  sum(cond$condition_source_value == "PCI_COPY_PASTE", na.rm = TRUE) == 0L,
  sum(cond$condition_source_value %in% c("STROKE_NEGATED", "AFIB_UNCERTAIN"), na.rm = TRUE) == 0L,
  sum(proc$procedure_source_value == "CONCEPT_PCI_STAGED", na.rm = TRUE) == 0L,
  sum(obs$observation_concept_id == 4226140 & obs$value_as_concept_id == 4216130, na.rm = TRUE) == 1L,
  sum(is.na(nnlp$snippet) | !nzchar(nnlp$snippet)) == nrow(nnlp)
)
cat("SG PDPA / HIB SHI & Assertion Invariants: ALL PASSED\n")

audit <- utils::read.csv(file.path(ver_dir, "source_to_cdm_code_audit.csv"), stringsAsFactors = FALSE)
cat("Code-level audit rows:", nrow(audit), "\n")
print(aggregate(cdm_rows ~ mapping_tier, data = audit, FUN = sum), row.names = FALSE)
cat("\nALL DATA & MAPPING CHECKS VERIFIED SUCCESSFULLY!\n")
