# OHDSI Pure-R + Singapore Harmonized OMOP CDM v5.4 End-to-End Showcase

**Live Interactive Report:** [https://lauyeehow1986-hub.github.io/ohdsi-r-omop-showcase/](https://lauyeehow1986-hub.github.io/ohdsi-r-omop-showcase/)

An end-to-end, privacy-governed **OMOP CDM v5.4** (and **MI-CDM `image_occurrence`**) pipeline implemented in **100% pure R** + **DuckDB** + **hybrid offline/cloud MCP terminology resolution**, demonstrated on the open-source **Synthea EHR dataset** (`16` tables, `471,836` source rows) and **OHDSI Eunomia ATHENA** vocabularies.

| Package | Role in Pipeline | Links |
| :--- | :--- | :--- |
| **`rwhiterabbit`** | Stage 2: Safe source profiling (`min_cell_count = 10` SG preset, PII masking, `ScanReport.xlsx`, `codebook.json`) | [GitHub](https://github.com/lauyeehow1986-hub/rwhiterabbit) · [Docs](https://lauyeehow1986-hub.github.io/rwhiterabbit/) |
| **`rusagi`** | Stage 4: Local DuckDB ATHENA automapping, Commonwealth/SG normalization, zero-PHI NRIC blocker, SSSOM TSV & drift checks | [GitHub](https://github.com/lauyeehow1986-hub/rusagi) · [Docs](https://lauyeehow1986-hub.github.io/rusagi/) |
| **`rrabbit`** | Stage 5: Declarative ETL specification, strict PII pre-flight guard, PostgreSQL/DuckDB SQL + `targets` compilation & dry-run eras | [GitHub](https://github.com/lauyeehow1986-hub/rrabbit) · [Docs](https://lauyeehow1986-hub.github.io/rrabbit/) |
| **Live `omophub` MCP** | Stage 4 Tier-3 Escalation: Zero-PHI cloud lookup (`min_cell >= 10`) + `Maps to` standardization & HITL overrides | [omophub-tier3.sssom.tsv](artifacts/stage4_rusagi/omophub_tier3.sssom.tsv) |

![Hybrid Mapping Lift: Offline rusagi vs. Live Tier-3 OMOPHub MCP](docs/charts/fig2_domain_coverage.png)

## 8-Stage Pipeline Results (Verified on 471,836 Synthea Rows)

| Stage | Engine / Tooling | Verified Outcome |
| :--- | :--- | :--- |
| **1. Extract & Pseudonymize** | HMAC-SHA256 Vault (`OMOP_HMAC_SALT`) | `1,171` patients pseudonymized; re-identification vault strictly excluded from CDM & Git |
| **2. Safe Source Profile** | `rwhiterabbit` (Two-Zone Enclave) | Shareable `ScanReport.xlsx` / HTML enforced at `min_cell = 10` (`64` PII fields redacted, `SSN` refused); local enclave preserves all `526` terms (`colClasses = "character"` for 17-digit SNOMED IDs) |
| **3. Clean & UCUM Normalize** | `clean_and_audit_clinical_csv` (MCP) | Drugs `42,989 -> 42,937` (`52` quarantined); Labs `299,697 -> 299,133` (`564` quarantined; `148,653` UCUM standardized) |
| **4. Hybrid Automap + HITL** | `rusagi` (Offline DuckDB) + Live Tier-3 `omophub` MCP | **`525/526 (99.8%)`** mapped cleanly (`111` rare `<10` codes mapped locally in air-gapped enclave + `10` cloud resolutions + `10` HITL overrides); `S1234567A` NRIC blocked (`PHI_BLOCKED`) |
| **5. Visit Stitch & CDM Load** | `rrabbit` + 24h Episode Stitch + SG Harmonizer | `53,346` raw encounters collapsed to `50,169` visits (`3,177` collapsed); `450,939` CDM rows; all 6 assertion & HIB SHI checks passed ([ETL Doc](https://lauyeehow1986-hub.github.io/ohdsi-r-omop-showcase/etl_doc.html)) |
| **6. Validation & Drift Gate** | 15-check Blocking DQD + ACHILLES | **`15 / 15` DQD checks passed**; **100.0%** mapped across Condition, Drug, Procedure, and MI-CDM Image; overall row coverage lifted **`88.5% -> 97.4%`** |
| **7. Phenotype & Cohorts** | 365-day Prior Obs Cohort Definitions | Acute Respiratory `n = 994` (`92.29 / 1,000 PY`); Cardiometabolic `n = 456` (`28.79 / 1,000 PY`); overlap `n = 408` |
| **8. Disclosure & FAIR Export** | `apply_small_cell_suppression(10)` + HealthDCAT-AP | **`4` small cells (`5`, `8`) masked to `<10`** in [cohort_table1_suppressed.csv](artifacts/stage8_exports/cohort_table1_suppressed.csv); [HealthDCAT-AP Release 8 JSON-LD](artifacts/stage8_exports/healthdcat_ap_release8.jsonld) emitted |

## Before vs. After Hybrid Tier-3 `omophub` MCP & HITL Lift

| CDM Table | Total Clean Rows | Before (Clinically Valid Offline) | After (+ Live `omophub` MCP & HITL) | Rescued / Fixed Rows |
| :--- | ---: | ---: | ---: | ---: |
| `condition_occurrence` | 8,377 | 8,060 (`96.2%`) | **8,377 (`100.0%`)** | **+317** |
| `drug_exposure` | 42,937 | 35,056 (`81.6%`) | **42,937 (`100.0%`)** | **+7,881** |
| `procedure_occurrence` | 34,981 | 33,618 (`96.1%`) | **34,981 (`100.0%`)** | **+1,363** |
| `measurement` | 299,133 | 264,625 (`88.5%`) | **289,033 (`96.6%`)** | **+24,408** |
| `image_occurrence` (MI-CDM) | 855 | 328 (`38.4%`) | **855 (`100.0%`)** | **+527** |
| **Total Across 5 Domains** | **386,283** | **341,687 (`88.5%`)** | **376,183 (`97.4%`)** | **+34,496** |

## Singapore PDPA & HIB Harmonization

- **Two-Zone Privacy Architecture (DLP):** External `ScanReport.xlsx`, `scan_report.html`, and cloud `omophub` MCP strictly enforce `min_cell_count = 10` (`S1234567A` NRIC pattern intercepted with `PHI_BLOCKED`), while rare `< 10` codes (like `Terfenadine 60 MG Oral Tablet`, `n = 9`) map strictly inside the local air-gapped enclave via offline `rusagi`.
- **Non-Standard Concept Resolution:** Non-standard `omophub` hits followed `Maps to` relationships so `target_concept_id` always stores a valid Standard concept (`standard_concept = 'S'`).
- **Clinical Assertion & Enclave Routing:** Negated, uncertain/conditional, copy-paste, and `SHI_Restricted` mentions are never promoted to `condition_occurrence`; staged/planned PCI routes to `observation` (`4275495` / `4203772`), and `note_nlp.snippet` remains blank (`""`).
- **Repository Privacy Hygiene:** Although Synthea is synthetic, this public repository deliberately excludes `stage1_vault/pseudonym_vault.csv`, unsuppressed `*_raw.csv` cohort tables (pre-suppression counts `<10`), large intermediate staging files, and `.duckdb` binaries via [`.gitignore`](.gitignore).

## Reproducing Locally

### Option 1: Verify the Committed Source & Mapped Datasets (3 Seconds)

Both the **16 unmapped Synthea CSVs** ([`data/source_synthea/`](data/source_synthea/)) and all **17 mapped OMOP CDM v5.4 tables** ([`data/mapped_omop_cdm/`](data/mapped_omop_cdm/)) are included directly in this repo (`14.5 MB` total `.csv.gz`), along with a browser-readable reconciliation across all `524` unique source codes ([`data/verification/source_to_cdm_code_audit.csv`](data/verification/source_to_cdm_code_audit.csv)):

```bash
Rscript scripts/verify_mapping.R
```

*Why are `10,100` measurement rows (`2.61%` overall) still `concept_id = 0`?* Every single unmapped row across the entire CDM warehouse corresponds exclusively to Synthea `DALY` (`unmapped_no_omop_standard` in `source_to_cdm_code_audit.csv`), where Clinician HITL explicitly rejected a spurious fuzzy match because OMOP has no standard DALY concept. All Condition, Drug, Procedure, and MI-CDM Image rows are mapped **100.0%**.

### Option 2: Re-run the Full 8-Stage ETL from Scratch

Install the three pure-R packages from GitHub (`pak::pak(c("lauyeehow1986-hub/rwhiterabbit", "lauyeehow1986-hub/rusagi", "lauyeehow1986-hub/rrabbit"))`), point environment variables to your local Synthea CSVs and Eunomia ATHENA vocabulary directory, and run the scripts under [`scripts/`](scripts/):

```bash
export SHOWCASE_DIR="."
export SYNTHEA_CSV_DIR="data/synthea_csv"
export EUNOMIA_VOCAB_DIR="data/eunomia_vocab"
export OMOP_HMAC_SALT="replace-with-your-salt"

Rscript scripts/run_stage1_to_3_prep.R
# Run Stage 3 clinical cleaning & UCUM normalization, then:
Rscript scripts/run_stage4_to_7.R
# Run Stage 8 small-cell suppression (min_cell_count = 10), then:
Rscript scripts/build_stage8_report.R
```

## License

MIT © 2026 Yee How Lau
