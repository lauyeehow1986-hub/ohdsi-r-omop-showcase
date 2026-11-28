# OHDSI Pure-R + Singapore Harmonized OMOP CDM v5.4 End-to-End Showcase

**Live Interactive Report:** [https://lauyeehow1986-hub.github.io/ohdsi-r-omop-showcase/](https://lauyeehow1986-hub.github.io/ohdsi-r-omop-showcase/)

An end-to-end, privacy-governed **OMOP CDM v5.4** (and **MI-CDM `image_occurrence`**) pipeline implemented in **100% pure R** + **DuckDB** + **hybrid offline/cloud MCP terminology resolution**, demonstrated on the open-source **Synthea EHR dataset** (`16` tables, `471,836` source rows) and **OHDSI Eunomia ATHENA** vocabularies.

| Package | Role in Pipeline | Links |
| :--- | :--- | :--- |
| **`rwhiterabbit`** | Stage 2 (`v0.2.0`): Safe source profiling (`min_cell_count = 10` SG preset vs `enclave = "local"`, `preserve_code_cols = TRUE` 17-digit VARCHAR safety, PII masking, `ScanReport.xlsx`, `codebook.json`) | [GitHub](https://github.com/lauyeehow1986-hub/rwhiterabbit) · [Docs](https://lauyeehow1986-hub.github.io/rwhiterabbit/) |
| **`rusagi`** | Stage 4 (`v0.2.1`): Local DuckDB ATHENA automapping, Commonwealth/SG brand & abbreviation normalization, `abstain_below` / `strict_code_guard`, zero-PHI NRIC blocker (`phi_action = "block"` default + optional air-gapped `"redact_and_map"`) & pluggable `reranker`, SSSOM TSV & drift checks | [GitHub](https://github.com/lauyeehow1986-hub/rusagi) · [Docs](https://lauyeehow1986-hub.github.io/rusagi/) |
| **`rrabbit`** | Stage 5 (`v0.2.0`): Declarative ETL spec, strict PII pre-flight guard, built-in `route_by_domain = TRUE` (`fkDomain`) SQL compiler, multi-dialect DDL/DML + `targets`, DuckDB dry-run & `fk_domain_violations` checks | [GitHub](https://github.com/lauyeehow1986-hub/rrabbit) · [Docs](https://lauyeehow1986-hub.github.io/rrabbit/) |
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
| **6. Validation & Drift Gate** | 16-check Blocking DQD + Official **OHDSI `DataQualityDashboard` v2.9.1** | **`16 / 16` blocking PASS**; Official OHDSI DQD **`1,171 / 1,186` (`98.74%` evaluated, `99.37%` overall, `0` SQL errors, `99.86%` Conformance, `0` `fkDomain` violations)** in `249.39s`; **`97.39%`** overall row coverage (`376,186 / 386,286`) |
| **7. Phenotype & Cohorts** | 365-day Prior Obs Cohort Definitions | Acute Respiratory `n = 997` (`89.97 / 1,000 PY`); Cardiometabolic `n = 459` (`28.87 / 1,000 PY`); overlap `n = 411` |
| **8. Disclosure & FAIR Export** | `apply_small_cell_suppression(10)` + HealthDCAT-AP | **`4` small cells (`<10`) masked** in [cohort_table1_suppressed.csv](artifacts/stage8_exports/cohort_table1_suppressed.csv); [HealthDCAT-AP Release 8 JSON-LD](artifacts/stage8_exports/healthdcat_ap_release8.jsonld) emitted |

## Before vs. After Hybrid Tier-3 `omophub` MCP & HITL Lift (Source Domains)

| Source Table | Total Clean Rows | Before (Clinically Valid Offline) | After (+ Live `omophub` MCP & HITL) | Rescued / Fixed Rows |
| :--- | ---: | ---: | ---: | ---: |
| `condition_occurrence` | 8,377 | 8,060 (`96.2%`) | **8,377 (`100.0%`)** | **+317** |
| `drug_exposure` | 42,937 | 35,056 (`81.7%`) | **42,937 (`100.0%`)** | **+7,881** |
| `procedure_occurrence` | 34,981 | 33,618 (`96.1%`) | **34,981 (`100.0%`)** | **+1,363** |
| `measurement` | 299,133 | 264,625 (`88.5%`) | **289,033 (`96.6%`)** | **+24,408** |
| `image_occurrence` (MI-CDM) | 855 | 328 (`38.4%`) | **855 (`100.0%`)** | **+527** |
| **Total Across 5 Source Domains** | **386,283** | **341,687 (`88.5%`)** | **376,183 (`97.4%`)** | **+34,496** |

## Post-`fkDomain` Routing OMOP CDM v5.4 Table Distribution

Strict domain-driven routing (`domain_id`) moved Observation-domain findings into `observation` (plus `3` SG Harmonizer rows) with **`0` cross-domain `fkDomain` violations**:

| OMOP CDM v5.4 Table | Post-Routing Rows | Mapped (`concept_id > 0`) | Coverage |
| :--- | ---: | ---: | ---: |
| `condition_occurrence` | 7,761 | 7,761 | **`100.00%`** |
| `drug_exposure` | 42,937 | 42,937 | **`100.00%`** |
| `procedure_occurrence` | 27,246 | 27,246 | **`100.00%`** |
| `measurement` | 293,678 | 283,578 | **`96.56%`** |
| `observation` | 13,809 | 13,809 | **`100.00%`** |
| `image_occurrence` (MI-CDM) | 855 | 855 | **`100.00%`** |
| **Total Across 6 Tables** | **386,286** | **376,186** | **`97.39%`** |

## Official OHDSI `DataQualityDashboard` v2.9.1 & Head-to-Head Open-Source Pipeline Benchmark

Executed directly against the Stage 5 DuckDB database using official [`OHDSI/DataQualityDashboard`](https://github.com/OHDSI/DataQualityDashboard) `v2.9.1` (`cdmVersion = "5.4"`, [`scripts/run_official_ohdsi_dqd.R`](scripts/run_official_ohdsi_dqd.R), [`ohdsi_dqd_summary.csv`](artifacts/stage6_validation/ohdsi_dqd_summary.csv)):

| Category | Total | Evaluated | Passed | Failed | Not Applicable | Errors | Pass % (Evaluated) |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **Completeness** | 502 | 287 | 286 | 1 | 215 | 0 | **`99.65%`** |
| **Conformance** | 1,069 | 714 | 713 | 1 | 355 | 0 | **`99.86%`** |
| **Plausibility** | 813 | 185 | 172 | 13 | 628 | 0 | **`92.97%`** |
| **Total** | **2,384** | **1,186** | **1,171** | **15** | **1,198** | **0** | **`98.74%` (`99.37%` incl. N/A)** |

> **Transparent breakdown of the `15` DQD failures ([`ohdsi_dqd_failures_errors.csv`](artifacts/stage6_validation/ohdsi_dqd_failures_errors.csv)):** `0` `fkDomain`, `isForeignKey`, `isStandardValidConcept`, PK, required-column, temporal-order, or post-death failures. All `13` Plausibility flags are `plausibleValueLow` from genuine pre-1970 Synthea historical encounters (`min_yob = 1909`). The remaining `2` are unitless `MEASUREMENT.UNIT_CONCEPT_ID` rows (`0.4819` vs default DQD threshold) and `DRUG_ERA.DRUG_CONCEPT_ID` `fkClass` (Clinical Drugs retained without full ATHENA `concept_ancestor` roll-up to Ingredient).

### Uncoded Free-Text SG Benchmark (51 Messy Clinical Strings + `phi_action` Comparison)

Synthea carries SNOMED/RxNorm/LOINC codes; real clinical repositories often do not. Using [`scripts/run_uncoded_sg_benchmark.R`](scripts/run_uncoded_sg_benchmark.R) across `48` messy zero-code Singapore/Commonwealth ward strings (e.g., `T. Panadol 500mg TDS PRN`, `Glucophage 850mg BD PO`, `NSTEMI`, `HLD`, `CXR AP erect`, `eGFR serum Cr`, `FBC blood test`) plus `3` safety/abstention controls (`SG_49`: `"S1234567A HTN"`, `SG_50`: `"DALY_SG_METRIC"`, `SG_51`: `"S1234567A"` pure NRIC) evaluated under both `phi_action = "block"` and `phi_action = "redact_and_map"` ([CSV](data/verification/uncoded_sg_freetext_benchmark.csv)):

| Strategy | Clinical Correct (48) | Top-1 Accuracy | Total incl. Safety Guards (51) | Runtime |
| :--- | ---: | ---: | ---: | ---: |
| Raw Lexical Baseline (Usagi-style) | 9 / 48 | `18.8%` | 12 / 51 (`23.5%`) | `0.14s` |
| **Offline `rusagi` `v0.2.1` (SG Air-Gapped)** | **40 / 48** | **`83.3%`** | **43 / 51 (`84.3%`)** | **`0.11s`** |
| **Hybrid `rusagi` `v0.2.1` + Zero-PHI `omophub` MCP** | **46 / 48** | **`95.8%`** | **49 / 51 (`96.1%`, `100%` PHI/abstain)** | **`0.14s`** |

> **Side-by-Side `phi_action` Proof (`rusagi v0.2.1`):** Under default `phi_action = "block"`, `SG_49` (`"S1234567A HTN"`) fails closed as `PHI_BLOCKED` so no NRIC enters shared crosswalks. Under opt-in `phi_action = "redact_and_map"`, `S1234567A` is stripped cleanly to `"HTN"` and mapped locally to **`320128` (`Essential hypertension`)**, while pure-NRIC `SG_51` (`"S1234567A"`) remains `PHI_BLOCKED` in both modes.

### Head-to-Head Comparison vs. Open-Source OHDSI Automated Mapping & ETL Pipelines

| Dimension | **This Showcase (`rwhiterabbit` + `rusagi` + `rrabbit` `v0.2.0` + `omophub` MCP)** | `OHDSI/ETL-Synthea` | `dbt-synthea` / `dqdbt` | `Carrot-Mapper` / `CaRROT-CDM` | LLM / RAG Mappers (`THIRAWAT`, `Llettuce`, `OMOP-Mapper`) |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **Runtime & Stack** | **100% Pure R + DuckDB** (`0` Java; `~92s` 8-stage ETL) | R + PostgreSQL / SQL Server + full 10+ GB ATHENA CSV load | Python/dbt SQL + DuckDB/Postgres | Python/Django web app + RabbitMQ/Postgres | Python + GPU/API LLM + vector DB |
| **Coded + Uncoded Term Mapping** | Coded EHR: **`525/526 (99.8%)`** (`97.39%` rows); Uncoded SG Free-Text: **`83.3%`** air-gapped / **`95.8%`** hybrid (`0.14s`) vs `18.8%` lexical baseline | Exact code SQL join only; unmapped free-text requires manual SQL / Usagi | Relies on preloaded full ATHENA lookup tables | ScanReport + semi-automated UI mapping rules | `85.9%–94.2%` Hits@1 on drug/clinical strings offline |
| **Clinical Safety & PDPA Governance** | Built-in HMAC vault, `enclave = "shareable"` (`min_cell >= 10`) vs `"local"`, `preserve_code_cols`, NRIC `PHI_BLOCKED`, `abstain_below` / `strict_code_guard`, `apply_small_cell_suppression(10)` | None built-in (assumes de-identified input DB) | SQL schema/DQ tests only | De-identified WhiteRabbit ScanReport workflow | External LLM API calls risk PHI exposure if unguarded |
| **DQD & `fkDomain` Rigor** | **`16/16` blocking gate + built-in `route_by_domain = TRUE` + Official OHDSI DQD `v2.9.1`: `98.74%` (`1,171/1,186`), `99.86%` Conformance, `0` errors, `0` `fkDomain` violations (`249.4s`)** | Full official OHDSI DQD (`~98–99%` with full ATHENA) | Partial dbt-test translation (`dqdbt`, subset of DQD) | Basic validation (relies on downstream OHDSI DQD) | Ontology accuracy benchmarks only (no CDM ETL or DQD) |

## Singapore PDPA & HIB Harmonization

- **Two-Zone Privacy Architecture (DLP):** External `ScanReport.xlsx`, `scan_report.html`, and cloud `omophub` MCP strictly enforce `min_cell_count = 10` (`S1234567A` NRIC pattern intercepted with `PHI_BLOCKED`), while rare `< 10` codes (like `Terfenadine 60 MG Oral Tablet`, `n = 9`) map strictly inside the local air-gapped enclave via offline `rusagi`.
- **Non-Standard Concept Resolution:** Non-standard `omophub` hits followed `Maps to` relationships so `target_concept_id` always stores a valid Standard concept (`standard_concept = 'S'`).
- **Clinical Assertion & Enclave Routing:** Negated, uncertain/conditional, copy-paste, and `SHI_Restricted` mentions are never promoted to `condition_occurrence`; staged/planned PCI routes to `observation` (`4226140` Planned procedure / `4216130` Percutaneous coronary intervention), historical MI routes to `1340204` (`History of event`), and `note_nlp.snippet` remains blank (`""`).
- **Repository Privacy Hygiene:** Although Synthea is synthetic, this public repository deliberately excludes `stage1_vault/pseudonym_vault.csv`, unsuppressed `*_raw.csv` cohort tables (pre-suppression counts `<10`), large intermediate staging files, and `.duckdb` binaries via [`.gitignore`](.gitignore).

## Reproducing Locally

### Option 1: Verify the Committed Source & Mapped Datasets (3 Seconds)

Both the **16 unmapped Synthea CSVs** ([`data/source_synthea/`](data/source_synthea/)) and all **17 mapped OMOP CDM v5.4 tables** ([`data/mapped_omop_cdm/`](data/mapped_omop_cdm/)) are included directly in this repo (`14.5 MB` total `.csv.gz`), along with a browser-readable reconciliation across all `527` unique source codes ([`data/verification/source_to_cdm_code_audit.csv`](data/verification/source_to_cdm_code_audit.csv)):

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
Rscript scripts/run_official_ohdsi_dqd.R
Rscript scripts/build_stage8_report.R
```

## License

MIT © 2026 Yee How Lau
