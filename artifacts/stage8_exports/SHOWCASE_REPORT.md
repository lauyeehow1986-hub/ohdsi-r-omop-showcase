# OHDSI Pure-R + Singapore Harmonized OMOP CDM v5.4 End-to-End Showcase

This reproducible showcase runs all 8 stages of [`/ohdsi-r-omop-orchestrator`](https://github.com/lauyeehow1986-hub/ohdsi-r-omop-showcase#architecture) and [`/sg-omop-cdm-harmonizer`](https://github.com/lauyeehow1986-hub/ohdsi-r-omop-showcase#singapore-pdpa--hib-harmonization) using the three pure-R packages (**`rwhiterabbit`**, **`rusagi`**, **`rrabbit`**) plus **live Tier-3 `omophub` MCP** escalation on the open-source **Synthea EHR dataset** (`16` tables, `471,836` rows) and **OHDSI Eunomia ATHENA** vocabularies.

## 8-Stage Execution Summary

| Stage | Engine / Tooling | Key Verified Result |
| :--- | :--- | :--- |
| **1. Extract & Pseudonymize** | HMAC-SHA256 Vault (`OMOP_HMAC_SALT`) | `1171` patients pseudonymized in `8.24s` (`pseudonym_vault.csv` isolated from CDM) |
| **2. Safe Profile** | `rwhiterabbit` (`wr_pii_profile('sg')`, `min_cell=10`) | `16` tables (`471,836` rows) scanned in `4.89s`; `64` PII fields redacted; `SSN` extraction refused |
| **3. Clean & UCUM Normalize** | MCP `clean_and_audit_clinical_csv` | Drugs `42,989 -> 42,937` (`52` quarantined: `44` supplies, `8` dupes); Labs `299,697 -> 299,133` (`564` quarantined: `63` post-death >60d, `59` negative, `442` dupes; `148,653` UCUM normalized) |
| **4. Hybrid Automap (Offline `rusagi` + Live `omophub` MCP)** | `rusagi` (`sg` preset, `0.70` gate) + Tier-3 `omophub` MCP | Term coverage lifted **`402/412` (`97.6%`) -> `412/412` (`100.0%`)** across all 5 vocabularies; `S1234567A` NRIC -> `PHI_BLOCKED` (zero PHI sent to OMOPHub) |
| **5. Visit Stitch, CDM v5.4 & SG Harmonizer** | `rrabbit` + 24h Stitch + `/sg-omop-cdm-harmonizer` | `53,346` encounters -> `50,169` stitched visits (`3,177` collapsed); `450,659` CDM dry-run rows (`0` NULL / `0` orphans); all 6 SG assertion & HIB SHI enclave checks passed (`34.67s`) |
| **6. DQD + ACHILLES + Drift** | Blocking 15-check DQD + DuckDB ACHILLES | **`15 / 15` DQD checks passed**; row coverage **`385,484 / 386,283` (`99.8%`)** (up from `92.3%`); `148,217` UCUM labs; persistent DB `7.012 MB` (`0.16s`) |
| **7. Phenotype & Cohorts** | Computable 365d Prior Obs Cohorts | Acute Respiratory `n = 994` (`92.29 / 1,000 PY`); Cardiometabolic `n = 506` (`29.33 / 1,000 PY`); overlap `n = 453` (`0.12s`) |
| **8. Disclosure & HealthDCAT-AP** | MCP `apply_small_cell_suppression(10)` + `generate_healthdcat_ap` | **`4` small strata (`5`, `8`) masked to `<10`** in `cohort_table1_suppressed.csv`; EHDS HealthDCAT-AP Release 8 JSON-LD emitted |

## Hybrid Tier-3 `omophub` MCP Escalation (10 Residual Non-PHI Terms)

> **Zero-PHI Outbound DLP & k-Anonymity Guarantee:** Only aggregate non-PHI `source_code` and `source_label` strings surviving Stage 2 `min_cell_count = 10` (plus residual Synthea concept catalog codes) were sent to `omophub` MCP. Zero patient IDs, zero dates, zero NRICs (`S1234567A` blocked at Stage 4), and zero clinical notes left local storage. Non-standard OMOP source concepts (`4` of `10`) were followed along `Maps to` relationships so every inserted `target_concept_id` is a verified Standard concept (`standard_concept = 'S'`).

| Source Vocab | Source Code | Source Label | Target Concept ID | Standard OMOP Name | Vocab / Domain | Resolution Method |
| :--- | :--- | :--- | ---: | :--- | :--- | :--- |
| `SYNTHEA_COND` | `15777000` | Prediabetes | **`37018196`** | Prediabetes | SNOMED / Condition | `get_concept_by_code+map_concept` |
| `SYNTHEA_DRUG` | `746030` | Atenolol 50 MG / Chlorthalidone 25 MG Oral Tablet | **`19127663`** | atenolol 50 MG / chlorthalidone 25 MG Oral Tablet [Tenoretic] | RxNorm / Drug | `get_concept_by_code` |
| `SYNTHEA_PROC` | `16335031000119103` | 16335031000119103 | **`36713048`** | High resolution computed tomography of chest without contrast | SNOMED / Procedure | `get_concept_by_code` |
| `SYNTHEA_PROC` | `169690007` | Rubella screening | **`4195645`** | Rubella screening test | SNOMED / Measurement | `get_concept_by_code+map_concept` |
| `SYNTHEA_PROC` | `434158009` | Transthoracic three dimensional ultrasonography of heart (procedure) | **`4199235`** | Transthoracic three dimensional ultrasonography of heart | SNOMED / Procedure | `get_concept_by_code` |
| `SYNTHEA_PROC` | `65588006` | Premature birth of newborn | **`36675035`** | Prematurity of infant | SNOMED / Condition | `get_concept_by_code+map_concept` |
| `SYNTHEA_MEAS` | `33914-3` | Glomerular filtration rate/1.73 sq M.predicted | **`46236952`** | Glomerular filtration rate [Volume Rate/Area] in Serum, Plasma or Blood by Creatinine-based formula (MDRD)/1.73 sq M | LOINC / Measurement | `get_concept_by_code+map_concept` |
| `SYNTHEA_MOD` | `DX` | Digital Radiography | **`4178367`** | Radiographic imaging procedure | SNOMED / Procedure | `semantic_search` |
| `SYNTHEA_MEAS` | `QALY` | QALY | **`4158643`** | Quality adjusted life years | SNOMED / Measurement | `search_concepts+semantic_search` |
| `SYNTHEA_MEAS` | `QOLS` | QOLS | **`4169330`** | Quality of life scale | SNOMED / Measurement | `search_concepts+semantic_search` |

## Before vs. After Row-Level Standard Concept Coverage

| CDM Table | Total Clean Rows | Before (Offline `rusagi`) | After (+ Live `omophub` MCP) | Newly Mapped Rows |
| :--- | ---: | ---: | ---: | ---: |
| `condition_occurrence` | 8,377 | 7,896 (`94.3%`) | **8,213 (`98.0%`)** | **+317** |
| `drug_exposure` | 42,937 | 39,471 (`91.9%`) | **42,818 (`99.7%`)** | **+3,347** |
| `procedure_occurrence` | 34,981 | 34,079 (`97.4%`) | **34,515 (`98.7%`)** | **+436** |
| `measurement` | 299,133 | 274,675 (`91.8%`) | **299,083 (`100.0%`)** | **+24,408** |
| `image_occurrence` | 855 | 577 (`67.5%`) | **855 (`100.0%`)** | **+278** |
| **Total Across 5 Domains** | **386,283** | **356,698 (`92.3%`)** | **385,484 (`99.8%`)** | **+28,786** |

## Disclosure-Controlled Cohort Table 1 (`min_cell_count = 10` PDPA/TRUST)

| Cohort | Sex | Race | Person Count (Suppressed) | Mean Age |
| :--- | :--- | :--- | :--- | :--- |
| Acute Respiratory | Female | White | **420** | 36.7 |
| Acute Respiratory | Male | White | **394** | 36.2 |
| Acute Respiratory | Male | Black | **46** | 39.3 |
| Acute Respiratory | Female | Black | **43** | 34.3 |
| Acute Respiratory | Male | Asian | **40** | 36.1 |
| Acute Respiratory | Female | Asian | **38** | 41.3 |
| Acute Respiratory | Male | Other | **<10** | 54.5 |
| Acute Respiratory | Female | Other | **<10** | 34.6 |
| Cardiometabolic | Female | White | **227** | 26.8 |
| Cardiometabolic | Male | White | **177** | 27.2 |
| Cardiometabolic | Female | Asian | **26** | 33.8 |
| Cardiometabolic | Female | Black | **24** | 26.7 |
| Cardiometabolic | Male | Asian | **23** | 25.8 |
| Cardiometabolic | Male | Black | **16** | 29.5 |
| Cardiometabolic | Male | Other | **<10** | 28.8 |
| Cardiometabolic | Female | Other | **<10** | 28.8 |

